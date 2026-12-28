import Foundation
import OSLog

final class FrameInferenceScheduler: @unchecked Sendable {
    typealias Processor = @Sendable (PerceptionFrame) async -> Void

    private struct State {
        var pendingFrame: PerceptionFrame?
        var worker: Task<Void, Never>?
        var workerID: UUID?
        var requestedFramesPerSecond: Double = 0
        var captureTimes: [TimeInterval] = []
        var completionTimes: [TimeInterval] = []
        var latenciesMilliseconds: [Double] = []
        var lastInferenceStart: TimeInterval?
        var droppedInferenceFrames = 0
        var completedInferenceFrames = 0
    }

    private let lock = NSLock()
    private let processor: Processor
    private var state = State()

    init(processor: @escaping Processor) {
        self.processor = processor
    }

    func observeCapture() {
        lock.withLock {
            state.captureTimes.append(Self.now)
            Self.trim(&state.captureTimes, maximumCount: 180)
        }
    }

    func submit(_ frame: PerceptionFrame, requestedFramesPerSecond: Double) {
        lock.lock()
        state.captureTimes.append(Self.now)
        Self.trim(&state.captureTimes, maximumCount: 180)
        state.requestedFramesPerSecond = max(0, requestedFramesPerSecond)
        if state.pendingFrame != nil {
            state.droppedInferenceFrames += 1
        }
        state.pendingFrame = frame
        if state.worker == nil {
            let workerID = UUID()
            state.workerID = workerID
            state.worker = Task.detached(priority: .utility) { [weak self] in
                await self?.drain(workerID: workerID)
            }
        }
        lock.unlock()
    }

    func reset() {
        lock.withLock {
            state.worker?.cancel()
            state = State()
        }
    }

    func metrics() -> FrameInferenceMetrics {
        lock.withLock {
            let captureFPS = Self.framesPerSecond(from: state.captureTimes)
            let actualFPS = Self.framesPerSecond(from: state.completionTimes)
            let average = state.latenciesMilliseconds.isEmpty
                ? 0
                : state.latenciesMilliseconds.reduce(0, +) / Double(state.latenciesMilliseconds.count)
            let sorted = state.latenciesMilliseconds.sorted()
            let p95Index = sorted.isEmpty ? 0 : min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)
            return FrameInferenceMetrics(
                captureFramesPerSecond: captureFPS,
                requestedInferenceFramesPerSecond: state.requestedFramesPerSecond,
                actualInferenceFramesPerSecond: actualFPS,
                averageLatencyMilliseconds: average,
                p95LatencyMilliseconds: sorted.isEmpty ? 0 : sorted[p95Index],
                droppedInferenceFrames: state.droppedInferenceFrames,
                completedInferenceFrames: state.completedInferenceFrames
            )
        }
    }

    func waitUntilIdle(timeout: TimeInterval = 2) async -> Bool {
        let deadline = Self.now + max(0, timeout)
        while Self.now < deadline {
            let idle = lock.withLock { state.worker == nil && state.pendingFrame == nil }
            if idle { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return lock.withLock { state.worker == nil && state.pendingFrame == nil }
    }

    private func drain(workerID: UUID) async {
        while !Task.isCancelled {
            let wait = lock.withLock { () -> TimeInterval in
                guard state.requestedFramesPerSecond > 0, let last = state.lastInferenceStart else { return 0 }
                return max(0, (1 / state.requestedFramesPerSecond) - (Self.now - last))
            }
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }

            guard let frame = takePendingFrame(workerID: workerID) else { return }
            let started = Self.now
            lock.withLock { state.lastInferenceStart = started }
            await processor(frame)
            let completed = Self.now
            lock.withLock {
                guard state.workerID == workerID else { return }
                state.completedInferenceFrames += 1
                state.completionTimes.append(completed)
                state.latenciesMilliseconds.append((completed - started) * 1_000)
                Self.trim(&state.completionTimes, maximumCount: 180)
                Self.trim(&state.latenciesMilliseconds, maximumCount: 180)
            }
        }
        clearWorker(ifMatching: workerID)
    }

    private func takePendingFrame(workerID: UUID) -> PerceptionFrame? {
        lock.withLock {
            guard state.workerID == workerID else { return nil }
            guard let frame = state.pendingFrame else {
                state.worker = nil
                state.workerID = nil
                return nil
            }
            state.pendingFrame = nil
            return frame
        }
    }

    private func clearWorker(ifMatching workerID: UUID) {
        lock.withLock {
            guard state.workerID == workerID else { return }
            state.worker = nil
            state.workerID = nil
        }
    }

    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private static func trim<Value>(_ values: inout [Value], maximumCount: Int) {
        if values.count > maximumCount {
            values.removeFirst(values.count - maximumCount)
        }
    }

    private static func framesPerSecond(from timestamps: [TimeInterval]) -> Double {
        guard let first = timestamps.first, let last = timestamps.last, timestamps.count > 1, last > first else {
            return 0
        }
        return Double(timestamps.count - 1) / (last - first)
    }
}

struct InferenceBudgetController: Sendable {
    struct Configuration: Equatable, Sendable {
        let normalPoseFPS: Double
        let normalShuttleFPS: Double
        let normalOverlayFPS: Double
        let latencyPressureRatio: Double

        static let standard = Configuration(
            normalPoseFPS: 8,
            normalShuttleFPS: 15,
            normalOverlayFPS: 15,
            latencyPressureRatio: 0.85
        )
    }

    let configuration: Configuration
    let performanceTier: DevicePerformanceTier

    init(
        configuration: Configuration = .standard,
        performanceTier: DevicePerformanceTier = InferenceBudgetController.currentDeviceTier
    ) {
        self.configuration = configuration
        self.performanceTier = performanceTier
    }

    func budget(
        thermalState: PerceptionThermalState,
        averageLatencyMilliseconds: Double,
        features: PerceptionFeatureConfiguration
    ) -> InferenceBudget {
        guard features.hasInferenceWork else { return .inactive }

        let tierScale: Double
        switch performanceTier {
        case .constrained: tierScale = 0.55
        case .standard: tierScale = 0.8
        case .high: tierScale = 1
        }

        let thermalScale: Double
        switch thermalState {
        case .nominal: thermalScale = 1
        case .fair: thermalScale = 0.75
        case .serious: thermalScale = 0.4
        case .critical: thermalScale = 0
        }

        let captureLimit = Double(max(1, features.captureFramesPerSecond))
        var poseFPS = features.poseEnabled || features.playerTrackingEnabled
            ? min(captureLimit, configuration.normalPoseFPS * tierScale * thermalScale)
            : 0
        var shuttleFPS = features.shuttleEnabled
            ? min(captureLimit, configuration.normalShuttleFPS * tierScale * thermalScale)
            : 0
        var overlayFPS = features.overlayEnabled
            ? min(captureLimit, configuration.normalOverlayFPS * max(thermalScale, thermalState == .critical ? 0.2 : 0.4))
            : 0

        let activeFPS = max(poseFPS, shuttleFPS)
        if activeFPS > 0, averageLatencyMilliseconds > 0 {
            let availableMilliseconds = 1_000 / activeFPS
            if averageLatencyMilliseconds > availableMilliseconds * configuration.latencyPressureRatio {
                let latencyScale = max(0.25, availableMilliseconds / averageLatencyMilliseconds * 0.75)
                poseFPS *= latencyScale
                shuttleFPS *= latencyScale
                overlayFPS *= max(0.5, latencyScale)
            }
        }

        let reduced = thermalState != .nominal
            || averageLatencyMilliseconds > 0 && max(poseFPS, shuttleFPS) < max(
                features.poseEnabled || features.playerTrackingEnabled ? configuration.normalPoseFPS : 0,
                features.shuttleEnabled ? configuration.normalShuttleFPS : 0
            ) * tierScale
        let message: String
        if thermalState == .critical {
            message = "温度达到临界值，AI 已暂停；录像不受影响"
        } else if reduced {
            message = "AI 性能已降低；录像不受影响"
        } else {
            message = "AI 运行中"
        }
        return InferenceBudget(
            poseFramesPerSecond: poseFPS,
            shuttleFramesPerSecond: shuttleFPS,
            overlayFramesPerSecond: overlayFPS,
            thermalState: thermalState,
            isReduced: reduced,
            statusMessage: message
        )
    }

    static var currentDeviceTier: DevicePerformanceTier {
        let process = ProcessInfo.processInfo
        if process.processorCount >= 8 && process.physicalMemory >= 6_000_000_000 { return .high }
        if process.processorCount >= 6 && process.physicalMemory >= 4_000_000_000 { return .standard }
        return .constrained
    }
}

final class AIPerformanceMonitor: @unchecked Sendable {
    private let log = OSLog(subsystem: "com.kwils.app", category: "BadmintonPerception")

    func event(_ name: StaticString) {
        os_signpost(.event, log: log, name: name)
    }

    func begin(_ name: StaticString) -> OSSignpostID {
        let identifier = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: identifier)
        return identifier
    }

    func end(_ name: StaticString, identifier: OSSignpostID) {
        os_signpost(.end, log: log, name: name, signpostID: identifier)
    }
}

private extension NSLock {
    func withLock<Value>(_ operation: () throws -> Value) rethrows -> Value {
        lock()
        defer { unlock() }
        return try operation()
    }
}
