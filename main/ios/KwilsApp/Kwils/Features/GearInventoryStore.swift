import Foundation

enum GearCategory: String, CaseIterable, Codable, Identifiable {
    case racket, shoes, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .racket: "球拍"
        case .shoes: "球鞋"
        case .other: "其他"
        }
    }
}

struct GearInventoryEntry: Codable, Equatable, Identifiable {
    let id: UUID
    var category: GearCategory
    var name: String
    var notes: String
    var isInUse: Bool

    init(id: UUID = UUID(), category: GearCategory = .racket, name: String = "", notes: String = "", isInUse: Bool = true) {
        self.id = id
        self.category = category
        self.name = name
        self.notes = notes
        self.isInUse = isInUse
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct GearInventoryStore {
    enum SaveError: Error {
        case emptyName, duplicateEntry, missingEntry
    }

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "kwils.gear.inventory.v1") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> [GearInventoryEntry] {
        guard let data = defaults.data(forKey: key),
              let entries = try? JSONDecoder().decode([GearInventoryEntry].self, from: data),
              Set(entries.map(\.id)).count == entries.count,
              entries.allSatisfy({ !$0.trimmedName.isEmpty }) else { return [] }
        return entries
    }

    func add(_ entry: GearInventoryEntry) throws -> [GearInventoryEntry] {
        var entries = load()
        guard !entries.contains(where: { $0.id == entry.id }) else { throw SaveError.duplicateEntry }
        entries.insert(try validated(entry), at: 0)
        return try save(entries)
    }

    func update(_ entry: GearInventoryEntry) throws -> [GearInventoryEntry] {
        var entries = load()
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { throw SaveError.missingEntry }
        entries[index] = try validated(entry)
        return try save(entries)
    }

    func delete(id: UUID) throws -> [GearInventoryEntry] {
        let entries = load()
        let remaining = entries.filter { $0.id != id }
        guard remaining.count < entries.count else { return entries }
        return try save(remaining)
    }

    private func validated(_ entry: GearInventoryEntry) throws -> GearInventoryEntry {
        guard !entry.trimmedName.isEmpty else { throw SaveError.emptyName }
        var entry = entry
        entry.name = entry.trimmedName
        entry.notes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return entry
    }

    private func save(_ entries: [GearInventoryEntry]) throws -> [GearInventoryEntry] {
        defaults.set(try JSONEncoder().encode(entries), forKey: key)
        return entries
    }
}
