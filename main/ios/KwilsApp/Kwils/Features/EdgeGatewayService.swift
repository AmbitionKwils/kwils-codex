import Foundation
import CryptoKit
import Security

enum EdgeGatewayStatus: String, Codable, Sendable {
    case ready
    case busy
    case degraded
    case offline
}

struct EdgeGatewayInfo: Codable, Equatable, Sendable {
    let gatewayID: String
    let name: String
    let protocolVersion: String
    let handshake: EdgeGatewayHandshake?
    let status: EdgeGatewayStatus
    let pairingRequired: Bool

    init(
        gatewayID: String,
        name: String,
        protocolVersion: String,
        handshake: EdgeGatewayHandshake? = nil,
        status: EdgeGatewayStatus,
        pairingRequired: Bool
    ) {
        self.gatewayID = gatewayID
        self.name = name
        self.protocolVersion = protocolVersion
        self.handshake = handshake
        self.status = status
        self.pairingRequired = pairingRequired
    }

    enum CodingKeys: String, CodingKey {
        case gatewayID = "gateway_id"
        case name
        case protocolVersion = "protocol_version"
        case handshake
        case status
        case pairingRequired = "pairing_required"
    }
}

struct EdgeGatewayHandshake: Codable, Equatable, Sendable {
    let protocolVersion: KwilsDeviceProtocolVersion
    let capabilities: DeviceCapabilities
    let authentication: DeviceAuthenticationRequirement
    let phase: DeviceHandshakePhase

    enum CodingKeys: String, CodingKey {
        case protocolVersion = "protocol_version"
        case capabilities
        case authentication
        case phase
    }
}

struct EdgeGatewayCamera: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let model: String?
    let resolution: String
    let framesPerSecond: Int
    let status: EdgeGatewayStatus

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case model
        case resolution
        case framesPerSecond = "frames_per_second"
        case status
    }
}

struct EdgeGatewayPreview: Codable, Equatable, Sendable {
    let streamURL: URL
    let transport: CaptureTransport
    let expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case streamURL = "stream_url"
        case transport
        case expiresAt = "expires_at"
    }
}

enum EdgeGatewayRecordingState: String, Codable, Sendable {
    case created
    case recording
    case paused
    case finalizing
    case finalized
    case failed
}

struct EdgeGatewayRecordingSession: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let cameraID: String
    let state: EdgeGatewayRecordingState
    let startedAt: Date?
    let elapsedSeconds: Int

    enum CodingKeys: String, CodingKey {
        case id
        case cameraID = "camera_id"
        case state
        case startedAt = "started_at"
        case elapsedSeconds = "elapsed_seconds"
    }
}

struct EdgeGatewayRecordingManifest: Codable, Equatable, Sendable {
    let sessionID: String
    let fileName: String
    let fileURL: URL
    let mimeType: String
    let byteSize: Int64
    let durationSeconds: TimeInterval
    let checksumSHA256: String?
    let finalized: Bool

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case fileName = "file_name"
        case fileURL = "file_url"
        case mimeType = "mime_type"
        case byteSize = "byte_size"
        case durationSeconds = "duration_seconds"
        case checksumSHA256 = "checksum_sha256"
        case finalized
    }
}

struct EdgeGatewayPairingResult: Codable, Equatable, Sendable {
    let gatewayID: String
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case gatewayID = "gateway_id"
        case accessToken = "access_token"
    }
}

enum EdgeGatewayError: LocalizedError, Equatable {
    case invalidEndpoint
    case pairingRequired
    case unauthorized
    case incompatibleProtocol(String)
    case invalidResponse
    case rejected(String)
    case recordingNotFinalized
    case recordingIntegrityFailed(String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: "采集网关没有提供有效控制地址。"
        case .pairingRequired: "请输入网关屏幕上显示的配对码。"
        case .unauthorized: "网关授权已失效，请重新配对。"
        case .incompatibleProtocol(let version): "网关协议版本 \(version) 暂不受支持。"
        case .invalidResponse: "采集网关返回了无法识别的数据。"
        case .rejected(let message): message
        case .recordingNotFinalized: "录像仍在封装，暂时不能交接到 Replay。"
        case .recordingIntegrityFailed(let reason): "录像完整性校验失败：\(reason)"
        case .transport(let message): message
        }
    }
}

protocol EdgeGatewayCredentialProviding: Sendable {
    func token(for gatewayID: String) async -> String?
    func save(token: String, for gatewayID: String) async
    func removeToken(for gatewayID: String) async
}

protocol EdgeGatewayKeychainStoring: Sendable {
    func read(service: String, account: String) -> Data?
    func write(_ data: Data, service: String, account: String)
    func delete(service: String, account: String)
}

private struct SystemEdgeGatewayKeychain: EdgeGatewayKeychainStoring {
    func read(service: String, account: String) -> Data? {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    func write(_ data: Data, service: String, account: String) {
        delete(service: service, account: account)
        var query = baseQuery(service: service, account: account)
        query[kSecValueData as String] = data
        SecItemAdd(query as CFDictionary, nil)
    }

    func delete(service: String, account: String) {
        SecItemDelete(baseQuery(service: service, account: account) as CFDictionary)
    }

    private func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
    }
}

actor EdgeGatewayCredentialStore: EdgeGatewayCredentialProviding {
    static let shared = EdgeGatewayCredentialStore()
    private let service: String
    private let keychain: any EdgeGatewayKeychainStoring

    init(service: String = "com.kwils.edge-gateway") {
        self.service = service
        self.keychain = SystemEdgeGatewayKeychain()
    }

    init(service: String = "com.kwils.edge-gateway", keychain: any EdgeGatewayKeychainStoring) {
        self.service = service
        self.keychain = keychain
    }

    func token(for gatewayID: String) -> String? {
        guard let data = keychain.read(service: service, account: gatewayID) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func save(token: String, for gatewayID: String) {
        keychain.write(Data(token.utf8), service: service, account: gatewayID)
    }

    func removeToken(for gatewayID: String) {
        keychain.delete(service: service, account: gatewayID)
    }
}

protocol EdgeGatewayServicing: Sendable {
    func gatewayInfo() async throws -> EdgeGatewayInfo
    func pair(code: String, clientName: String) async throws -> EdgeGatewayPairingResult
    func cameras(gatewayID: String) async throws -> [EdgeGatewayCamera]
    func preview(cameraID: String, gatewayID: String) async throws -> EdgeGatewayPreview
    func createSession(cameraID: String, courtName: String, mode: RecordingCaptureMode, gatewayID: String) async throws -> EdgeGatewayRecordingSession
    func command(_ command: EdgeGatewayClient.Command, sessionID: String, gatewayID: String) async throws -> EdgeGatewayRecordingSession
    func manifest(sessionID: String, gatewayID: String) async throws -> EdgeGatewayRecordingManifest
    func download(_ manifest: EdgeGatewayRecordingManifest, gatewayID: String) async throws -> URL
}

struct EdgeGatewayClient: EdgeGatewayServicing, Sendable {
    enum Command: String, Sendable {
        case start
        case pause
        case resume
        case stop
    }

    static let supportedProtocolMajor = 1

    private let baseURL: URL
    private let session: URLSession
    private let credentials: any EdgeGatewayCredentialProviding
    private let timeout: TimeInterval

    init(
        baseURL: URL,
        session: URLSession = .shared,
        credentials: any EdgeGatewayCredentialProviding = EdgeGatewayCredentialStore.shared,
        timeout: TimeInterval = 20
    ) {
        self.baseURL = baseURL
        self.session = session
        self.credentials = credentials
        self.timeout = timeout
    }

    func gatewayInfo() async throws -> EdgeGatewayInfo {
        let info: EdgeGatewayInfo = try await request(
            ["api", "v1", "gateway"],
            method: "GET",
            gatewayID: nil,
            body: Optional<EmptyGatewayBody>.none
        )
        let deviceVersion = info.handshake?.protocolVersion ?? KwilsDeviceProtocolVersion(info.protocolVersion)
        let clientVersion = KwilsDeviceProtocolVersion(major: Self.supportedProtocolMajor, minor: 0)
        guard let deviceVersion,
              DeviceProtocolCompatibility.evaluate(client: clientVersion, device: deviceVersion) == .compatible else {
            throw EdgeGatewayError.incompatibleProtocol(info.protocolVersion)
        }
        return info
    }

    func pair(code: String, clientName: String) async throws -> EdgeGatewayPairingResult {
        let result: EdgeGatewayPairingResult = try await request(
            ["api", "v1", "pairings"],
            method: "POST",
            gatewayID: nil,
            body: PairingRequest(code: code, clientName: clientName)
        )
        await credentials.save(token: result.accessToken, for: result.gatewayID)
        return result
    }

    func cameras(gatewayID: String) async throws -> [EdgeGatewayCamera] {
        try await request(["api", "v1", "cameras"], method: "GET", gatewayID: gatewayID, body: Optional<EmptyGatewayBody>.none)
    }

    func preview(cameraID: String, gatewayID: String) async throws -> EdgeGatewayPreview {
        try await request(["api", "v1", "cameras", cameraID, "preview"], method: "POST", gatewayID: gatewayID, body: EmptyGatewayBody())
    }

    func createSession(
        cameraID: String,
        courtName: String,
        mode: RecordingCaptureMode,
        gatewayID: String
    ) async throws -> EdgeGatewayRecordingSession {
        try await request(
            ["api", "v1", "recording-sessions"],
            method: "POST",
            gatewayID: gatewayID,
            body: CreateSessionRequest(cameraID: cameraID, courtName: courtName, mode: mode.rawValue)
        )
    }

    func command(
        _ command: Command,
        sessionID: String,
        gatewayID: String
    ) async throws -> EdgeGatewayRecordingSession {
        try await request(
            ["api", "v1", "recording-sessions", sessionID, command.rawValue],
            method: "POST",
            gatewayID: gatewayID,
            body: EmptyGatewayBody()
        )
    }

    func manifest(sessionID: String, gatewayID: String) async throws -> EdgeGatewayRecordingManifest {
        try await request(
            ["api", "v1", "recording-sessions", sessionID, "manifest"],
            method: "GET",
            gatewayID: gatewayID,
            body: Optional<EmptyGatewayBody>.none
        )
    }

    func download(_ manifest: EdgeGatewayRecordingManifest, gatewayID: String) async throws -> URL {
        guard manifest.finalized else { throw EdgeGatewayError.recordingNotFinalized }
        let targetURL = manifest.fileURL.scheme == nil
            ? endpoint(manifest.fileURL.pathComponents.filter { $0 != "/" })
            : manifest.fileURL
        var request = URLRequest(url: targetURL, timeoutInterval: 60 * 30)
        request.httpMethod = "GET"
        request.setValue(manifest.mimeType, forHTTPHeaderField: "Accept")
        if isSameOrigin(targetURL), let token = await credentials.token(for: gatewayID) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (url, response) = try await session.download(for: request)
            try validate(response: response, data: nil)
            try verifyDownloadedFile(url, manifest: manifest)
            return url
        } catch let error as EdgeGatewayError {
            throw error
        } catch {
            throw EdgeGatewayError.transport(error.localizedDescription)
        }
    }

    private func request<Request: Encodable, Response: Decodable>(
        _ path: [String],
        method: String,
        gatewayID: String?,
        body: Request?
    ) async throws -> Response {
        var request = URLRequest(url: endpoint(path), timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-Kwils-Protocol-Version")
        if let gatewayID, let token = await credentials.token(for: gatewayID) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            request.httpBody = try encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, response) = try await session.data(for: request)
            try validate(response: response, data: data)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Response.self, from: data)
        } catch let error as EdgeGatewayError {
            throw error
        } catch is DecodingError {
            throw EdgeGatewayError.invalidResponse
        } catch {
            throw EdgeGatewayError.transport(error.localizedDescription)
        }
    }

    private func endpoint(_ path: [String]) -> URL {
        path.reduce(baseURL) { $0.appendingPathComponent($1) }
    }

    private func isSameOrigin(_ url: URL) -> Bool {
        url.scheme?.lowercased() == baseURL.scheme?.lowercased()
            && url.host?.lowercased() == baseURL.host?.lowercased()
            && url.port == baseURL.port
    }

    private func validate(response: URLResponse, data: Data?) throws {
        guard let response = response as? HTTPURLResponse else {
            throw EdgeGatewayError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 401 { throw EdgeGatewayError.unauthorized }
            if response.statusCode == 428 { throw EdgeGatewayError.pairingRequired }
            let message = data.flatMap { try? JSONDecoder().decode(ErrorResponse.self, from: $0).message }
            throw EdgeGatewayError.rejected(message ?? "采集网关拒绝了当前操作。")
        }
    }

    private func verifyDownloadedFile(_ url: URL, manifest: EdgeGatewayRecordingManifest) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var digest = SHA256()
        var byteCount: Int64 = 0
        while let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            byteCount += Int64(chunk.count)
            digest.update(data: chunk)
        }
        guard byteCount == manifest.byteSize else {
            throw EdgeGatewayError.recordingIntegrityFailed("文件大小不一致")
        }
        if let expected = manifest.checksumSHA256?.lowercased(), !expected.isEmpty {
            let actual = digest.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw EdgeGatewayError.recordingIntegrityFailed("SHA-256 不一致")
            }
        }
    }
}

private struct EmptyGatewayBody: Codable {}
private struct PairingRequest: Codable { let code: String; let clientName: String }
private struct CreateSessionRequest: Codable { let cameraID: String; let courtName: String; let mode: String }
private struct ErrorResponse: Codable { let message: String }
