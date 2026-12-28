import Foundation

enum AIServiceState: Equatable, Hashable, Sendable {
    case unavailable(String)
    case ready
    case running
    case failed(String)

    var isAvailable: Bool {
        self == .ready || self == .running
    }
}

extension AIServiceState: Codable {
    private enum CodingKeys: String, CodingKey {
        case state
        case message
    }

    private enum State: String, Codable {
        case unavailable
        case ready
        case running
        case failed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(State.self, forKey: .state) {
        case .unavailable:
            self = .unavailable(try container.decode(String.self, forKey: .message))
        case .ready:
            self = .ready
        case .running:
            self = .running
        case .failed:
            self = .failed(try container.decode(String.self, forKey: .message))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .unavailable(let message):
            try container.encode(State.unavailable, forKey: .state)
            try container.encode(message, forKey: .message)
        case .ready:
            try container.encode(State.ready, forKey: .state)
        case .running:
            try container.encode(State.running, forKey: .state)
        case .failed(let message):
            try container.encode(State.failed, forKey: .state)
            try container.encode(message, forKey: .message)
        }
    }
}
