import Foundation

enum RuntimeEnvironmentConfigurationError: Error, Equatable {
    case insecureProductionAPI
    case namespaceDoesNotMatchEnvironment(String)
    case environmentsNotIsolated(String)
}

struct RuntimeEnvironmentConfiguration: Codable, Hashable, Sendable {
    let environment: BackendEnvironment
    let apiBaseURL: URL
    let databaseNamespace: String
    let storageNamespace: String
    let featureFlagNamespace: String

    init(
        environment: BackendEnvironment,
        apiBaseURL: URL,
        databaseNamespace: String,
        storageNamespace: String,
        featureFlagNamespace: String
    ) throws {
        if environment == .production, apiBaseURL.scheme?.lowercased() != "https" {
            throw RuntimeEnvironmentConfigurationError.insecureProductionAPI
        }
        let expectedPrefix = "\(environment.rawValue)."
        for namespace in [databaseNamespace, storageNamespace, featureFlagNamespace]
            where !namespace.hasPrefix(expectedPrefix) {
            throw RuntimeEnvironmentConfigurationError.namespaceDoesNotMatchEnvironment(namespace)
        }
        self.environment = environment
        self.apiBaseURL = apiBaseURL
        self.databaseNamespace = databaseNamespace
        self.storageNamespace = storageNamespace
        self.featureFlagNamespace = featureFlagNamespace
    }
}

enum EnvironmentIsolationPolicy {
    static func validate(_ configurations: [RuntimeEnvironmentConfiguration]) throws {
        guard Set(configurations.map(\.environment)).count == configurations.count else {
            throw RuntimeEnvironmentConfigurationError.environmentsNotIsolated("environment")
        }
        try requireUnique(configurations.map { $0.apiBaseURL.absoluteString }, resource: "api")
        try requireUnique(configurations.map(\.databaseNamespace), resource: "database")
        try requireUnique(configurations.map(\.storageNamespace), resource: "storage")
        try requireUnique(configurations.map(\.featureFlagNamespace), resource: "feature_flags")
    }

    private static func requireUnique(_ values: [String], resource: String) throws {
        guard Set(values).count == values.count else {
            throw RuntimeEnvironmentConfigurationError.environmentsNotIsolated(resource)
        }
    }
}
