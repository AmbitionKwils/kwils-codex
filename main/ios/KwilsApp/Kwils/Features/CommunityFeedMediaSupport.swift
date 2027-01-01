import AVFoundation
import AVKit
import CryptoKit
import ImageIO
import Observation
import UIKit

actor ImagePipeline {
    enum Variant: String, Sendable {
        case thumbnail
        case detail
    }

    static let shared = ImagePipeline()

    private struct LoadedImage: @unchecked Sendable {
        let image: UIImage
        let data: Data
    }

    private struct InFlightRequest {
        let task: Task<LoadedImage, Error>
        var waiters: Set<UUID>
    }

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let tokenProvider: any UserTokenProviding
    private let directory: URL
    private var inFlight: [String: InFlightRequest] = [:]

    init(
        session: URLSession = URLSession(configuration: APIClient.makeDefaultSessionConfiguration()),
        tokenProvider: any UserTokenProviding = SecureTokenStore.shared,
        directory: URL? = nil
    ) {
        self.session = session
        self.tokenProvider = tokenProvider
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        cache.countLimit = 180
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(for url: URL, variant: Variant) async throws -> UIImage {
        let key = cacheKey(url: url, variant: variant)
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        let fileURL = diskURL(url: url, variant: variant)
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            cache.setObject(image, forKey: key as NSString, cost: data.count)
            return image
        }

        let waiterID = UUID()
        let task: Task<LoadedImage, Error>
        if var existing = inFlight[key] {
            existing.waiters.insert(waiterID)
            inFlight[key] = existing
            task = existing.task
        } else {
            var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
            if Self.isBackendURL(url), let token = await tokenProvider.userToken() {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            let session = self.session
            let maxPixel: CGFloat = variant == .thumbnail ? 720 : 1600
            task = Task {
                let (data, response) = try await session.data(for: request)
                try Task.checkCancellation()
                if let response = response as? HTTPURLResponse,
                   !(200...299).contains(response.statusCode) {
                    throw URLError(.badServerResponse)
                }
                guard let image = Self.downsample(data: data, maxPixel: maxPixel) else {
                    throw URLError(.cannotDecodeContentData)
                }
                let storedData = image.jpegData(compressionQuality: 0.86) ?? data
                try? storedData.write(to: fileURL, options: .atomic)
                return LoadedImage(image: image, data: storedData)
            }
            inFlight[key] = InFlightRequest(task: task, waiters: [waiterID])
        }

        do {
            let loaded = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                Task { await self.cancelWaiter(waiterID, key: key) }
            }
            cache.setObject(loaded.image, forKey: key as NSString, cost: loaded.data.count)
            inFlight.removeValue(forKey: key)
            try Task.checkCancellation()
            return loaded.image
        } catch {
            if !Task.isCancelled {
                inFlight.removeValue(forKey: key)
            }
            throw error
        }
    }

    func prefetch(urls: [URL], variant: Variant) async {
        for url in urls {
            guard !Task.isCancelled else { return }
            _ = try? await image(for: url, variant: variant)
        }
    }

    private func cacheKey(url: URL, variant: Variant) -> String {
        "\(variant.rawValue):\(url.absoluteString)"
    }

    private static func isBackendURL(_ url: URL) -> Bool {
        guard let backend = APIClient.absoluteURL(for: "/") else { return false }
        return url.scheme == backend.scheme && url.host == backend.host && url.port == backend.port
    }

    private func diskURL(url: URL, variant: Variant) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(variant.rawValue)-\(digest).jpg")
    }

    private func cancelWaiter(_ waiterID: UUID, key: String) {
        guard var request = inFlight[key] else { return }
        request.waiters.remove(waiterID)
        if request.waiters.isEmpty {
            request.task.cancel()
            inFlight.removeValue(forKey: key)
        } else {
            inFlight[key] = request
        }
    }

    private static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
        let options: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let downsampleOptions: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions) else { return nil }
        return UIImage(cgImage: image)
    }
}
@MainActor
@Observable
final class FeedVideoCoordinator {
    private(set) var activePostID: UUID?
    private(set) var isMuted = true
    var activePlayerCount: Int { players.count }

    private let performanceStore: PlaybackPerformanceStore
    private var players: [UUID: AVPlayer] = [:]
    private var peakConcurrentPlayerCount = 0
    private var activationDates: [UUID: Date] = [:]
    private var firstFrameMilliseconds: [UUID: Int] = [:]
    private var bufferingCounts: [UUID: Int] = [:]
    private var bufferingStartedAt: [UUID: Date] = [:]
    private var bufferingDurationMilliseconds: [UUID: Int] = [:]
    private var firstFrameSignposts: [UUID: PerformanceSignpostToken] = [:]
    private var bufferingSignposts: [UUID: PerformanceSignpostToken] = [:]
    private var playbackObservers: [UUID: NSKeyValueObservation] = [:]
    private(set) var recentPerformanceSamples: [PlaybackPerformanceSample] = []
    @ObservationIgnored
    private var pendingActivationTask: Task<Void, Never>?
    @ObservationIgnored
    private var pendingActivationPostID: UUID?
    @ObservationIgnored
    nonisolated(unsafe) private var endObservers: [UUID: NSObjectProtocol] = [:]
    @ObservationIgnored
    nonisolated(unsafe) private var backgroundObserver: NSObjectProtocol?

    init(performanceStore: PlaybackPerformanceStore = .shared) {
        self.performanceStore = performanceStore
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.pauseAll()
            }
        }
    }

    deinit {
        pendingActivationTask?.cancel()
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
        for observer in endObservers.values {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func player(for postID: UUID) -> AVPlayer? {
        players[postID]
    }

    func activate(postID: UUID, url: URL) {
        pendingActivationTask?.cancel()
        pendingActivationTask = nil
        pendingActivationPostID = nil
        if activePostID == postID, players[postID] != nil {
            return
        }
        if activePostID != postID {
            pauseAndRelease(except: postID)
            activePostID = postID
        }

        let player: AVPlayer
        if let existing = players[postID] {
            player = existing
        } else {
            let created = AVPlayer(url: url)
            created.isMuted = isMuted
            created.actionAtItemEnd = .none
            players[postID] = created
            activationDates[postID] = Date()
            bufferingCounts[postID] = 0
            bufferingDurationMilliseconds[postID] = 0
            firstFrameSignposts[postID] = PerformanceSignposter.shared.begin(.communityFirstFrame)
            peakConcurrentPlayerCount = max(peakConcurrentPlayerCount, players.count)
            playbackObservers[postID] = created.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if player.timeControlStatus == .playing,
                       self.firstFrameMilliseconds[postID] == nil,
                       let startedAt = self.activationDates[postID] {
                        self.firstFrameMilliseconds[postID] = max(0, Int(Date().timeIntervalSince(startedAt) * 1_000))
                        if let signpost = self.firstFrameSignposts.removeValue(forKey: postID) {
                            PerformanceSignposter.shared.end(signpost)
                        }
                    }
                    if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                        self.beginBuffering(postID: postID)
                    } else {
                        self.finishBuffering(postID: postID)
                    }
                }
            }
            player = created
            endObservers[postID] = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: created.currentItem,
                queue: .main
            ) { [weak created] _ in
                created?.seek(to: .zero)
                created?.play()
                Task { await CommunityTelemetryClient.shared.record(.videoComplete, postID: postID) }
            }
        }

        player.isMuted = isMuted
        player.play()
    }

    func scheduleActivation(postID: UUID, url: URL, delayNanoseconds: UInt64 = 220_000_000) {
        if activePostID == postID, players[postID] != nil {
            return
        }
        guard pendingActivationPostID != postID else { return }
        pendingActivationTask?.cancel()
        pendingActivationPostID = postID
        pendingActivationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled,
                  let self,
                  self.pendingActivationPostID == postID else { return }
            self.pendingActivationTask = nil
            self.pendingActivationPostID = nil
            self.activate(postID: postID, url: url)
        }
    }

    func deactivate(postID: UUID) {
        guard activePostID == postID else { return }
        activePostID = nil
        release(postID: postID)
    }

    func pauseAll() {
        pendingActivationTask?.cancel()
        pendingActivationTask = nil
        pendingActivationPostID = nil
        for postID in Array(players.keys) {
            release(postID: postID)
        }
        activePostID = nil
    }

    private func pauseAndRelease(except current: UUID) {
        for postID in Array(players.keys) where postID != current {
            release(postID: postID)
        }
    }

    private func release(postID: UUID) {
        finishBuffering(postID: postID)
        players[postID]?.pause()
        players[postID] = nil
        playbackObservers.removeValue(forKey: postID)?.invalidate()
        if activationDates.removeValue(forKey: postID) != nil {
            if let signpost = firstFrameSignposts.removeValue(forKey: postID) {
                PerformanceSignposter.shared.end(signpost)
            }
            let sample = PlaybackPerformanceSample(
                postId: postID,
                timeToFirstFrameMilliseconds: firstFrameMilliseconds.removeValue(forKey: postID),
                bufferingEventCount: bufferingCounts.removeValue(forKey: postID) ?? 0,
                bufferingDurationMilliseconds: bufferingDurationMilliseconds.removeValue(forKey: postID) ?? 0,
                measuredAt: Date()
            )
            recentPerformanceSamples.append(sample)
            if recentPerformanceSamples.count > 100 {
                recentPerformanceSamples.removeFirst(recentPerformanceSamples.count - 100)
            }
            let peak = peakConcurrentPlayerCount
            Task { await performanceStore.record(sample, concurrentPlayerCount: peak) }
        }
        if let observer = endObservers.removeValue(forKey: postID) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func beginBuffering(postID: UUID) {
        guard bufferingStartedAt[postID] == nil else { return }
        bufferingStartedAt[postID] = Date()
        bufferingCounts[postID, default: 0] += 1
        bufferingSignposts[postID] = PerformanceSignposter.shared.begin(.communityBuffering)
    }

    private func finishBuffering(postID: UUID) {
        if let startedAt = bufferingStartedAt.removeValue(forKey: postID) {
            bufferingDurationMilliseconds[postID, default: 0] += max(
                0,
                Int(Date().timeIntervalSince(startedAt) * 1_000)
            )
        }
        if let signpost = bufferingSignposts.removeValue(forKey: postID) {
            PerformanceSignposter.shared.end(signpost)
        }
    }
}
