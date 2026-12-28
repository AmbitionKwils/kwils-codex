import Foundation

enum BackendEnvironment: String, Codable, CaseIterable, Hashable, Sendable {
    case development
    case staging
    case production

    static func current(
        bundle: Bundle = .main,
        processInfo: ProcessInfo = .processInfo
    ) -> BackendEnvironment {
#if DEBUG
        if let override = processInfo.environment["KWILS_APP_ENV"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           let value = BackendEnvironment(rawValue: override) {
            return value
        }
#endif
        if let configured = bundle.object(forInfoDictionaryKey: "KWILSAPIEnvironment") as? String,
           let value = BackendEnvironment(rawValue: configured.lowercased()) {
            return value
        }
#if DEBUG
        return .development
#else
        return .production
#endif
    }
}

enum BackendRuntimeConfiguration {
    static var environment: BackendEnvironment {
        BackendEnvironment.current()
    }

    static var baseURL: URL? {
#if DEBUG
        if let override = ProcessInfo.processInfo.environment["KWILS_API_BASE_URL"] {
            return validatedURL(from: override, allowHTTP: true)
        }
#endif

        let bundle = Bundle.main
        let keys = keys(for: environment)
#if DEBUG
        let allowHTTP = true
#else
        let allowHTTP = false
#endif

        for key in keys {
            guard let value = bundle.object(forInfoDictionaryKey: key) as? String,
                  let url = validatedURL(from: value, allowHTTP: allowHTTP) else {
                continue
            }
            return url
        }
        return nil
    }

    private static func keys(for environment: BackendEnvironment) -> [String] {
        switch environment {
        case .development:
            return ["KWILSAPIBaseURLDevelopment", "KWILSAPIBaseURLDebug", "KWILSAPIBaseURL"]
        case .staging:
            return ["KWILSAPIBaseURLStaging", "KWILSAPIBaseURL"]
        case .production:
            return ["KWILSAPIBaseURLProduction", "KWILSAPIBaseURLRelease", "KWILSAPIBaseURL"]
        }
    }

    private static func validatedURL(from value: String, allowHTTP: Bool) -> URL? {
        guard
            let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
            let host = url.host,
            !host.hasSuffix(".example"),
            url.scheme == "https" || (allowHTTP && url.scheme == "http")
        else {
            return nil
        }
        return url
    }
}

enum AppEntitlement: String, CaseIterable, Codable, Sendable {
    case aiHighlights
    case cloud200GB
    case highQualityExport
    case advancedAnalytics
    case cloudAI
    case multiCamera
    case priorityProcessing
    case automaticDirector
    case advancedExport
    case largerCloudQuota
}

enum ProductCapability: String, CaseIterable, Sendable {
    case basicRecording
    case community
    case basicHighlights
    case advancedAnalysis
    case automaticDirector
    case advancedExport
    case largerCloudQuota
}

enum SubscriptionStatus: String, Codable, Sendable {
    case guest
    case free
    case active
    case expired
    case cancelled
}

struct AuthenticatedUser: Sendable, Equatable {
    let id: UUID
    let accountNumber: String?
    let profile: RemoteProfile
}

struct AuthenticatedSession: Sendable, Equatable {
    let user: AuthenticatedUser
    let subscription: RemoteSubscription?
}

enum AuthState: Sendable, Equatable {
    case unknown
    case loading
    case guest
    case authenticated(AuthenticatedUser)
    case error(String)
}

struct UpdateProfileRequest: Codable, Sendable {
    let username: String?
    let displayName: String?
    let avatarPath: String?
    let bio: String?
}

struct SessionBootstrapResponse: Codable, Sendable {
    let profile: RemoteProfile
    let subscription: RemoteSubscription?
}

struct DeleteAccountResponse: Codable, Sendable {
    let deleted: Bool
}

private struct AccountDeletionConfirmation: Codable, Sendable {
    let confirm: Bool
}

enum BackendFeatureUnavailableError: LocalizedError {
    case signInWithApple

    var errorDescription: String? {
        switch self {
        case .signInWithApple:
            return "当前后端尚未接入 Sign in with Apple。"
        }
    }
}

protocol BackendServing: Sendable {
    func storedToken() async -> String?
    func clearStoredToken() async
    func signIn(accountNumber: String, password: String) async throws -> AuthenticationResponse
    func register(accountNumber: String, password: String, nickname: String) async throws -> AuthenticationResponse
    func restoreSession() async throws -> SessionBootstrapResponse
    func currentProfile() async throws -> RemoteProfile
    func updateProfile(_ request: UpdateProfileRequest) async throws -> RemoteProfile
    func deleteAccount() async throws -> DeleteAccountResponse
    func currentSubscription() async throws -> RemoteSubscription
    func cloudUsage() async throws -> CloudUsage
    func cloudFiles() async throws -> [CloudFile]
    func cloudVideos() async throws -> [CloudVideo]
    func uploadImage(data: Data, mimeType: String, title: String) async throws -> CloudFile
    func deleteCloudFile(id: UUID) async throws -> DeletedResponse
    func deleteCloudVideo(id: UUID) async throws -> DeletedResponse
    func cloudImageData(path: String) async throws -> Data
}

actor BackendClient: BackendServing {
    private let apiClient: APIClient
    private let tokenStore: any UserTokenStoring

    init(
        apiClient: APIClient = APIClient(),
        tokenStore: SecureTokenStore = .shared
    ) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
    }

    init(
        apiClient: APIClient,
        tokenStore: any UserTokenStoring
    ) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
    }

    func storedToken() async -> String? {
        await tokenStore.userToken()
    }

    func clearStoredToken() async {
        await tokenStore.clear()
    }

    func signIn(accountNumber: String, password: String) async throws -> AuthenticationResponse {
        let response: AuthenticationResponse = try await apiClient.post(
            "/auth/login",
            body: CredentialsRequest(accountNumber: accountNumber, password: password)
        )
        try await persistAuthenticationToken(response.token)
        return response
    }

    func register(accountNumber: String, password: String, nickname: String) async throws -> AuthenticationResponse {
        let response: AuthenticationResponse = try await apiClient.post(
            "/auth/register",
            body: RegisterRequest(accountNumber: accountNumber, password: password, nickname: nickname)
        )
        try await persistAuthenticationToken(response.token)
        return response
    }

    func restoreSession() async throws -> SessionBootstrapResponse {
        try await apiClient.get("/auth/session")
    }

    func currentProfile() async throws -> RemoteProfile {
        try await apiClient.get("/user/profile")
    }

    func updateProfile(_ request: UpdateProfileRequest) async throws -> RemoteProfile {
        try await apiClient.put("/user/profile", body: request)
    }

    /// `DELETE /user/account` is rejected by the server (409); the formal flow is
    /// `POST /user/account/deletion` with explicit confirmation, which returns the job state.
    func deleteAccount() async throws -> DeleteAccountResponse {
        let job: AccountDeletionJob = try await apiClient.post(
            "/user/account/deletion",
            body: AccountDeletionConfirmation(confirm: true)
        )
        return DeleteAccountResponse(deleted: job.state == .completed)
    }

    func currentSubscription() async throws -> RemoteSubscription {
        try await apiClient.get("/subscriptions/me")
    }

    func cloudUsage() async throws -> CloudUsage {
        try await apiClient.get("/storage/usage")
    }

    func cloudFiles() async throws -> [CloudFile] {
        let response: CloudFilesResponse = try await apiClient.get("/storage/files")
        return response.files
    }

    func cloudVideos() async throws -> [CloudVideo] {
        try await apiClient.get("/videos")
    }

    func uploadImage(data: Data, mimeType: String, title: String) async throws -> CloudFile {
        try await apiClient.uploadImage(data: data, mimeType: mimeType, title: title)
    }

    func deleteCloudFile(id: UUID) async throws -> DeletedResponse {
        try await apiClient.delete("/storage/files/\(id.uuidString.lowercased())")
    }

    func deleteCloudVideo(id: UUID) async throws -> DeletedResponse {
        try await apiClient.delete("/videos/\(id.uuidString.lowercased())")
    }

    func cloudImageData(path: String) async throws -> Data {
        try await apiClient.downloadData(path)
    }

    private func persistAuthenticationToken(_ token: String) async throws {
        guard !token.isEmpty else {
            throw APIError.invalidResponse
        }
        try await tokenStore.save(token)
    }
}

struct AuthRepository: Sendable {
    let backend: any BackendServing

    func restoreSession() async throws -> AuthenticatedSession {
        let response = try await backend.restoreSession()
        return AuthenticatedSession(
            user: AuthenticatedUser(
                id: response.profile.id,
                accountNumber: response.profile.accountNumber,
                profile: response.profile
            ),
            subscription: response.subscription
        )
    }

    func signIn(accountNumber: String, password: String) async throws -> AuthenticatedSession {
        let response = try await backend.signIn(accountNumber: accountNumber, password: password)
        return AuthenticatedSession(
            user: AuthenticatedUser(id: response.profile.id, accountNumber: response.profile.accountNumber, profile: response.profile),
            subscription: response.subscription
        )
    }

    func register(accountNumber: String, password: String, nickname: String) async throws -> AuthenticatedSession {
        let response = try await backend.register(accountNumber: accountNumber, password: password, nickname: nickname)
        return AuthenticatedSession(
            user: AuthenticatedUser(id: response.profile.id, accountNumber: response.profile.accountNumber, profile: response.profile),
            subscription: response.subscription
        )
    }

    func deleteAccount() async throws -> DeleteAccountResponse {
        try await backend.deleteAccount()
    }

    func clearSession() async {
        await backend.clearStoredToken()
    }

    func hasStoredSession() async -> Bool {
        await backend.storedToken() != nil
    }
}

struct ProfileRepository: Sendable {
    let backend: any BackendServing

    func fetch() async throws -> RemoteProfile {
        try await backend.currentProfile()
    }

    func update(_ request: UpdateProfileRequest) async throws -> RemoteProfile {
        try await backend.updateProfile(request)
    }
}

struct MediaRepository: Sendable {
    let backend: any BackendServing

    func fetchCloudVideos() async throws -> [CloudVideo] {
        try await backend.cloudVideos()
    }

    func uploadImage(data: Data, mimeType: String, title: String) async throws -> CloudFile {
        try await backend.uploadImage(data: data, mimeType: mimeType, title: title)
    }

    func deleteVideo(id: UUID) async throws {
        _ = try await backend.deleteCloudVideo(id: id)
    }

    func downloadImageData(path: String) async throws -> Data {
        try await backend.cloudImageData(path: path)
    }
}

struct SubscriptionRepository: Sendable {
    let backend: any BackendServing

    func fetchCurrent() async throws -> RemoteSubscription {
        try await backend.currentSubscription()
    }
}

struct CloudUsageRepository: Sendable {
    let backend: any BackendServing

    func fetchUsage() async throws -> CloudUsage {
        try await backend.cloudUsage()
    }

    func fetchFiles() async throws -> [CloudFile] {
        try await backend.cloudFiles()
    }

    func deleteFile(id: UUID) async throws {
        _ = try await backend.deleteCloudFile(id: id)
    }
}

@MainActor
final class AuthService {
    private let repository: AuthRepository

    private(set) var state: AuthState = .unknown
    private(set) var session: AuthenticatedSession?

    init(repository: AuthRepository) {
        self.repository = repository
    }

    func restoreSession() async {
        state = .loading
        guard await repository.hasStoredSession() else {
            session = nil
            state = .guest
            return
        }

        do {
            let restored = try await repository.restoreSession()
            session = restored
            state = .authenticated(restored.user)
        } catch {
            session = nil
            await repository.clearSession()
            state = .error((error as? LocalizedError)?.errorDescription ?? "登录状态恢复失败。")
        }
    }

    func signIn(accountNumber: String, password: String) async throws -> AuthenticatedSession {
        state = .loading
        do {
            let restored = try await repository.signIn(accountNumber: accountNumber, password: password)
            session = restored
            state = .authenticated(restored.user)
            return restored
        } catch {
            session = nil
            state = .error((error as? LocalizedError)?.errorDescription ?? "登录失败。")
            throw error
        }
    }

    func register(accountNumber: String, password: String, nickname: String) async throws -> AuthenticatedSession {
        state = .loading
        do {
            let restored = try await repository.register(accountNumber: accountNumber, password: password, nickname: nickname)
            session = restored
            state = .authenticated(restored.user)
            return restored
        } catch {
            session = nil
            state = .error((error as? LocalizedError)?.errorDescription ?? "注册失败。")
            throw error
        }
    }

    func signOut() async {
        await repository.clearSession()
        session = nil
        state = .guest
    }

    @discardableResult
    func deleteAccount() async throws -> Bool {
        let response = try await repository.deleteAccount()
        // Keep the session if the server did not finish deletion, so the user can retry.
        guard response.deleted else { return false }
        await repository.clearSession()
        session = nil
        state = .guest
        return true
    }

    func refreshSession() async {
        await restoreSession()
    }

    func signInWithApple() async throws -> AuthenticatedSession {
        throw BackendFeatureUnavailableError.signInWithApple
    }
}

@MainActor
final class EntitlementService {
    private let repository: SubscriptionRepository
    private(set) var subscription: RemoteSubscription?
    private(set) var granted: Set<AppEntitlement> = []

    init(repository: SubscriptionRepository) {
        self.repository = repository
    }

    func refresh() async throws -> RemoteSubscription {
        let current = try await repository.fetchCurrent()
        sync(current)
        return current
    }

    func sync(_ subscription: RemoteSubscription?) {
        self.subscription = subscription
        let values = subscription?.entitlements.compactMap(AppEntitlement.init(rawValue:)) ?? []
        granted = Set(values)
    }

    func has(_ entitlement: AppEntitlement) -> Bool {
        granted.contains(entitlement)
    }

    func hasCapability(_ capability: ProductCapability) -> Bool {
        switch capability {
        case .basicRecording, .community, .basicHighlights:
            return true
        case .advancedAnalysis:
            return has(.advancedAnalytics)
        case .automaticDirector:
            return has(.automaticDirector)
        case .advancedExport:
            return has(.advancedExport) || has(.highQualityExport)
        case .largerCloudQuota:
            return has(.largerCloudQuota) || has(.cloud200GB)
        }
    }
}
