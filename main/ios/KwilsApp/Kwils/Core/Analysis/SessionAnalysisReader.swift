import Foundation

// ============================================================================
// SessionAnalysis Read-Only Consumer
// ----------------------------------------------------------------------------
// 只读消费 `RecordingSessionManager.writeAnalysisData(_:sessionID:)` 落盘在
// `<sessionDir>/metadata/analysis.json` 的 `SessionAnalysis` 契约，不新建平行存储，
// 不修改采集核心。文件缺失时返回 `.missing`（诚实空状态），损坏时返回 `.failed`。
// ============================================================================

enum SessionAnalysisLoadError: Error, Equatable, LocalizedError, Sendable {
    case unreadableFile(String)
    case corruptedPayload(String)

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "无法读取本场会话的分析记录，请稍后重试。"
        case .corruptedPayload:
            return "本场会话的分析文件格式异常，暂无法解析记分事件。"
        }
    }
}

enum SessionAnalysisLookupResult: Equatable, Sendable {
    case loaded(SessionAnalysis, sourceURL: URL)
    case missing
    case failed(SessionAnalysisLoadError)
}

protocol SessionAnalysisReading: Sendable {
    func loadAnalysis(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?
    ) async -> SessionAnalysisLookupResult
}

extension SessionAnalysisReading {
    func loadAnalysis(for asset: RecordingAsset) async -> SessionAnalysisLookupResult {
        await loadAnalysis(
            sessionID: asset.sessionID,
            assetID: asset.id,
            localVideoURL: asset.localURL
        )
    }
}

enum SessionAnalysisLocator {
    /// 与 `RecordingSessionManager` 一致的默认会话根目录：`<ApplicationSupport>/Kwils/Sessions`。
    static func defaultSessionsRootURL() -> URL {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )) ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("Kwils", isDirectory: true)
            .appendingPathComponent("Sessions", isDirectory: true)
    }

    /// 按确定性优先级推导只读 `analysis.json` 候选路径：
    /// 1. 若本地视频位于 `<sessionDir>/exports/...` 或 `<sessionDir>/camera-.../...`，优先读取同级 `<sessionDir>/metadata/analysis.json`
    ///    （兼容 `RecordView -> LocalMediaRepository -> MediaStore.bridgeRecordings` 桥接后 `asset.sessionID == nil` 的真实落盘结构）；
    /// 2. 若本地视频直接位于 `<sessionDir>/<file>`，检查 `<sessionDir>/metadata/analysis.json`；
    /// 3. 若显式带有 `sessionID`，检查 `<sessionsRootURL>/<sessionID>/metadata/analysis.json`；
    /// 4. 最后回退检查 `<sessionsRootURL>/<assetID>/metadata/analysis.json`。
    static func candidateURLs(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?,
        sessionsRootURL: URL
    ) -> [URL] {
        var candidates: [URL] = []

        if let localVideoURL, localVideoURL.isFileURL {
            let parentDirectory = localVideoURL.deletingLastPathComponent()
            let parentName = parentDirectory.lastPathComponent
            if parentName == "exports" || parentName.hasPrefix("camera-") {
                let sessionDirectory = parentDirectory.deletingLastPathComponent()
                candidates.append(analysisURL(inSessionDirectory: sessionDirectory))
            }
            candidates.append(analysisURL(inSessionDirectory: parentDirectory))
        }

        if let sessionID {
            candidates.append(
                analysisURL(
                    inSessionDirectory: sessionsRootURL.appendingPathComponent(sessionID.uuidString, isDirectory: true)
                )
            )
        }

        if let assetID, assetID != sessionID {
            candidates.append(
                analysisURL(
                    inSessionDirectory: sessionsRootURL.appendingPathComponent(assetID.uuidString, isDirectory: true)
                )
            )
        }

        var seenPaths = Set<String>()
        return candidates.filter { url in
            let normalized = url.standardizedFileURL.path
            return seenPaths.insert(normalized).inserted
        }
    }

    private static func analysisURL(inSessionDirectory sessionDirectory: URL) -> URL {
        sessionDirectory
            .appendingPathComponent("metadata", isDirectory: true)
            .appendingPathComponent("analysis.json")
    }
}

struct LocalSessionAnalysisReader: SessionAnalysisReading {
    let sessionsRootURL: URL

    init(sessionsRootURL: URL? = nil) {
        self.sessionsRootURL = sessionsRootURL ?? SessionAnalysisLocator.defaultSessionsRootURL()
    }

    func loadAnalysis(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?
    ) async -> SessionAnalysisLookupResult {
        let rootURL = sessionsRootURL
        return await Task.detached(priority: .userInitiated) {
            Self.loadSynchronously(
                sessionID: sessionID,
                assetID: assetID,
                localVideoURL: localVideoURL,
                sessionsRootURL: rootURL
            )
        }.value
    }

    static func loadSynchronously(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?,
        sessionsRootURL: URL
    ) -> SessionAnalysisLookupResult {
        let candidates = SessionAnalysisLocator.candidateURLs(
            sessionID: sessionID,
            assetID: assetID,
            localVideoURL: localVideoURL,
            sessionsRootURL: sessionsRootURL
        )

        let fileManager = FileManager.default
        for candidate in candidates {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                continue
            }
            let data: Data
            do {
                data = try Data(contentsOf: candidate)
            } catch {
                return .failed(.unreadableFile(error.localizedDescription))
            }

            do {
                let analysis = try decodeAnalysis(from: data)
                return .loaded(analysis, sourceURL: candidate)
            } catch {
                return .failed(.corruptedPayload(error.localizedDescription))
            }
        }

        return .missing
    }

    private static func decodeAnalysis(from data: Data) throws -> SessionAnalysis {
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        do {
            return try isoDecoder.decode(SessionAnalysis.self, from: data)
        } catch {
            let fallbackDecoder = JSONDecoder()
            if let decoded = try? fallbackDecoder.decode(SessionAnalysis.self, from: data) {
                return decoded
            }
            throw error
        }
    }
}
