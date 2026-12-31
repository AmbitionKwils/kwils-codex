import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ProfileLocalCacheSummary: Equatable, Sendable {
    let communityImageBytes: Int64
    let communityImageCount: Int
    let networkResponseBytes: Int64

    var totalPurgeableBytes: Int64 { communityImageBytes + networkResponseBytes }
    var canClear: Bool { communityImageCount > 0 || networkResponseBytes > 0 }
}

struct ProfileLocalCacheClearResult: Equatable, Sendable {
    let beforeBytes: Int64
    let updatedSummary: ProfileLocalCacheSummary
    let removedFileCount: Int
    let failedItemCount: Int

    var freedBytes: Int64 { max(0, beforeBytes - updatedSummary.totalPurgeableBytes) }

    var statusMessage: String {
        let bytes = ProfileLocalCacheService.formatBytes(freedBytes)
        if failedItemCount > 0 {
            return "缓存占用减少 \(bytes)，另有 \(failedItemCount) 项无法清理。"
        }
        if freedBytes == 0 && removedFileCount == 0 {
            return updatedSummary.canClear ? "仍有可清理缓存，可以重试。" : "当前没有可清理的磁盘缓存。"
        }
        return "缓存占用减少 \(bytes)。"
    }
}

struct ProfileLocalCacheService: Sendable {
    private let cacheParent: URL
    private let urlCacheDiskBytes: @Sendable () -> Int64
    private let clearURLCache: @Sendable () -> Void

    init(
        cacheParent: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory,
        urlCacheDiskBytes: @escaping @Sendable () -> Int64 = { Int64(URLCache.shared.currentDiskUsage) },
        clearURLCache: @escaping @Sendable () -> Void = { URLCache.shared.removeAllCachedResponses() }
    ) {
        self.cacheParent = cacheParent
        self.urlCacheDiskBytes = urlCacheDiskBytes
        self.clearURLCache = clearURLCache
    }

    func scan() -> ProfileLocalCacheSummary {
        let files = communityImageFiles()?.files ?? []
        return ProfileLocalCacheSummary(
            communityImageBytes: files.reduce(0) { $0 + $1.bytes },
            communityImageCount: files.count,
            networkResponseBytes: max(0, urlCacheDiskBytes())
        )
    }

    func clearPurgeable() -> ProfileLocalCacheClearResult {
        let before = scan()
        let imageFiles = communityImageFiles()
        var failures = imageFiles?.failedCount ?? 0
        var removed = 0
        for file in imageFiles?.files ?? [] {
            do {
                try FileManager.default.removeItem(at: file.url)
                removed += 1
            } catch {
                if (error as? CocoaError)?.code != .fileNoSuchFile {
                    failures += 1
                }
            }
        }
        clearURLCache()
        return ProfileLocalCacheClearResult(
            beforeBytes: before.totalPurgeableBytes,
            updatedSummary: scan(),
            removedFileCount: removed,
            failedItemCount: failures
        )
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(bytes, 0)
        if clamped >= 1_073_741_824 {
            return String(format: "%.2f GB", Double(clamped) / 1_073_741_824)
        }
        if clamped >= 1_048_576 {
            return String(format: "%.1f MB", Double(clamped) / 1_048_576)
        }
        if clamped >= 1024 {
            return String(format: "%.0f KB", Double(clamped) / 1024)
        }
        return "\(clamped) B"
    }

    private struct ImageFile {
        let url: URL
        let bytes: Int64
    }

    private func communityImageFiles() -> (files: [ImageFile], failedCount: Int)? {
        let fileManager = FileManager.default
        let parent = cacheParent.resolvingSymlinksInPath().standardizedFileURL
        let directory = parent.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        guard let directoryValues = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              directoryValues.isDirectory == true, directoryValues.isSymbolicLink == false else {
            return nil
        }

        // ImagePipeline writes immediate thumbnail/detail JPEGs to this directory.
        // The temporary-directory fallback uses the same dedicated folder.
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else {
            return ([], 1)
        }

        var files: [ImageFile] = []
        var failures = 0
        for entry in entries {
            let name = entry.lastPathComponent
            guard name.range(of: #"\A(?:thumbnail|detail)-[0-9a-f]{64}\.jpg\z"#, options: .regularExpression) != nil else {
                continue
            }
            guard let values = try? entry.resourceValues(forKeys: keys) else {
                failures += 1
                continue
            }
            guard values.isRegularFile == true, values.isSymbolicLink == false else { continue }
            let bytes = values.fileAllocatedSize ?? values.fileSize ?? 0
            files.append(ImageFile(url: entry, bytes: Int64(max(0, bytes))))
        }
        return (files, failures)
    }
}
