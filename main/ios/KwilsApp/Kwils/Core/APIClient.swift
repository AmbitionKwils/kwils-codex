import Foundation
import Security

protocol UserTokenProviding: Sendable {
    func userToken() async -> String?
}

protocol UserTokenStoring: UserTokenProviding {
    func save(_ token: String) async throws
    func clear() async
}

enum SecureTokenStoreError: LocalizedError {
    case writeFailed

    var errorDescription: String? {
        "无法安全保存登录状态，请重试。"
    }
}

actor SecureTokenStore: UserTokenStoring {
    static let shared = SecureTokenStore()

    private let service: String
    private let account: String

    init(service: String = "com.kwils.app", account: String = "user-token") {
        self.service = service
        self.account = account
    }

    func userToken() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard
            SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func save(_ token: String) throws {
        let value = Data(token.utf8)
        let updateStatus = SecItemUpdate(
            baseQuery as CFDictionary,
            [kSecValueData as String: value] as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw SecureTokenStoreError.writeFailed
        }

        var query = baseQuery
        query[kSecValueData as String] = value
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw SecureTokenStoreError.writeFailed
        }
    }

    func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}

struct APIClient: Sendable {
    enum Method: String {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
        case delete = "DELETE"
    }

    private let baseURL: URL?
    private let session: URLSession
    private let tokenProvider: any UserTokenProviding
    private let timeout: TimeInterval

    static func makeDefaultSessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 120
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.requestCachePolicy = .reloadRevalidatingCacheData
        return configuration
    }

    private static let defaultSession = URLSession(configuration: makeDefaultSessionConfiguration())

    init(
        baseURL: URL? = BackendRuntimeConfiguration.baseURL,
        session: URLSession? = nil,
        tokenProvider: any UserTokenProviding = SecureTokenStore.shared,
        timeout: TimeInterval = 15
    ) {
        self.baseURL = baseURL
        self.session = session ?? Self.defaultSession
        self.tokenProvider = tokenProvider
        self.timeout = timeout
    }

    static func absoluteURL(for path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if let url = URL(string: path), url.scheme != nil {
            return url
        }
        guard let baseURL = BackendRuntimeConfiguration.baseURL else {
            return nil
        }
        return path.split(separator: "/").reduce(baseURL) { url, component in
            url.appendingPathComponent(String(component))
        }
    }

    func get<Response: Decodable & Sendable>(_ path: String) async throws -> Response {
        try await request(path, method: .get, body: Optional<EmptyRequest>.none, retryCount: 1)
    }

    func post<Request: Encodable, Response: Decodable & Sendable>(
        _ path: String,
        body: Request
    ) async throws -> Response {
        try await request(path, method: .post, body: body, retryCount: 0)
    }

    func put<Request: Encodable, Response: Decodable & Sendable>(
        _ path: String,
        body: Request
    ) async throws -> Response {
        try await request(path, method: .put, body: body, retryCount: 0)
    }

    func delete<Response: Decodable & Sendable>(_ path: String) async throws -> Response {
        try await request(path, method: .delete, body: Optional<EmptyRequest>.none, retryCount: 0)
    }

    func downloadData(_ path: String) async throws -> Data {
        guard let baseURL else {
            throw APIError.invalidConfiguration
        }
        var request = URLRequest(url: endpoint(path: path, baseURL: baseURL), timeoutInterval: timeout)
        request.httpMethod = Method.get.rawValue
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        try await attachAuthorization(to: &request)

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.invalidResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                let payload = try? decoder.decode(APIErrorEnvelope.self, from: data)
                if httpResponse.statusCode == 401 {
                    throw APIError.unauthorized
                }
                throw APIError.rejected(payload?.error.message ?? "下载失败，请稍后重试。", job: payload?.data?.job)
            }
            return data
        } catch let error as APIError {
            throw error
        } catch {
            throw map(error)
        }
    }

    /// Bearer-authenticated SSE stream. The caller owns reconnection and fallback policy.
    func eventStream(_ path: String) -> AsyncThrowingStream<APIEventStreamMessage, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let baseURL else {
                        throw APIError.invalidConfiguration
                    }
                    var request = URLRequest(url: endpoint(path: path, baseURL: baseURL), timeoutInterval: 60 * 60)
                    request.httpMethod = Method.get.rawValue
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                    try await attachAuthorization(to: &request)

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw APIError.invalidResponse
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        if httpResponse.statusCode == 401 {
                            throw APIError.unauthorized
                        }
                        throw APIError.serverUnavailable
                    }

                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let data = payload.data(using: .utf8) else { continue }
                        continuation.yield(try decoder.decode(APIEventStreamMessage.self, from: data))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as APIError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: map(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 云空间:上传图片(JPG/PNG/HEIC/WEBP/GIF),超出 2GB 配额服务端返回 413。
    func uploadImage(data: Data, mimeType: String, title: String) async throws -> CloudFile {
        guard let baseURL else {
            throw APIError.invalidConfiguration
        }
        var request = URLRequest(url: endpoint(path: "/storage/images", baseURL: baseURL), timeoutInterval: timeout)
        request.httpMethod = Method.post.rawValue
        request.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        request.setValue(encodedHeader(title), forHTTPHeaderField: "x-file-title")
        try await attachAuthorization(to: &request)
        do {
            let (responseData, response) = try await session.upload(for: request, from: data)
            return try decode(responseData, response: response)
        } catch let error as APIError {
            throw error
        } catch {
            throw map(error)
        }
    }

    /// 分片可续传上传:PUT 一个分片(原始二进制)到 /media/uploads/:id/part/:index。
    func putData<Response: Decodable & Sendable>(_ path: String, data: Data, contentType: String = "application/octet-stream") async throws -> Response {
        guard let baseURL else {
            throw APIError.invalidConfiguration
        }
        var request = URLRequest(url: endpoint(path: path, baseURL: baseURL), timeoutInterval: timeout)
        request.httpMethod = Method.put.rawValue
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        try await attachAuthorization(to: &request)
        do {
            let (responseData, response) = try await session.upload(for: request, from: data)
            return try decode(responseData, response: response)
        } catch let error as APIError {
            throw error
        } catch {
            throw map(error)
        }
    }

    func uploadVideo(
        at fileURL: URL,
        title: String,
        courtName: String,
        duration: TimeInterval,
        highlightClipID: UUID? = nil
    ) async throws -> CloudVideo {
        guard let baseURL else {
            throw APIError.invalidConfiguration
        }
        var request = URLRequest(url: endpoint(path: "/videos/upload", baseURL: baseURL), timeoutInterval: timeout)
        request.httpMethod = Method.post.rawValue
        request.setValue(videoContentType(for: fileURL), forHTTPHeaderField: "Content-Type")
        request.setValue(encodedHeader(title), forHTTPHeaderField: "x-video-title")
        request.setValue(encodedHeader(courtName), forHTTPHeaderField: "x-court-name")
        request.setValue(String(duration), forHTTPHeaderField: "x-video-duration")
        if let highlightClipID {
            request.setValue(highlightClipID.uuidString, forHTTPHeaderField: "x-highlight-clip-id")
        }
        try await attachAuthorization(to: &request)

        do {
            let (responseData, response) = try await session.upload(for: request, fromFile: fileURL)
            return try decode(responseData, response: response)
        } catch let error as APIError {
            throw error
        } catch {
            throw map(error)
        }
    }

    private func request<Request: Encodable, Response: Decodable & Sendable>(
        _ path: String,
        method: Method,
        body: Request?,
        retryCount: Int
    ) async throws -> Response {
        guard let baseURL else {
            throw APIError.invalidConfiguration
        }

        var request = URLRequest(url: endpoint(path: path, baseURL: baseURL), timeoutInterval: timeout)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        try await attachAuthorization(to: &request)

        var attemptsRemaining = retryCount
        var attempt = 0
        while true {
            do {
                let (data, response) = try await session.data(for: request)
                return try decode(data, response: response)
            } catch let error as APIError {
                guard attemptsRemaining > 0, error.isRetryable else { throw error }
                attemptsRemaining -= 1
                attempt += 1
                try await Task.sleep(for: .milliseconds(250 * attempt))
            } catch {
                let mapped = map(error)
                guard attemptsRemaining > 0, mapped.isRetryable else { throw mapped }
                attemptsRemaining -= 1
                attempt += 1
                try await Task.sleep(for: .milliseconds(250 * attempt))
            }
        }
    }

    private func attachAuthorization(to request: inout URLRequest) async throws {
        if let token = await tokenProvider.userToken(), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    private func decode<Response: Decodable>(_ data: Data, response: URLResponse) throws -> Response {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let payload = try? decoder.decode(APIErrorEnvelope.self, from: data)
            if httpResponse.statusCode == 401 {
                throw APIError.unauthorized
            }
            if httpResponse.statusCode >= 500, payload == nil {
                throw APIError.serverUnavailable
            }
            throw APIError.rejected(
                payload?.error.message ?? "请求失败，请稍后重试。",
                job: payload?.data?.job
            )
        }
        do {
            return try decoder.decode(APIEnvelope<Response>.self, from: data).data
        } catch {
            throw APIError.invalidResponse
        }
    }

    private func endpoint(path: String, baseURL: URL) -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return path.split(separator: "/").reduce(baseURL) { url, component in
                url.appendingPathComponent(String(component))
            }
        }
        let segments = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = String(segments[0])
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        let normalizedPath = rawPath.hasPrefix("/") ? rawPath : "/\(rawPath)"
        components.path = basePath + normalizedPath
        if segments.count == 2 {
            components.percentEncodedQuery = String(segments[1])
        }
        return components.url ?? baseURL
    }

    private func encodedHeader(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    }

    private func videoContentType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "mp4", "m4v":
            "video/mp4"
        case "mov", "qt":
            "video/quicktime"
        default:
            "video/quicktime"
        }
    }

    private func map(_ error: Error) -> APIError {
        guard let error = error as? URLError else {
            return .serverUnavailable
        }
        switch error.code {
        case .timedOut:
            return .timeout
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
            return .serverUnavailable
        default:
            return .serverUnavailable
        }
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

struct EmptyRequest: Encodable, Sendable {}

struct APIEventStreamMessage: Decodable, Sendable {
    let type: String
    let data: APIEventStreamData?
    let at: String
}

struct APIEventStreamData: Decodable, Sendable {
    let userId: String?
    let source: String?
    let action: String?
    let id: String?
    let state: String?
    let postId: String?
    let commentCount: Int?
}

private struct APIEnvelope<Data: Decodable>: Decodable {
    let success: Bool
    let data: Data
    let requestId: String
}

private struct APIErrorEnvelope: Decodable {
    let success: Bool
    let error: APIErrorPayload
    let data: APIErrorData?
    let requestId: String?
}

private struct APIErrorPayload: Decodable {
    let code: String
    let message: String
}

private struct APIErrorData: Decodable {
    let job: RemoteAIJob?
}
