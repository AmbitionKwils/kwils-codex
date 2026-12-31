import Foundation
import XCTest
@testable import Kwils

final class ProfileLocalCacheTests: XCTestCase {
    func testScanAndClearRefreshImageAndNetworkSizes() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = root.appendingPathComponent("Caches", isDirectory: true)
        let thumbnail = cache.appendingPathComponent("KwilsCommunityImages/\(imageName)")
        try writeFile(at: thumbnail)

        let responses = NetworkCacheStub()
        let service = ProfileLocalCacheService(
            cacheParent: cache,
            urlCacheDiskBytes: { responses.bytes },
            clearURLCache: { responses.clear() }
        )

        let before = service.scan()
        XCTAssertEqual(before.communityImageCount, 1)
        XCTAssertGreaterThan(before.communityImageBytes, 0)
        XCTAssertEqual(before.networkResponseBytes, 512)
        XCTAssertEqual(before.totalPurgeableBytes, before.communityImageBytes + 512)
        XCTAssertTrue(before.canClear)

        let result = service.clearPurgeable()
        XCTAssertEqual(result.beforeBytes, before.totalPurgeableBytes)
        XCTAssertEqual(result.freedBytes, before.totalPurgeableBytes)
        XCTAssertEqual(result.removedFileCount, 1)
        XCTAssertEqual(result.failedItemCount, 0)
        XCTAssertEqual(result.updatedSummary, service.scan())
        XCTAssertFalse(result.updatedSummary.canClear)
        XCTAssertFalse(FileManager.default.fileExists(atPath: thumbnail.path))
    }

    func testTemporaryFallbackPreservesRecordingsDocumentsDatabaseAndUnknownFiles() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let temporary = root.appendingPathComponent("tmp", isDirectory: true)
        let cache = temporary.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        let thumbnail = cache.appendingPathComponent(imageName)
        let directoryWithImageName = cache.appendingPathComponent(
            "detail-\(String(repeating: "a", count: 64)).jpg", isDirectory: true
        )
        let protectedFiles = [
            root.appendingPathComponent("Documents/notes.txt"),
            root.appendingPathComponent("Application Support/Kwils/Sessions/record.mov"),
            temporary.appendingPathComponent("working-export.mp4"),
            temporary.appendingPathComponent(imageName),
            cache.appendingPathComponent("state.sqlite-wal"),
            cache.appendingPathComponent("document.jpg"),
            directoryWithImageName.appendingPathComponent("original.mp4"),
        ]
        for file in protectedFiles {
            try writeFile(at: file)
        }
        try writeFile(at: thumbnail)

        let service = makeService(cacheParent: temporary)
        XCTAssertEqual(service.scan().communityImageCount, 1)
        let result = service.clearPurgeable()
        XCTAssertEqual(result.removedFileCount, 1)
        XCTAssertEqual(result.updatedSummary.totalPurgeableBytes, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: thumbnail.path))
        for file in protectedFiles {
            XCTAssertEqual(try Data(contentsOf: file), fixtureData, file.path)
        }
    }

    func testSkipsBothSymlinkedCacheRootAndImageEntry() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = root.appendingPathComponent("Caches", isDirectory: true)
        let images = cache.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let original = documents.appendingPathComponent(imageName)
        try writeFile(at: original)
        let manager = FileManager.default
        try manager.createDirectory(at: cache, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: images, withDestinationURL: documents)

        let service = makeService(cacheParent: cache)
        XCTAssertFalse(service.scan().canClear)
        XCTAssertEqual(service.clearPurgeable().removedFileCount, 0)
        XCTAssertEqual(try Data(contentsOf: original), fixtureData)

        try manager.removeItem(at: images)
        try manager.createDirectory(at: images, withIntermediateDirectories: true)
        let linkedFile = images.appendingPathComponent(imageName)
        try manager.createSymbolicLink(at: linkedFile, withDestinationURL: original)

        XCTAssertFalse(service.scan().canClear)
        XCTAssertEqual(service.clearPurgeable().removedFileCount, 0)
        XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: linkedFile.path), original.path)
        XCTAssertEqual(try Data(contentsOf: original), fixtureData)
    }

    func testMissingCacheAndRepeatedClearReportEmpty() {
        let service = makeService(cacheParent: makeRoot())
        for _ in 0..<2 {
            let result = service.clearPurgeable()
            XCTAssertEqual(result.beforeBytes, 0)
            XCTAssertEqual(result.freedBytes, 0)
            XCTAssertEqual(result.failedItemCount, 0)
            XCTAssertFalse(result.updatedSummary.canClear)
            XCTAssertEqual(result.statusMessage, "当前没有可清理的磁盘缓存。")
        }
    }

    func testByteFormattingCoversUnits() {
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(0), "0 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(-10), "0 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(512), "512 B")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_024), "1 KB")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_572_864), "1.5 MB")
        XCTAssertEqual(ProfileLocalCacheService.formatBytes(1_610_612_736), "1.50 GB")
    }

    private let fixtureData = Data(repeating: 0xAB, count: 2_048)
    private let imageName = "thumbnail-\(String(repeating: "a", count: 64)).jpg"

    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func writeFile(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fixtureData.write(to: url)
    }

    private func makeService(cacheParent: URL) -> ProfileLocalCacheService {
        ProfileLocalCacheService(cacheParent: cacheParent, urlCacheDiskBytes: { 0 }, clearURLCache: {})
    }

    private final class NetworkCacheStub: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: Int64 = 512

        var bytes: Int64 { lock.withLock { storage } }

        func clear() {
            lock.withLock { storage = 0 }
        }
    }
}
