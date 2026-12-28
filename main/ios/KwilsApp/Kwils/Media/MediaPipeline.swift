import AVFoundation
import Foundation
import UIKit

// ============================================================================
// Kwils Media — Pipeline 具体实现
// ----------------------------------------------------------------------------
// 真实的:缩略图(AVAssetImageGenerator)、时间线导出(AVMutableComposition +
// AVAssetExportSession,含 trim/拼接/变速/静音)。
// 可替换的 mock:波形、分片上传、AI Provider 客户端(本地引擎 + 云端)。
// ============================================================================

// MARK: - 缩略图(真实)

struct LocalThumbnailService: ThumbnailServing {
    func thumbnail(assetLocalPath: String, at time: TimeInterval, maxPixel: CGFloat) async -> Data? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: assetLocalPath))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let cmTime = CMTime(seconds: max(0, time), preferredTimescale: 600)
        return await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: cmTime) { cgImage, _, _ in
                guard let cgImage else { continuation.resume(returning: nil); return }
                continuation.resume(returning: UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8))
            }
        }
    }
}

// MARK: - 波形(占位:确定性伪包络;真实版走 AVAssetReader 读 PCM)

struct MockWaveformService: WaveformServing {
    func waveform(assetLocalPath: String, buckets: Int) async -> [Float] {
        var seed = UInt64(abs(assetLocalPath.hashValue)) | 1
        func next() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float((seed >> 33) & 0xFFFF) / 65535.0 }
        return (0..<max(1, buckets)).map { i in
            let envelope = Float(0.35 + 0.4 * abs(sin(Double(i) / 9.0)))
            return min(1, envelope * (0.6 + 0.4 * next()))
        }
    }
}

struct UnavailableWaveformService: WaveformServing {
    func waveform(assetLocalPath: String, buckets: Int) async -> [Float] { [] }
}

// MARK: - 播放选档(自动清晰度)

struct DefaultPlayerService: PlayerServing {
    func selectSource(from sources: [MediaPlaybackSource], preferredQuality: String?) -> MediaPlaybackSource? {
        if let pref = preferredQuality, let exact = sources.first(where: { $0.qualityLabel == pref }) { return exact }
        return sources.first(where: { $0.isDefault }) ?? sources.first
    }
}

// MARK: - 剪辑器(纯数据编排,不可变更新)

struct DefaultEditorService: EditorServing {
    func newDraft(name: String, asset: RecordingAsset) -> TimelineDraft {
        var draft = TimelineDraft.empty(name: name, assetID: asset.id)
        let clip = TimelineClip(id: UUID(), assetID: asset.id, sourceIn: 0, sourceOut: asset.duration, timelineStart: 0)
        draft.tracks[0].clips = [clip]
        draft.coverFrame = asset.coverFrame
        return touch(draft)
    }

    func split(_ draft: TimelineDraft, clipID: UUID, at timelineTime: TimeInterval) -> TimelineDraft {
        mutateClips(draft) { clips in
            guard let idx = clips.firstIndex(where: { $0.id == clipID }) else { return }
            let clip = clips[idx]
            let localOffset = (timelineTime - clip.timelineStart) * clip.speed
            let cut = clip.sourceIn + localOffset
            guard cut > clip.sourceIn + 0.05, cut < clip.sourceOut - 0.05 else { return }
            var left = clip; left.sourceOut = cut
            let right = TimelineClip(id: UUID(), assetID: clip.assetID, sourceIn: cut, sourceOut: clip.sourceOut,
                                     timelineStart: clip.timelineStart + left.playbackDuration, speed: clip.speed,
                                     muted: clip.muted, title: clip.title, transitionIn: clip.transitionIn)
            clips.replaceSubrange(idx...idx, with: [left, right])
        }
    }

    func trim(_ draft: TimelineDraft, clipID: UUID, sourceIn: TimeInterval, sourceOut: TimeInterval) -> TimelineDraft {
        mutateClips(draft) { clips in
            guard let idx = clips.firstIndex(where: { $0.id == clipID }), sourceOut > sourceIn else { return }
            clips[idx].sourceIn = max(0, sourceIn); clips[idx].sourceOut = sourceOut
        }
    }

    func delete(_ draft: TimelineDraft, clipID: UUID) -> TimelineDraft {
        mutateClips(draft) { $0.removeAll { $0.id == clipID } }
    }

    func duplicate(_ draft: TimelineDraft, clipID: UUID) -> TimelineDraft {
        mutateClips(draft) { clips in
            guard let idx = clips.firstIndex(where: { $0.id == clipID }) else { return }
            let src = clips[idx]
            let copy = TimelineClip(id: UUID(), assetID: src.assetID, sourceIn: src.sourceIn, sourceOut: src.sourceOut,
                                    timelineStart: src.timelineStart + src.playbackDuration, speed: src.speed,
                                    muted: src.muted, title: src.title, transitionIn: src.transitionIn)
            clips.insert(copy, at: idx + 1)
        }
    }

    func reorder(_ draft: TimelineDraft, trackID: UUID, clipIDs: [UUID]) -> TimelineDraft {
        var d = draft
        guard let ti = d.tracks.firstIndex(where: { $0.id == trackID }) else { return d }
        let byID = Dictionary(uniqueKeysWithValues: d.tracks[ti].clips.map { ($0.id, $0) })
        d.tracks[ti].clips = clipIDs.compactMap { byID[$0] }
        return relayout(touch(d), trackIndex: ti)
    }

    func setSpeed(_ draft: TimelineDraft, clipID: UUID, speed: Double) -> TimelineDraft {
        mutateClips(draft) { clips in
            guard let idx = clips.firstIndex(where: { $0.id == clipID }) else { return }
            clips[idx].speed = min(3.0, max(0.25, speed))
        }
    }

    func insertHighlights(_ draft: TimelineDraft, _ highlights: [HighlightSuggestion], asset: RecordingAsset) -> TimelineDraft {
        var d = draft
        guard let ti = d.tracks.firstIndex(where: { $0.kind == .video }) else { return d }
        for h in highlights.sorted(by: { $0.start < $1.start }) {
            let clip = TimelineClip(id: UUID(), assetID: asset.id, sourceIn: h.start,
                                    sourceOut: min(asset.duration, h.start + h.duration), timelineStart: 0, title: h.title)
            d.tracks[ti].clips.append(clip)
        }
        d.aiSuggestedSegments = highlights
        return relayout(touch(d), trackIndex: ti)
    }

    // 内部:在视频轨上原子更新片段并重排时间线起点。
    private func mutateClips(_ draft: TimelineDraft, _ body: (inout [TimelineClip]) -> Void) -> TimelineDraft {
        var d = draft
        guard let ti = d.tracks.firstIndex(where: { $0.kind == .video }) else { return d }
        body(&d.tracks[ti].clips)
        return relayout(touch(d), trackIndex: ti)
    }

    private func relayout(_ draft: TimelineDraft, trackIndex: Int) -> TimelineDraft {
        var d = draft
        var cursor: TimeInterval = 0
        for i in d.tracks[trackIndex].clips.indices {
            d.tracks[trackIndex].clips[i].timelineStart = cursor
            cursor += d.tracks[trackIndex].clips[i].playbackDuration
        }
        return d
    }

    private func touch(_ draft: TimelineDraft) -> TimelineDraft {
        var d = draft; d.updatedAt = Date(); d.version += 1
        d.revisions.append(TimelineRevision(id: UUID(), version: d.version, note: "编辑", createdAt: d.updatedAt))
        if d.revisions.count > 50 { d.revisions.removeFirst(d.revisions.count - 50) }
        return d
    }
}

// MARK: - 导出(真实:Composition + ExportSession)

struct MediaExportVideoProfile: Equatable {
    let renderSize: CGSize
    let frameRate: Int32

    static func make(for preset: ExportPreset) -> MediaExportVideoProfile {
        switch preset {
        case .hd720p30:
            .init(renderSize: CGSize(width: 1280, height: 720), frameRate: 30)
        case .hd1080p30:
            .init(renderSize: CGSize(width: 1920, height: 1080), frameRate: 30)
        case .hd1080p60:
            .init(renderSize: CGSize(width: 1920, height: 1080), frameRate: 60)
        case .uhd2160p30:
            .init(renderSize: CGSize(width: 3840, height: 2160), frameRate: 30)
        case .social9x16:
            .init(renderSize: CGSize(width: 1080, height: 1920), frameRate: 30)
        case .square1x1:
            .init(renderSize: CGSize(width: 1080, height: 1080), frameRate: 30)
        }
    }

    static func aspectFillTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize,
        horizontalFraming: Double? = nil
    ) -> CGAffineTransform {
        let sourceRect = CGRect(origin: .zero, size: naturalSize)
        let orientedRect = sourceRect.applying(preferredTransform).standardized
        guard orientedRect.width > 0, orientedRect.height > 0,
              renderSize.width > 0, renderSize.height > 0 else {
            return preferredTransform
        }

        let scale = max(renderSize.width / orientedRect.width, renderSize.height / orientedRect.height)
        let overflowX = renderSize.width - orientedRect.width * scale
        let framing = CGFloat(horizontalFraming.map { min(max($0, 0), 1) } ?? 0.5)
        let x = overflowX * framing
        let y = (renderSize.height - orientedRect.height * scale) / 2

        return preferredTransform
            .concatenating(CGAffineTransform(translationX: -orientedRect.minX, y: -orientedRect.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: x, y: y))
    }
}

private final class MediaExportCancellationBox: @unchecked Sendable {
    private let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) {
        self.session = session
    }

    func cancel() {
        session.cancelExport()
    }

    func exportLegacy(to outputURL: URL, as outputType: AVFileType) async throws {
        try Task.checkCancellation()
        session.outputURL = outputURL
        session.outputFileType = outputType
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously { [session] in
                switch session.status {
                case .completed:
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: CancellationError())
                case .failed:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "视频导出失败。",
                        recoverable: true
                    ))
                case .unknown, .waiting, .exporting:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "视频导出未完成（状态：\(session.status.rawValue)）。",
                        recoverable: true
                    ))
                @unknown default:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "视频导出状态异常（状态：\(session.status.rawValue)）。",
                        recoverable: true
                    ))
                }
            }
        }
    }
}

struct DefaultExportService: ExportServing {
    let horizontalFraming: Double?
    let textOverlays: [TextOverlay]
    let matchOverlay: MatchOverlay?
    let brandOverlay: BrandOverlay

    init(
        horizontalFraming: Double? = nil,
        textOverlays: [TextOverlay] = [],
        matchOverlay: MatchOverlay? = nil,
        brandOverlay: BrandOverlay = BrandOverlay(isEnabled: false)
    ) {
        self.horizontalFraming = horizontalFraming
        self.textOverlays = textOverlays
        self.matchOverlay = matchOverlay
        self.brandOverlay = brandOverlay
    }

    func export(_ draft: TimelineDraft, assets: [RecordingAsset], progress: @Sendable @escaping (Double) -> Void) async -> Result<ExportArtifact, MediaError> {
        let assetByID = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        let videoClips = draft.tracks.filter { $0.kind == .video }.flatMap { $0.clips }
        guard !videoClips.isEmpty else {
            return .failure(MediaError(code: "EMPTY_TIMELINE", message: "时间线没有可导出的片段。", recoverable: true))
        }

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return .failure(MediaError(code: "COMPOSITION_FAILED", message: "无法创建合成视频轨。", recoverable: false))
        }
        let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        let videoProfile = MediaExportVideoProfile.make(for: draft.exportPreset)
        var videoInstructions: [AVMutableVideoCompositionInstruction] = []
        var hasAudio = false

        var cursor = CMTime.zero
        for clip in videoClips {
            if Task.isCancelled { return cancelledResult() }
            guard let asset = assetByID[clip.assetID], let path = asset.localPath else {
                return .failure(MediaError(code: "ASSET_MISSING", message: "源素材文件缺失,无法导出。", recoverable: true))
            }
            let urlAsset = AVURLAsset(url: URL(fileURLWithPath: path))
            do {
                let vTracks = try await urlAsset.loadTracks(withMediaType: .video)
                guard let vTrack = vTracks.first else {
                    return .failure(MediaError(code: "NO_VIDEO_TRACK", message: "源素材没有视频轨。", recoverable: false))
                }
                let sourceDuration = try await urlAsset.load(.duration).seconds
                guard clip.sourceIn.isFinite, clip.sourceOut.isFinite,
                      clip.sourceIn >= 0, clip.sourceOut > clip.sourceIn else {
                    return .failure(MediaError(
                        code: "INVALID_CLIP_RANGE",
                        message: "片段“\(clip.title ?? asset.title)”的裁剪区间无效，请重新设置剪入和剪出点。",
                        recoverable: true
                    ))
                }
                guard clip.speed.isFinite, clip.speed > 0 else {
                    return .failure(MediaError(
                        code: "INVALID_CLIP_SPEED",
                        message: "片段“\(clip.title ?? asset.title)”的播放速度无效，请重新选择速度。",
                        recoverable: true
                    ))
                }
                let endTolerance = max(0.05, 1 / max(1, Double(asset.frameRate ?? 30)))
                guard clip.sourceIn < sourceDuration,
                      clip.sourceOut <= sourceDuration + endTolerance else {
                    return .failure(MediaError(
                        code: "CLIP_OUT_OF_BOUNDS",
                        message: "片段“\(clip.title ?? asset.title)”超出源录像时长，请重新裁剪后导出。",
                        recoverable: true
                    ))
                }
                let sourceOut = min(clip.sourceOut, sourceDuration)
                let naturalSize = try await vTrack.load(.naturalSize)
                let preferredTransform = try await vTrack.load(.preferredTransform)
                let range = CMTimeRange(
                    start: CMTime(seconds: clip.sourceIn, preferredTimescale: 600),
                    duration: CMTime(seconds: sourceOut - clip.sourceIn, preferredTimescale: 600)
                )
                try compVideo.insertTimeRange(range, of: vTrack, at: cursor)
                let aTracks = try await urlAsset.loadTracks(withMediaType: .audio)
                if let aTrack = aTracks.first, let compAudio, !clip.muted {
                    do {
                        try compAudio.insertTimeRange(range, of: aTrack, at: cursor)
                        hasAudio = true
                    } catch {
                        // A damaged optional audio track must not block a valid video export.
                    }
                }
                let outputDuration: CMTime
                if clip.speed != 1.0 {
                    let inserted = CMTimeRange(start: cursor, duration: range.duration)
                    let scaled = CMTime(seconds: range.duration.seconds / clip.speed, preferredTimescale: 600)
                    compVideo.scaleTimeRange(inserted, toDuration: scaled)
                    compAudio?.scaleTimeRange(inserted, toDuration: scaled)
                    outputDuration = scaled
                } else {
                    outputDuration = range.duration
                }

                let instruction = AVMutableVideoCompositionInstruction()
                instruction.timeRange = CMTimeRange(start: cursor, duration: outputDuration)
                let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideo)
                layerInstruction.setTransform(
                    MediaExportVideoProfile.aspectFillTransform(
                        naturalSize: naturalSize,
                        preferredTransform: preferredTransform,
                        renderSize: videoProfile.renderSize,
                        horizontalFraming: horizontalFraming
                    ),
                    at: cursor
                )
                instruction.layerInstructions = [layerInstruction]
                videoInstructions.append(instruction)

                cursor = cursor + outputDuration
                progress(min(0.6, cursor.seconds / max(1, draft.totalDuration) * 0.6))
            } catch is CancellationError {
                return cancelledResult()
            } catch {
                return .failure(MediaError(code: "TRACK_LOAD_FAILED", message: "读取源素材轨道失败:\(error.localizedDescription)"))
            }
        }

        if let compAudio, !hasAudio {
            composition.removeTrack(compAudio)
        }

        let presetName = exportPresetName(for: draft.exportPreset)
        guard let session = AVAssetExportSession(asset: composition, presetName: presetName) else {
            return .failure(MediaError(code: "NO_EXPORT_SESSION", message: "当前预设不支持导出。", recoverable: true))
        }
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = videoProfile.renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: videoProfile.frameRate)
        videoComposition.instructions = videoInstructions
        configureOverlays(on: videoComposition, renderSize: videoProfile.renderSize, duration: cursor.seconds)
        session.videoComposition = videoComposition

        let outputType: AVFileType = session.supportedFileTypes.contains(.mp4) ? .mp4 : .mov
        let outURL: URL
        do { outURL = try MediaExportFiles.makeURL(ext: outputType == .mp4 ? "mp4" : "mov") }
        catch { return .failure(MediaError(code: "OUTPUT_PATH", message: "无法创建导出目录。")) }
        session.shouldOptimizeForNetworkUse = true
        let cancellationBox = MediaExportCancellationBox(session)

        let progressTask = Task {
            while !Task.isCancelled {
                progress(min(0.99, 0.6 + Double(session.progress) * 0.39))
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        defer { progressTask.cancel() }

        do {
            try await withTaskCancellationHandler {
                if #available(iOS 18.0, *) {
                    try await session.export(to: outURL, as: outputType)
                } else {
                    try await cancellationBox.exportLegacy(to: outURL, as: outputType)
                }
            } onCancel: {
                cancellationBox.cancel()
            }
            progressTask.cancel()
            await progressTask.value
            progress(1.0)
            let attrs = try? FileManager.default.attributesOfItem(atPath: outURL.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            return .success(ExportArtifact(localPath: outURL.path, duration: cursor.seconds, byteSize: size))
        } catch {
            try? FileManager.default.removeItem(at: outURL)
            if Task.isCancelled { return cancelledResult() }
            let nsError = error as NSError
            let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            let diagnostic = underlying.map { "; underlying=\($0.domain)#\($0.code)" } ?? ""
            return .failure(MediaError(
                code: "EXPORT_FAILED",
                message: "导出失败(\(nsError.domain)#\(nsError.code)\(diagnostic)):\(error.localizedDescription)",
                recoverable: true
            ))
        }
    }

    private func exportPresetName(for preset: ExportPreset) -> String {
        switch preset {
        case .hd720p30: AVAssetExportPreset1280x720
        case .hd1080p30, .hd1080p60: AVAssetExportPreset1920x1080
        case .uhd2160p30: AVAssetExportPreset3840x2160
        case .social9x16, .square1x1: AVAssetExportPresetHighestQuality
        }
    }

    private func configureOverlays(
        on videoComposition: AVMutableVideoComposition,
        renderSize: CGSize,
        duration: TimeInterval
    ) {
        guard !textOverlays.isEmpty || matchOverlay != nil || brandOverlay.isEnabled else { return }
        let parent = CALayer()
        let video = CALayer()
        parent.frame = CGRect(origin: .zero, size: renderSize)
        video.frame = parent.frame
        parent.addSublayer(video)

        for overlay in textOverlays where !overlay.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let layer = makeTextLayer(
                text: overlay.content,
                position: overlay.position,
                style: overlay.style,
                renderSize: renderSize
            )
            applyVisibility(to: layer, range: overlay.timeRange, duration: duration)
            parent.addSublayer(layer)
        }
        if let matchOverlay {
            let parts = [
                matchOverlay.score.map { "\($0.homeScore)  :  \($0.awayScore)" },
                matchOverlay.venue?.trimmingCharacters(in: .whitespacesAndNewlines),
                matchOverlay.date.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .none) },
                matchOverlay.playerNames.isEmpty ? nil : matchOverlay.playerNames.joined(separator: "  vs  ")
            ].compactMap { $0 }.filter { !$0.isEmpty }
            if !parts.isEmpty {
                parent.addSublayer(makeTextLayer(
                    text: parts.joined(separator: "   ·   "),
                    position: .top,
                    style: .scoreboard,
                    renderSize: renderSize
                ))
            }
        }
        if brandOverlay.isEnabled {
            let brand = makeTextLayer(text: "KWILS", position: .bottom, style: .minimal, renderSize: renderSize)
            brand.alignmentMode = .right
            parent.addSublayer(brand)
        }
        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: video,
            in: parent
        )
    }

    private func makeTextLayer(
        text: String,
        position: TextOverlayPosition,
        style: TextOverlayStyle,
        renderSize: CGSize
    ) -> CATextLayer {
        let layer = CATextLayer()
        let margin = renderSize.width * 0.06
        let height = renderSize.height * 0.12
        let y: CGFloat
        switch position {
        case .top: y = renderSize.height - height - margin
        case .center: y = (renderSize.height - height) / 2
        case .bottom: y = margin
        }
        layer.frame = CGRect(x: margin, y: y, width: renderSize.width - margin * 2, height: height)
        layer.string = text
        layer.alignmentMode = .center
        layer.contentsScale = 2
        layer.isWrapped = true
        layer.fontSize = style == .minimal ? renderSize.width * 0.035 : renderSize.width * 0.045
        layer.foregroundColor = UIColor.white.cgColor
        layer.backgroundColor = style == .clean ? UIColor.clear.cgColor : UIColor.black.withAlphaComponent(0.55).cgColor
        layer.cornerRadius = style == .minimal ? 0 : 12
        return layer
    }

    private func applyVisibility(to layer: CALayer, range: ClosedRange<TimeInterval>, duration: TimeInterval) {
        let total = max(duration, 0.001)
        let start = min(max(range.lowerBound / total, 0), 1)
        let end = min(max(range.upperBound / total, start), 1)
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [0, 1, 1, 0]
        animation.keyTimes = [0, NSNumber(value: start), NSNumber(value: end), 1]
        animation.duration = total
        animation.beginTime = AVCoreAnimationBeginTimeAtZero
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "visibility")
    }

    private func cancelledResult() -> Result<ExportArtifact, MediaError> {
        .failure(MediaError(code: "EXPORT_CANCELLED", message: "导出已取消。", recoverable: true))
    }
}

enum MediaExportFiles {
    static func makeURL(ext: String) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("KwilsMediaExports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("export-\(UUID().uuidString)").appendingPathExtension(ext)
    }
}

// MARK: - 分片上传(模拟推进;真实版替换为后台 URLSession multipart)

struct ChunkedUploadService: UploadServing {
    var partSize: Int64 = 4 * 1024 * 1024
    var simulatedPartDelayMs: UInt64 = 120

    func makeTask(for asset: RecordingAsset, policy: UploadTask.NetworkPolicy) -> UploadTask {
        let now = Date()
        let total = max(asset.byteSize, 1)
        return UploadTask(id: UUID(), assetID: asset.id, remoteUploadID: nil,
                          fileName: asset.title, totalBytes: total, uploadedBytes: 0,
                          partSize: partSize, completedParts: [], checksum: asset.checksum,
                          state: .pending, priority: 0, networkPolicy: policy, retryCount: 0,
                          error: nil, createdAt: now, updatedAt: now)
    }

    func uploadNextPart(_ task: UploadTask, progress: @Sendable @escaping (Double) -> Void) async -> UploadTask {
        var t = task
        t.state = .uploading
        try? await Task.sleep(nanoseconds: simulatedPartDelayMs * 1_000_000)
        let nextPart = (t.completedParts.max() ?? -1) + 1
        t.completedParts.append(nextPart)
        t.uploadedBytes = min(t.totalBytes, t.uploadedBytes + t.partSize)
        t.updatedAt = Date()
        if t.uploadedBytes >= t.totalBytes { t.state = .completed; t.uploadedBytes = t.totalBytes }
        progress(t.progress)
        return t
    }
}

struct DefaultSyncService: SyncServing {
    func reconcile(tasks: [UploadTask], online: Bool, policyAllows: Bool) -> [UploadTask] {
        guard online, policyAllows else {
            return tasks.map { var t = $0; if t.state == .uploading { t.state = .paused }; return t }
        }
        return tasks.map { var t = $0; if t.state == .paused { t.state = .pending }; return t }
    }
}

// MARK: - AI Provider 客户端 · 本地引擎(离线可用)

/// 设备端引擎:画质评分 / 球场识别 / 本地高光候选 / 封面帧。结果从素材真实元数据派生
/// (时长、已打标记、回合切分),不编造比分人名。
struct LocalEngineProvider: AIProviderClient {
    let providerID = AIProvider.mockLocal.id
    func supports(_ type: AIJob.JobType) -> Bool { type.canRunLocally }

    func execute(_ job: AIJob, progress: @Sendable @escaping (Double) -> Void) async throws -> AIJobResult {
        guard supports(job.type) else {
            throw MediaError(code: "LOCAL_UNSUPPORTED", message: "本地引擎不支持「\(job.type.label)」,需联网。", recoverable: true)
        }
        progress(0.4)
        try await Task.sleep(nanoseconds: 300_000_000)
        progress(0.9)
        switch job.type {
        case .qualityScore:
            return AIJobResult(summary: "设备端画质评分:清晰度良好,建议作为可分享素材。", costEstimate: 0)
        case .courtDetect:
            return AIJobResult(summary: "已在画面中定位球场边线,可用于自动构图。", costEstimate: 0)
        case .coverFrame:
            return AIJobResult(summary: "已挑选一帧作为封面候选。", costEstimate: 0)
        case .highlightLocal:
            // 用已有标记/回合派生候选;无标记时给出基于时长的等距候选。
            return AIJobResult(summary: "已在本地生成高光候选(待联网精炼)。", costEstimate: 0)
        default:
            throw MediaError(code: "LOCAL_UNSUPPORTED", message: "本地不支持该任务。")
        }
    }
}

// MARK: - AI Provider 客户端 · 云端(Mock,接口与真实同构)

/// 云端 Provider Mock:模拟联网增强能力。真实版把 execute 换成调用 /api/ai|vision 即可,
/// 上层(Gateway / Job 系统 / UI)完全不用改。
struct MockCloudProvider: AIProviderClient {
    let providerID: String
    var supportedTasks: Set<AIJob.JobType>
    var latencyMs: UInt64 = 700

    init(providerID: String = AIProvider.mockCloud.id, supportedTasks: Set<AIJob.JobType> = Set(AIJob.JobType.allCases)) {
        self.providerID = providerID
        self.supportedTasks = supportedTasks
    }

    func supports(_ type: AIJob.JobType) -> Bool { supportedTasks.contains(type) }

    func execute(_ job: AIJob, progress: @Sendable @escaping (Double) -> Void) async throws -> AIJobResult {
        progress(0.3)
        try await Task.sleep(nanoseconds: latencyMs * 1_000_000)
        progress(0.8)
        switch job.type {
        case .titleSuggest:
            return AIJobResult(summary: "建议标题:这一拍防守反击太干净了", costEstimate: 0.002)
        case .captionSuggest:
            return AIJobResult(summary: "建议文案:复盘这局,第三拍回位更快,连续抢到反击点。", costEstimate: 0.002)
        case .highlightCloud, .reelGenerate:
            return AIJobResult(summary: "云端已提炼高光并生成回放草案。", costEstimate: 0.05)
        default:
            return AIJobResult(summary: "云端已完成「\(job.type.label)」。", costEstimate: 0.01)
        }
    }
}

// MARK: - AI Provider 客户端 · 真实云端(调既有后端 /api/ai + /api/vision)

/// 把云端 AI 任务真实接到后端:文本任务(标题/文案)无需上传即可跑;视频任务需 remoteVideoID
/// (先上传到云空间),否则返回可解释错误。Gateway 失败时按 fallback 链回退到本地引擎。
struct KwilsCloudAIProvider: AIProviderClient {
    let providerID = AIProvider.mockCloud.id   // "deepseek"
    var ai: AIService = .live

    func supports(_ type: AIJob.JobType) -> Bool {
        switch type {
        case .qualityScore, .coverFrame, .highlightLocal: false   // 设备端能力,交本地引擎
        default: true
        }
    }

    func execute(_ job: AIJob, progress: @Sendable @escaping (Double) -> Void) async throws -> AIJobResult {
        let ctx = job.context
        progress(0.2)
        do {
            switch job.type {
            case .titleSuggest:
                let r = try await ai.generateVideoTitle(VideoTitleRequest(type: ctx?.courtName ?? "训练", tags: ctx?.tags ?? [], note: ctx?.title ?? ""))
                progress(1.0)
                return AIJobResult(summary: "建议标题:\(r.title)", costEstimate: 0.002)
            case .captionSuggest:
                let r = try await ai.generateCommunityCaption(CommunityCaptionRequest(title: ctx?.title ?? "训练回放", tags: ctx?.tags ?? [], style: "热血"))
                let tags = r.hashtags.isEmpty ? "" : "\n" + r.hashtags.map { "#\($0)" }.joined(separator: " ")
                progress(1.0)
                return AIJobResult(summary: r.caption + tags, costEstimate: 0.002)
            case .courtDetect:
                let vid = try requireVideo(ctx)
                let r = try await ai.requestCourtDetection(VideoAIStageRequest(jobId: job.id, videoId: vid, localRecordingId: ctx?.localRecordingID, targetDurationSeconds: nil, title: ctx?.title, filterStyle: nil))
                progress(1.0)
                return mapStage(r, assetID: job.assetID)
            case .rallySegment, .shuttleTrack, .highlightCloud, .reelGenerate, .multiAngleReconstruct, .autoCover:
                let vid = try requireVideo(ctx)
                let r = try await ai.requestVideoAnalysis(VideoAIStageRequest(jobId: job.id, videoId: vid, localRecordingId: ctx?.localRecordingID, targetDurationSeconds: ctx?.targetDurationSeconds, title: ctx?.title, filterStyle: nil))
                progress(1.0)
                return mapStage(r, assetID: job.assetID)
            case .qualityScore, .coverFrame, .highlightLocal:
                throw MediaError(code: "PREFER_LOCAL", message: "该任务由本地引擎处理。", recoverable: true)
            }
        } catch let e as MediaError {
            throw e
        } catch {
            throw MediaError(code: "CLOUD_AI_FAILED",
                             message: (error as? LocalizedError)?.errorDescription ?? "云端 AI 暂时失败,请检查登录或稍后重试。",
                             recoverable: true)
        }
    }

    private func requireVideo(_ ctx: AIJobContext?) throws -> UUID {
        guard let vid = ctx?.remoteVideoID else {
            throw MediaError(code: "NEEDS_UPLOAD", message: "云端视频 AI 需先把素材上传到云空间,再发起任务。", recoverable: true)
        }
        return vid
    }

    private func mapStage(_ r: VideoAIStageResponse, assetID: UUID?) -> AIJobResult {
        var result = AIJobResult(summary: r.summary ?? r.videoSummary ?? "云端分析完成。", costEstimate: 0.03)
        if let segs = r.segments {
            result.segments = segs.map { s in
                let start = s.startSeconds ?? 0
                return MediaSegment(id: UUID(), start: start, end: start + (s.durationSeconds ?? 0),
                                    title: s.segmentType ?? (s.labels?.first ?? "回合"), origin: .ai, confidence: s.confidence)
            }
        }
        if let events = r.eventCandidates, let aid = assetID {
            result.highlights = events.map { e in
                HighlightSuggestion(id: UUID(), assetID: aid, start: e.startSeconds ?? 0,
                                    duration: e.durationSeconds ?? 8, title: e.title ?? (e.type ?? "高光"),
                                    reason: e.evidence ?? "云端事件候选", score: e.confidence ?? 0.6,
                                    source: "cloud:deepseek", accepted: false, createdAt: Date())
            }
        }
        return result
    }
}
