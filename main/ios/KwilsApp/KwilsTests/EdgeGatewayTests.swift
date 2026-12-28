import XCTest
import CryptoKit
@testable import Kwils

@MainActor
final class EdgeGatewayTests: XCTestCase {
    func testBonjourDescriptorRequiresControlURLAndParsesCapabilities() {
        let source = CaptureSourceDiscovery.makeDescriptor(
            name: "Court Gateway",
            type: CaptureSourceDiscovery.serviceType,
            domain: "local.",
            txt: [
                "control_url": "http://192.168.1.20:9480",
                "protocol_version": "1.0",
                "source_kind": "industrial",
                "pairing_required": "true",
                "capabilities": "preview,record,pause,timecode"
            ]
        )

        XCTAssertEqual(source.kind, .industrialCamera)
        XCTAssertEqual(source.connectionState, .discovered)
        XCTAssertEqual(source.controlBaseURL?.absoluteString, "http://192.168.1.20:9480")
        XCTAssertEqual(source.protocolVersion, "1.0")
        XCTAssertTrue(source.pairingRequired)
        XCTAssertEqual(source.capabilities, [.preview, .record, .pause, .timecode])
    }

    func testBonjourDescriptorWithoutControlURLIsNotConnectable() {
        let source = CaptureSourceDiscovery.makeDescriptor(
            name: "Legacy Gateway",
            type: CaptureSourceDiscovery.serviceType,
            domain: "local.",
            txt: [:]
        )

        XCTAssertEqual(source.connectionState, .unsupported)
        XCTAssertNil(source.controlBaseURL)
    }

    func testGatewayClientUsesBearerTokenForAuthenticatedSameOriginRequests() async throws {
        let credentials = TestGatewayCredentials()
        await credentials.save(token: "test-token", for: "gateway-1")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EdgeGatewayURLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        EdgeGatewayURLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/cameras")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Kwils-Protocol-Version"), "1")
            let body = """
            [{"id":"cam-1","name":"Court 01","model":"Industrial","resolution":"4K","frames_per_second":60,"status":"ready"}]
            """.data(using: .utf8)!
            return (200, body, "application/json")
        }
        defer { EdgeGatewayURLProtocolStub.handler = nil }

        let client = EdgeGatewayClient(
            baseURL: URL(string: "http://192.168.1.20:9480")!,
            session: session,
            credentials: credentials
        )
        let cameras = try await client.cameras(gatewayID: "gateway-1")

        XCTAssertEqual(cameras.first?.framesPerSecond, 60)
    }

    func testPairingPersistsReturnedTokenWithoutAdvertisingIt() async throws {
        let credentials = TestGatewayCredentials()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EdgeGatewayURLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        EdgeGatewayURLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/pairings")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = """
            {"gateway_id":"gateway-1","access_token":"paired-token"}
            """.data(using: .utf8)!
            return (200, body, "application/json")
        }
        defer { EdgeGatewayURLProtocolStub.handler = nil }

        let client = EdgeGatewayClient(
            baseURL: URL(string: "http://192.168.1.20:9480")!,
            session: session,
            credentials: credentials
        )
        _ = try await client.pair(code: "123456", clientName: "Test iPhone")

        let saved = await credentials.token(for: "gateway-1")
        XCTAssertEqual(saved, "paired-token")
    }

    func testKeychainCredentialPersistsAcrossStoreInstancesAndCanBeRevoked() async {
        let service = "com.kwils.edge-gateway.tests.\(UUID().uuidString)"
        let keychain = InMemoryEdgeGatewayKeychain()
        let first = EdgeGatewayCredentialStore(service: service, keychain: keychain)
        let second = EdgeGatewayCredentialStore(service: service, keychain: keychain)
        let gatewayID = "gateway-keychain-persistence"

        await first.save(token: "ephemeral-test-token", for: gatewayID)
        let restored = await second.token(for: gatewayID)
        XCTAssertEqual(restored, "ephemeral-test-token")

        await second.removeToken(for: gatewayID)
        let removed = await first.token(for: gatewayID)
        XCTAssertNil(removed)
    }

    func testUnfinalizedManifestCannotBeDownloaded() async {
        let client = EdgeGatewayClient(baseURL: URL(string: "http://192.168.1.20:9480")!)
        let manifest = EdgeGatewayRecordingManifest(
            sessionID: "session-1",
            fileName: "match.mp4",
            fileURL: URL(string: "http://192.168.1.20:9480/files/match.mp4")!,
            mimeType: "video/mp4",
            byteSize: 100,
            durationSeconds: 12,
            checksumSHA256: nil,
            finalized: false
        )

        do {
            _ = try await client.download(manifest, gatewayID: "gateway-1")
            XCTFail("Expected recordingNotFinalized")
        } catch {
            XCTAssertEqual(error as? EdgeGatewayError, .recordingNotFinalized)
        }
    }

    func testFinalizedDownloadVerifiesSizeAndChecksum() async throws {
        let payload = Data("kwils-recording".utf8)
        let credentials = TestGatewayCredentials()
        await credentials.save(token: "test-token", for: "gateway-1")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EdgeGatewayURLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        EdgeGatewayURLProtocolStub.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            return (200, payload, "video/mp4")
        }
        defer { EdgeGatewayURLProtocolStub.handler = nil }
        let checksum = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let manifest = EdgeGatewayRecordingManifest(
            sessionID: "session-1",
            fileName: "match.mp4",
            fileURL: URL(string: "http://192.168.1.20:9480/files/match.mp4")!,
            mimeType: "video/mp4",
            byteSize: Int64(payload.count),
            durationSeconds: 12,
            checksumSHA256: checksum,
            finalized: true
        )
        let client = EdgeGatewayClient(
            baseURL: URL(string: "http://192.168.1.20:9480")!,
            session: session,
            credentials: credentials
        )

        let downloaded = try await client.download(manifest, gatewayID: "gateway-1")

        XCTAssertEqual(try Data(contentsOf: downloaded), payload)
    }

    func testFinalizedDownloadRejectsChecksumMismatch() async {
        let payload = Data("kwils-recording".utf8)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EdgeGatewayURLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        EdgeGatewayURLProtocolStub.handler = { _ in (200, payload, "video/mp4") }
        defer { EdgeGatewayURLProtocolStub.handler = nil }
        let manifest = EdgeGatewayRecordingManifest(
            sessionID: "session-1",
            fileName: "match.mp4",
            fileURL: URL(string: "http://192.168.1.20:9480/files/match.mp4")!,
            mimeType: "video/mp4",
            byteSize: Int64(payload.count),
            durationSeconds: 12,
            checksumSHA256: String(repeating: "0", count: 64),
            finalized: true
        )
        let client = EdgeGatewayClient(
            baseURL: URL(string: "http://192.168.1.20:9480")!,
            session: session,
            credentials: TestGatewayCredentials()
        )

        do {
            _ = try await client.download(manifest, gatewayID: "gateway-1")
            XCTFail("Expected integrity failure")
        } catch {
            XCTAssertEqual(error as? EdgeGatewayError, .recordingIntegrityFailed("SHA-256 不一致"))
        }
    }
}

private actor TestGatewayCredentials: EdgeGatewayCredentialProviding {
    private var tokens: [String: String] = [:]

    func token(for gatewayID: String) -> String? { tokens[gatewayID] }
    func save(token: String, for gatewayID: String) { tokens[gatewayID] = token }
    func removeToken(for gatewayID: String) { tokens.removeValue(forKey: gatewayID) }
}

private final class InMemoryEdgeGatewayKeychain: EdgeGatewayKeychainStoring, @unchecked Sendable {
    private struct Key: Hashable {
        let service: String
        let account: String
    }

    private let lock = NSLock()
    private var items: [Key: Data] = [:]

    func read(service: String, account: String) -> Data? {
        lock.withLock { items[Key(service: service, account: account)] }
    }

    func write(_ data: Data, service: String, account: String) {
        lock.withLock { items[Key(service: service, account: account)] = data }
    }

    func delete(service: String, account: String) {
        lock.withLock { _ = items.removeValue(forKey: Key(service: service, account: account)) }
    }
}

private final class EdgeGatewayURLProtocolStub: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data, String))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw URLError(.badServerResponse) }
            let (status, data, contentType) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: ["Content-Type": contentType]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
