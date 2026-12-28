import AVFoundation
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct LocalHighlightExporter {
    static let maximumClipDuration: TimeInterval = 60

    func export(recording: Recording, moment: HighlightMoment) async throws -> URL {
        guard recording.source != .demo, let sourceURL = recording.localURL else {
            throw ExportError.localSourceRequired
        }
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw ExportError.sourceFileMissing
        }

        let asset = AVURLAsset(url: sourceURL)
        async let duration = asset.load(.duration)
        async let videoTracks = asset.loadTracks(withMediaType: .video)
        let (loadedDuration, loadedVideoTracks) = try await (duration, videoTracks)
        guard !loadedVideoTracks.isEmpty else {
            throw ExportError.videoTrackMissing
        }

        try Self.validate(
            sourceDuration: loadedDuration.seconds,
            start: moment.timestamp,
            duration: moment.duration
        )
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.exportSessionUnavailable
        }

        session.timeRange = CMTimeRange(
            start: CMTime(seconds: moment.timestamp, preferredTimescale: 600),
            duration: CMTime(seconds: moment.duration, preferredTimescale: 600)
        )
        session.shouldOptimizeForNetworkUse = true

        let fileType: AVFileType
        let fileExtension: String
        if session.supportedFileTypes.contains(.mp4) {
            fileType = .mp4
            fileExtension = "mp4"
        } else if session.supportedFileTypes.contains(.mov) {
            fileType = .mov
            fileExtension = "mov"
        } else {
            throw ExportError.supportedFileTypeUnavailable
        }

        let destination = try LocalHighlightFiles.makeURL(fileExtension: fileExtension)
        do {
            try await session.export(to: destination, as: fileType)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static func validate(sourceDuration: TimeInterval, start: TimeInterval, duration: TimeInterval) throws {
        guard sourceDuration.isFinite, sourceDuration > 0 else {
            throw ExportError.invalidSourceDuration
        }
        guard start.isFinite, start >= 0, duration.isFinite, duration > 0 else {
            throw ExportError.invalidClipRange
        }
        guard duration <= maximumClipDuration else {
            throw ExportError.clipTooLong
        }
        guard start + duration <= sourceDuration + 0.001 else {
            throw ExportError.clipRangeOutsideSource
        }
    }

    enum ExportError: LocalizedError, Equatable {
        case localSourceRequired
        case sourceFileMissing
        case videoTrackMissing
        case invalidSourceDuration
        case invalidClipRange
        case clipTooLong
        case clipRangeOutsideSource
        case exportSessionUnavailable
        case supportedFileTypeUnavailable

        var errorDescription: String? {
            switch self {
            case .localSourceRequired: "只有本机录像或导入视频可以导出片段。"
            case .sourceFileMissing: "来源视频文件已经不在本机。"
            case .videoTrackMissing: "来源文件没有可裁剪的视频轨道。"
            case .invalidSourceDuration: "无法读取来源视频时长。"
            case .invalidClipRange: "高光片段时间范围无效。"
            case .clipTooLong: "单个高光片段最长支持 60 秒。"
            case .clipRangeOutsideSource: "高光片段超出了来源视频范围。"
            case .exportSessionUnavailable: "当前视频格式暂时无法创建导出任务。"
            case .supportedFileTypeUnavailable: "当前视频格式暂时无法导出为可分享文件。"
            }
        }
    }
}

enum LocalHighlightFiles {
    static func makeURL(fileExtension: String) throws -> URL {
        let manager = FileManager.default
        let base = try manager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent("KwilsHighlightExports", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
            .appendingPathComponent("highlight-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
    }
}

struct ShareableHighlightClip: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .movie) { clip in
            SentTransferredFile(clip.url)
        }
    }
}
