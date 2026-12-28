import Foundation

struct CourtCalibration: Identifiable, Codable, Equatable, Sendable {
    static let currentVersion = 1

    let id: UUID
    let version: Int
    let cameraID: String
    let courtProfileID: String
    let topLeft: NormalizedPoint
    let topRight: NormalizedPoint
    let bottomLeft: NormalizedPoint
    let bottomRight: NormalizedPoint
    let imageWidth: Int
    let imageHeight: Int
    let createdAt: Date
    let updatedAt: Date

    init(
        id: UUID = UUID(),
        version: Int = CourtCalibration.currentVersion,
        cameraID: String,
        courtProfileID: String,
        topLeft: NormalizedPoint,
        topRight: NormalizedPoint,
        bottomLeft: NormalizedPoint,
        bottomRight: NormalizedPoint,
        imageWidth: Int,
        imageHeight: Int,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.version = version
        self.cameraID = cameraID
        self.courtProfileID = courtProfileID
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var imageCorners: [NormalizedPoint] {
        [topLeft, topRight, bottomRight, bottomLeft]
    }

    var isValid: Bool {
        let points = imageCorners
        guard imageWidth > 0, imageHeight > 0, points.allSatisfy(\.isNormalized) else { return false }
        return abs(Self.polygonArea(points)) >= 0.02
            && !Self.segmentsIntersect(topLeft, topRight, bottomRight, bottomLeft)
            && !Self.segmentsIntersect(topRight, bottomRight, bottomLeft, topLeft)
    }

    private static func polygonArea(_ points: [NormalizedPoint]) -> Double {
        guard points.count > 2 else { return 0 }
        return points.indices.reduce(0) { area, index in
            let next = points[(index + 1) % points.count]
            return area + points[index].x * next.y - next.x * points[index].y
        } / 2
    }

    private static func segmentsIntersect(
        _ firstStart: NormalizedPoint,
        _ firstEnd: NormalizedPoint,
        _ secondStart: NormalizedPoint,
        _ secondEnd: NormalizedPoint
    ) -> Bool {
        func cross(_ a: NormalizedPoint, _ b: NormalizedPoint, _ c: NormalizedPoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let first = cross(firstStart, firstEnd, secondStart)
        let second = cross(firstStart, firstEnd, secondEnd)
        let third = cross(secondStart, secondEnd, firstStart)
        let fourth = cross(secondStart, secondEnd, firstEnd)
        return first * second < 0 && third * fourth < 0
    }
}

private extension NormalizedPoint {
    var isNormalized: Bool {
        x.isFinite && y.isFinite && (0...1).contains(x) && (0...1).contains(y)
    }
}

enum CourtCalibrationError: LocalizedError, Equatable {
    case invalidCorners
    case singularTransform

    var errorDescription: String? {
        switch self {
        case .invalidCorners: "四个角点无法形成有效球场区域，请重新调整。"
        case .singularTransform: "球场坐标转换失败，请重新校准。"
        }
    }
}

struct CourtCoordinateTransformer: Sendable {
    private let imageToCourtMatrix: [Double]
    private let courtToImageMatrix: [Double]

    init(calibration: CourtCalibration) throws {
        guard calibration.isValid else { throw CourtCalibrationError.invalidCorners }
        let courtCorners = [
            NormalizedPoint(x: 0, y: 0),
            NormalizedPoint(x: 1, y: 0),
            NormalizedPoint(x: 1, y: 1),
            NormalizedPoint(x: 0, y: 1),
        ]
        imageToCourtMatrix = try Self.homography(from: calibration.imageCorners, to: courtCorners)
        courtToImageMatrix = try Self.homography(from: courtCorners, to: calibration.imageCorners)
    }

    func imageToCourt(_ point: NormalizedPoint) -> NormalizedPoint? {
        Self.apply(imageToCourtMatrix, to: point)
    }

    func courtToImage(_ point: NormalizedPoint) -> NormalizedPoint? {
        Self.apply(courtToImageMatrix, to: point)
    }

    private static func apply(_ matrix: [Double], to point: NormalizedPoint) -> NormalizedPoint? {
        let denominator = matrix[6] * point.x + matrix[7] * point.y + 1
        guard denominator.isFinite, abs(denominator) > 0.000_000_1 else { return nil }
        let x = (matrix[0] * point.x + matrix[1] * point.y + matrix[2]) / denominator
        let y = (matrix[3] * point.x + matrix[4] * point.y + matrix[5]) / denominator
        guard x.isFinite, y.isFinite else { return nil }
        return NormalizedPoint(x: x, y: y)
    }

    private static func homography(
        from source: [NormalizedPoint],
        to destination: [NormalizedPoint]
    ) throws -> [Double] {
        guard source.count == 4, destination.count == 4 else {
            throw CourtCalibrationError.singularTransform
        }
        var augmented = [[Double]]()
        for index in 0..<4 {
            let x = source[index].x
            let y = source[index].y
            let u = destination[index].x
            let v = destination[index].y
            augmented.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
            augmented.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
        }
        return try solve(&augmented)
    }

    private static func solve(_ matrix: inout [[Double]]) throws -> [Double] {
        let count = 8
        for pivotIndex in 0..<count {
            guard let bestRow = (pivotIndex..<count).max(by: {
                abs(matrix[$0][pivotIndex]) < abs(matrix[$1][pivotIndex])
            }), abs(matrix[bestRow][pivotIndex]) > 0.000_000_1 else {
                throw CourtCalibrationError.singularTransform
            }
            if bestRow != pivotIndex { matrix.swapAt(bestRow, pivotIndex) }

            let pivot = matrix[pivotIndex][pivotIndex]
            for column in pivotIndex...count {
                matrix[pivotIndex][column] /= pivot
            }
            for row in 0..<count where row != pivotIndex {
                let factor = matrix[row][pivotIndex]
                guard factor != 0 else { continue }
                for column in pivotIndex...count {
                    matrix[row][column] -= factor * matrix[pivotIndex][column]
                }
            }
        }
        return matrix.map { $0[count] }
    }
}

struct PreviewGeometryTransformer: Sendable {
    enum Gravity: Equatable, Sendable {
        case aspectFill
        case aspectFit
    }

    let imageSize: CGSize
    let viewSize: CGSize
    let orientation: PerceptionImageOrientation
    let mirrored: Bool
    let gravity: Gravity

    func viewPoint(fromImage point: NormalizedPoint) -> CGPoint {
        let oriented = orient(point)
        let geometry = scaledGeometry
        return CGPoint(
            x: geometry.offset.x + CGFloat(oriented.x) * geometry.size.width,
            y: geometry.offset.y + CGFloat(oriented.y) * geometry.size.height
        )
    }

    func imagePoint(fromView point: CGPoint) -> NormalizedPoint {
        let geometry = scaledGeometry
        guard geometry.size.width > 0, geometry.size.height > 0 else {
            return NormalizedPoint(x: 0.5, y: 0.5)
        }
        var oriented = NormalizedPoint(
            x: Double((point.x - geometry.offset.x) / geometry.size.width),
            y: Double((point.y - geometry.offset.y) / geometry.size.height)
        )
        oriented = NormalizedPoint(
            x: min(max(oriented.x, 0), 1),
            y: min(max(oriented.y, 0), 1)
        )
        return unorient(oriented)
    }

    func viewRect(fromImage rect: NormalizedRect) -> CGRect {
        let corners = [
            NormalizedPoint(x: rect.x, y: rect.y),
            NormalizedPoint(x: rect.x + rect.width, y: rect.y),
            NormalizedPoint(x: rect.x + rect.width, y: rect.y + rect.height),
            NormalizedPoint(x: rect.x, y: rect.y + rect.height),
        ].map(viewPoint)
        let xs = corners.map(\.x)
        let ys = corners.map(\.y)
        return CGRect(
            x: xs.min() ?? 0,
            y: ys.min() ?? 0,
            width: (xs.max() ?? 0) - (xs.min() ?? 0),
            height: (ys.max() ?? 0) - (ys.min() ?? 0)
        )
    }

    private var orientedImageSize: CGSize {
        switch orientation {
        case .up, .down: imageSize
        case .left, .right: CGSize(width: imageSize.height, height: imageSize.width)
        }
    }

    private var scaledGeometry: (size: CGSize, offset: CGPoint) {
        guard orientedImageSize.width > 0, orientedImageSize.height > 0 else {
            return (.zero, .zero)
        }
        let widthScale = viewSize.width / orientedImageSize.width
        let heightScale = viewSize.height / orientedImageSize.height
        let scale = gravity == .aspectFill ? max(widthScale, heightScale) : min(widthScale, heightScale)
        let size = CGSize(width: orientedImageSize.width * scale, height: orientedImageSize.height * scale)
        return (
            size,
            CGPoint(x: (viewSize.width - size.width) / 2, y: (viewSize.height - size.height) / 2)
        )
    }

    private func orient(_ point: NormalizedPoint) -> NormalizedPoint {
        let rotated: NormalizedPoint
        switch orientation {
        case .up: rotated = point
        case .right: rotated = NormalizedPoint(x: 1 - point.y, y: point.x)
        case .down: rotated = NormalizedPoint(x: 1 - point.x, y: 1 - point.y)
        case .left: rotated = NormalizedPoint(x: point.y, y: 1 - point.x)
        }
        return mirrored ? NormalizedPoint(x: 1 - rotated.x, y: rotated.y) : rotated
    }

    private func unorient(_ point: NormalizedPoint) -> NormalizedPoint {
        let unmirrored = mirrored ? NormalizedPoint(x: 1 - point.x, y: point.y) : point
        switch orientation {
        case .up: return unmirrored
        case .right: return NormalizedPoint(x: unmirrored.y, y: 1 - unmirrored.x)
        case .down: return NormalizedPoint(x: 1 - unmirrored.x, y: 1 - unmirrored.y)
        case .left: return NormalizedPoint(x: 1 - unmirrored.y, y: unmirrored.x)
        }
    }
}

actor CourtCalibrationService {
    private struct Store: Codable {
        var calibrations: [CourtCalibration]
    }

    private let fileManager: FileManager
    private let storeURL: URL

    init(rootURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let root = rootURL ?? Self.defaultRootURL(fileManager: fileManager)
        storeURL = root.appendingPathComponent("court-calibrations.json")
    }

    func calibration(cameraID: String, courtProfileID: String) throws -> CourtCalibration? {
        try load().calibrations.first {
            $0.cameraID == cameraID && $0.courtProfileID == courtProfileID
        }
    }

    @discardableResult
    func save(_ calibration: CourtCalibration) throws -> CourtCalibration {
        guard calibration.isValid else { throw CourtCalibrationError.invalidCorners }
        var store = try load()
        if let index = store.calibrations.firstIndex(where: {
            $0.cameraID == calibration.cameraID && $0.courtProfileID == calibration.courtProfileID
        }) {
            store.calibrations[index] = calibration
        } else {
            store.calibrations.append(calibration)
        }
        try write(store)
        return calibration
    }

    private func load() throws -> Store {
        guard fileManager.fileExists(atPath: storeURL.path) else { return Store(calibrations: []) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Store.self, from: Data(contentsOf: storeURL))
    }

    private func write(_ store: Store) throws {
        try fileManager.createDirectory(
            at: storeURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(store).write(to: storeURL, options: .atomic)
    }

    private static func defaultRootURL(fileManager: FileManager) -> URL {
        let support = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        return support
            .appendingPathComponent("Kwils", isDirectory: true)
            .appendingPathComponent("CalibrationProfiles", isDirectory: true)
    }
}
