import Foundation

/// Vitamin D records kept on this iPhone, for people who don't connect Apple
/// Health.
///
/// Every saved session goes to exactly one place: Apple Health when the app may
/// write there, otherwise here. Today, History and the widget add the two
/// together, so a record is never lost and never counted twice, including
/// across the switch when someone connects Health later (Settings offers to
/// move these across).
///
/// A plain JSON file rather than SwiftData: the SwiftData container falls back
/// to memory-only if its store is ever unreadable, which would silently discard
/// the only copy of these sessions.
final class LocalVitaminDStore {
    static let shared = LocalVitaminDStore()

    struct Entry: Codable, Identifiable {
        let id: UUID
        let date: Date
        let iu: Double
    }

    private(set) var entries: [Entry] = []
    private let fileURL: URL

    private init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("vitamin-d-entries.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    func add(iu: Double, date: Date) {
        guard iu > 0 else { return }
        entries.append(Entry(id: UUID(), date: date, iu: iu))
        save()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    /// Total IU recorded in [start, end).
    func total(from start: Date, to end: Date) -> Double {
        entries.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.iu }
    }

    /// IU per day, keyed by the start of each day, for entries in [start, end).
    func dailyTotals(from start: Date, to end: Date) -> [Date: Double] {
        let calendar = Calendar.current
        var totals: [Date: Double] = [:]
        for entry in entries where entry.date >= start && entry.date < end {
            totals[calendar.startOfDay(for: entry.date), default: 0] += entry.iu
        }
        return totals
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}
