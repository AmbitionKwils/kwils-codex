import Foundation

struct CameraCapability: Codable, Hashable, Sendable {
    let cameraSourceId: String
    let supportedResolutions: [CaptureResolution]
    let supportedFrameRates: [Int]
    let supportsRemoteControl: Bool
    let supportsCourtCalibration: Bool
    let supportsTimeSync: Bool
    let supportsHardwareEncoding: Bool
}

enum DeviceHealthIssue: String, Codable, CaseIterable, Hashable, Sendable {
    case lowBattery = "low_battery"
    case lowStorage = "low_storage"
    case thermalPressure = "thermal_pressure"
    case weakSignal = "weak_signal"
    case clockDrift = "clock_drift"
    case unavailable
}

struct DeviceHealth: Codable, Hashable, Sendable {
    let deviceId: String
    let connectionState: CameraConnectionState
    let batteryLevel: Int?
    let storageAvailableBytes: Int64?
    let temperatureCelsius: Double?
    let signalStrength: Int?
    let clockOffsetMilliseconds: Int?
    let lastSeenAt: Date?
    let issues: [DeviceHealthIssue]
}
