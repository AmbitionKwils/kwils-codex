import Foundation
import XCTest
@testable import Kwils

final class GearInventoryStoreTests: XCTestCase {
    private let key = "kwils.gear.inventory.test"

    func testAddUpdateAndDeletePreserveEntryIdentity() throws {
        try withDefaults { defaults, _ in
            let store = GearInventoryStore(defaults: defaults, key: key)
            var racket = GearInventoryEntry(name: " 校队备用拍 ", notes: " 24 磅 ")
            let shoes = GearInventoryEntry(category: .shoes, name: "室内球鞋", isInUse: false)

            XCTAssertTrue(store.load().isEmpty)
            let added = try store.add(racket)
            XCTAssertEqual(added.map(\.id), [racket.id])
            XCTAssertEqual(added.first?.name, "校队备用拍")
            XCTAssertEqual(added.first?.notes, "24 磅")
            XCTAssertEqual(try store.add(shoes).map(\.id), [shoes.id, racket.id])

            racket.category = .other
            racket.name = "球线"
            racket.notes = "训练用"
            racket.isInUse = false
            XCTAssertEqual(try store.update(racket), [shoes, racket])
            XCTAssertEqual(try store.delete(id: shoes.id), [racket])
            XCTAssertEqual(try store.delete(id: shoes.id), [racket])
            XCTAssertTrue(try store.delete(id: racket.id).isEmpty)
            XCTAssertTrue(store.load().isEmpty)
        }
    }

    func testPersistenceRoundTripAcrossStoreInstances() throws {
        try withDefaults { defaults, suite in
            let writer = GearInventoryStore(defaults: defaults, key: key)
            let entry = GearInventoryEntry(category: .other, name: "训练球线", notes: "24 磅\n已穿线")
            _ = try writer.add(entry)

            let readerDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            let reader = GearInventoryStore(defaults: readerDefaults, key: key)
            XCTAssertEqual(reader.load(), [entry])
            XCTAssertTrue(try reader.delete(id: entry.id).isEmpty)
            XCTAssertTrue(writer.load().isEmpty)
        }
    }

    func testCorruptDataFallsBackToEmptyAndNewEntryCanBeSaved() throws {
        try withDefaults { defaults, _ in
            let store = GearInventoryStore(defaults: defaults, key: key)
            defaults.set(Data("invalid JSON".utf8), forKey: key)
            XCTAssertTrue(store.load().isEmpty)

            let entry = GearInventoryEntry(name: "训练球拍")
            let duplicates = try JSONEncoder().encode([entry, entry])
            defaults.set(duplicates, forKey: key)
            XCTAssertTrue(store.load().isEmpty)

            XCTAssertEqual(try store.add(entry), [entry])
            XCTAssertEqual(store.load(), [entry])
        }
    }

    func testInvalidChangesLeaveSavedEntriesIntact() throws {
        try withDefaults { defaults, _ in
            let store = GearInventoryStore(defaults: defaults, key: key)
            let entry = GearInventoryEntry(name: "训练球拍")
            _ = try store.add(entry)

            XCTAssertThrowsError(try store.add(GearInventoryEntry(name: " \n ")))
            XCTAssertThrowsError(try store.add(entry))
            XCTAssertThrowsError(try store.update(GearInventoryEntry(name: "比赛球拍")))
            XCTAssertEqual(store.load(), [entry])
        }
    }

    private func withDefaults(_ run: (UserDefaults, String) throws -> Void) throws {
        let suite = "GearInventoryStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try run(defaults, suite)
    }
}
