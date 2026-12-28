import Foundation
import Network
import Combine

enum CaptureSourceKind: String, CaseIterable, Codable, Sendable {
    case mobileDevice
    case djiCamera
    case industrialCamera
    case venueCamera
    case edgeGateway

    var label: String {
        switch self {
        case .mobileDevice: "本机摄像头"
        case .djiCamera: "大疆相机"
        case .industrialCamera: "工业相机"
        case .venueCamera: "场馆固定机位"
        case .edgeGateway: "Kwils 采集网关"
        }
    }
}

enum CaptureTransport: String, CaseIterable, Codable, Sendable {
    case avFoundation
    case vendorSDK
    case usbUVC
    case edgeGateway
    case rtsp
    case srt
    case webRTC

    var label: String {
        switch self {
        case .avFoundation: "本机直连"
        case .vendorSDK: "厂商 SDK"
        case .usbUVC: "USB / UVC"
        case .edgeGateway: "局域网网关"
        case .rtsp: "RTSP"
        case .srt: "SRT"
        case .webRTC: "WebRTC"
        }
    }
}

typealias CaptureSourceCapability = DeviceCapability

enum CaptureSourceConnectionState: String, Codable, Sendable {
    case discovered
    case connecting
    case ready
    case busy
    case offline
    case unsupported
}

struct CaptureSourceDescriptor: Identifiable, Equatable, Codable, Sendable {
    let id: String
    let name: String
    let kind: CaptureSourceKind
    let transport: CaptureTransport
    let connectionState: CaptureSourceConnectionState
    let capabilities: Set<CaptureSourceCapability>
    let endpointName: String?
    let controlBaseURL: URL?
    let protocolVersion: String?
    let pairingRequired: Bool
    let detail: String?
    let lastSeen: Date
}

extension CaptureSourceDescriptor {
    static var localCamera: CaptureSourceDescriptor {
        CaptureSourceDescriptor(
            id: "ios-local-camera",
            name: "iPhone 摄像头",
            kind: .mobileDevice,
            transport: .avFoundation,
            connectionState: .ready,
            capabilities: [.preview, .record, .pause, .onDeviceStorage],
            endpointName: nil,
            controlBaseURL: nil,
            protocolVersion: nil,
            pairingRequired: false,
            detail: "使用本机真实摄像头与麦克风",
            lastSeen: Date()
        )
    }
}

/// Legacy and professional recording engines share one lifecycle contract.
@MainActor
protocol CaptureSourceDriver: AnyObject {
    var captureSource: CaptureSourceDescriptor { get }
    var state: CaptureDeviceState { get }

    func prepare()
    func activatePreview()
    func startRecording()
    func pauseRecording()
    func resumeRecording()
    func stopRecording()
}

enum CaptureSourceIntegrationPolicy {
    static func preferredTransport(for kind: CaptureSourceKind) -> CaptureTransport {
        switch kind {
        case .mobileDevice:
            .avFoundation
        case .djiCamera:
            .vendorSDK
        case .industrialCamera, .venueCamera, .edgeGateway:
            .edgeGateway
        }
    }
}

extension CameraRecorder: CaptureSourceDriver {
    var captureSource: CaptureSourceDescriptor {
        CaptureSourceDescriptor(
            id: activeSlotID ?? "ios-fallback-camera",
            name: availableSlots.first(where: { $0.id == activeSlotID })?.name ?? "iPhone 摄像头",
            kind: .mobileDevice,
            transport: .avFoundation,
            connectionState: state.isReadyForCapture ? .ready : .connecting,
            capabilities: [.preview, .record, .pause, .onDeviceStorage],
            endpointName: nil,
            controlBaseURL: nil,
            protocolVersion: nil,
            pairingRequired: false,
            detail: audioStatus.isSilent ? "使用本机真实摄像头（无声）" : "使用本机真实摄像头与麦克风",
            lastSeen: Date()
        )
    }
}

@MainActor
final class CaptureSourceDiscovery: ObservableObject {
    static let serviceType = "_kwils._tcp"

    enum ScanState: Equatable {
        case idle
        case scanning
        case unavailable(String)
    }

    @Published private(set) var sources: [CaptureSourceDescriptor] = []
    @Published private(set) var scanState: ScanState = .idle

    private let queue = DispatchQueue(label: "com.kwils.capture.discovery")
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
#if DEBUG
        if ProcessInfo.processInfo.environment["KWILS_UI_TEST_PRO_CAPTURE"] == "1" {
            sources = [Self.makeDescriptor(
                name: "自动化测试镜头",
                type: Self.serviceType,
                domain: "local.",
                txt: [
                    "control_url": "http://127.0.0.1:9480",
                    "protocol_version": "1.0",
                    "source_kind": "industrial",
                    "pairing_required": "false",
                    "capabilities": "preview,record,pause,remoteControl,timecode"
                ]
            )]
            scanState = .scanning
            return
        }
#endif
        scanState = .scanning

        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil),
            using: NWParameters.tcp
        )
        browser.stateUpdateHandler = { [weak self] state in
            let failure: String?
            switch state {
            case .failed(let error), .waiting(let error):
                failure = error.localizedDescription
            default:
                failure = nil
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let failure {
                    self.scanState = .unavailable(failure)
                } else if state == .cancelled {
                    self.scanState = .idle
                } else {
                    self.scanState = .scanning
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let sources = results.compactMap(Self.makeDescriptor)
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            Task { @MainActor [weak self] in
                self?.sources = sources
            }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    func restart() {
        stop()
        start()
    }

    func stop() {
        browser?.cancel()
        browser = nil
        scanState = .idle
    }

    nonisolated private static func makeDescriptor(from result: NWBrowser.Result) -> CaptureSourceDescriptor? {
        guard case let .service(name, type, domain, _) = result.endpoint else { return nil }
        let txt: [String: String]
        if case .bonjour(let record) = result.metadata {
            txt = record.dictionary
        } else {
            txt = [:]
        }
        return makeDescriptor(name: name, type: type, domain: domain, txt: txt)
    }

    nonisolated static func makeDescriptor(
        name: String,
        type: String,
        domain: String,
        txt: [String: String]
    ) -> CaptureSourceDescriptor {
        let controlURL = validatedControlURL(txt["control_url"] ?? txt["base_url"])
        let capabilities = parsedCapabilities(txt["capabilities"])
        return CaptureSourceDescriptor(
            id: "\(name)|\(type)|\(domain)",
            name: name,
            kind: parsedKind(txt["source_kind"]),
            transport: .edgeGateway,
            connectionState: controlURL == nil ? .unsupported : .discovered,
            capabilities: capabilities,
            endpointName: name,
            controlBaseURL: controlURL,
            protocolVersion: txt["protocol_version"],
            pairingRequired: txt["pairing_required"] != "false",
            detail: controlURL == nil
                ? "已发现设备，但未发布安全控制地址"
                : "同一局域网可连接 · \(capabilities.count) 项采集能力",
            lastSeen: Date()
        )
    }

    nonisolated private static func validatedControlURL(_ value: String?) -> URL? {
        guard
            let value,
            let url = URL(string: value),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            url.host != nil
        else { return nil }
        return url
    }

    nonisolated private static func parsedKind(_ value: String?) -> CaptureSourceKind {
        switch value {
        case "dji": .djiCamera
        case "industrial": .industrialCamera
        case "venue": .venueCamera
        default: .edgeGateway
        }
    }

    nonisolated private static func parsedCapabilities(_ value: String?) -> Set<CaptureSourceCapability> {
        let parsed = Set((value ?? "preview,record,pause,remoteControl,timecode,multiCamera")
            .split(separator: ",")
            .compactMap { CaptureSourceCapability(rawValue: String($0)) })
        return parsed.isEmpty ? [.preview, .record, .remoteControl] : parsed
    }
}

private extension CaptureDeviceState {
    var isReadyForCapture: Bool {
        switch self {
        case .ready, .recording, .paused:
            true
        default:
            false
        }
    }
}
