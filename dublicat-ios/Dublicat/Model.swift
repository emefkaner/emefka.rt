import Foundation
import SwiftUI

/// Ein Foto oder Video aus der Mediathek.
struct MediaItem: Identifiable, Hashable {
    let id: String
    let date: Date
    let isVideo: Bool
    let duration: TimeInterval
    let isScreenshot: Bool
    let isScreenRecording: Bool
    let isBurst: Bool
    let isFavorite: Bool
    let width: Int
    let height: Int
    let monthKey: String
    let dayKey: String

    var year: Int { Int(monthKey.prefix(4)) ?? 0 }
}

/// keep = behalten, archive = beiseitegelegt (wird beim Loeschen entfernt).
enum Verdict: String, Codable {
    case keep, archive
}

struct Decision: Codable, Equatable {
    var verdict: Verdict
    var favorite: Bool
    var time: Date
}

struct Stats: Codable {
    var days: [String: Int] = [:]
    var freed: Int64 = 0
    var deleted: Int = 0
    var goal: Int = 50
}

/// Titel und Titelbild eines Buches (Jahr oder eigenes Fotobuch).
struct BookMeta: Codable, Equatable {
    var title: String?
    var coverID: String?
}

/// Ein selbst zusammengestelltes Fotobuch.
struct Flipbook: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var ids: [String]
    var created: Date = .now
}

/// Ein aufgeraeumter Monat fuer den Verlauf und den Stempel.
struct CleanRecord: Codable, Equatable {
    var date: Date
    var bytes: Int64
    var count: Int
}

struct Reminder: Codable, Equatable {
    var enabled = true
    var hour = 21
    var minute = 0
}

/// Was auf dem Geraet gespeichert wird.
struct Persisted: Codable {
    var decisions: [String: Decision] = [:]
    var stats = Stats()
    var books: [String: BookMeta] = [:]
    var flipbooks: [Flipbook] = []
    var cleaned: [String: CleanRecord] = [:]
    var reminder = Reminder()

    init(decisions: [String: Decision], stats: Stats, books: [String: BookMeta],
         flipbooks: [Flipbook], cleaned: [String: CleanRecord], reminder: Reminder) {
        self.decisions = decisions
        self.stats = stats
        self.books = books
        self.flipbooks = flipbooks
        self.cleaned = cleaned
        self.reminder = reminder
    }

    // Aeltere Speicherstaende kennen die neuen Felder noch nicht.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        decisions = try c.decodeIfPresent([String: Decision].self, forKey: .decisions) ?? [:]
        stats = try c.decodeIfPresent(Stats.self, forKey: .stats) ?? Stats()
        books = try c.decodeIfPresent([String: BookMeta].self, forKey: .books) ?? [:]
        flipbooks = try c.decodeIfPresent([Flipbook].self, forKey: .flipbooks) ?? []
        cleaned = try c.decodeIfPresent([String: CleanRecord].self, forKey: .cleaned) ?? [:]
        reminder = try c.decodeIfPresent(Reminder.self, forKey: .reminder) ?? Reminder()
    }
}

struct MonthGroup: Identifiable, Hashable {
    let id: String          // "2026-10"
    let date: Date
    let items: [MediaItem]
}

struct DayGroup: Identifiable, Hashable {
    let id: String          // "2026-10-17"
    let date: Date
    let items: [MediaItem]
}

/// Ein Stapel aehnlicher Fotos; das beste liegt oben. Einzelfotos sind Stapel mit einem Element.
struct Pile: Identifiable, Hashable {
    let items: [MediaItem]
    var id: String { items[0].id }
    var best: MediaItem { items[0] }
    var isStack: Bool { items.count > 1 }
}

/// Ein Rueckgaengig-Schritt: welche Entscheidungen vorher galten.
struct UndoStep {
    let previous: [String: Decision?]
    let day: String
    let count: Int
}

/// Welches Buch geoeffnet wird.
enum BookKind: Hashable, Identifiable {
    case year(Int)
    case flipbook(String)

    var id: String {
        switch self {
        case .year(let y): return "year-\(y)"
        case .flipbook(let id): return "book-\(id)"
        }
    }
}

/// Aufraeumen eines Monats, optional ab einem bestimmten Tag.
struct CleanupTarget: Identifiable, Hashable {
    let monthKey: String
    var dayKey: String?
    var id: String { monthKey + (dayKey ?? "") }
}

/// Ein Stempel, der nach dem Aufraeumen gezeigt wird.
struct StampInfo: Identifiable {
    let id = UUID()
    let monthKey: String
    let record: CleanRecord
    let roomFor: Int
}

/// Fotos fuer die Vollbildansicht.
struct ViewerTarget: Identifiable {
    let id = UUID()
    let items: [MediaItem]
    let start: Int
}

enum Day {
    static func key(_ date: Date = .now) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func monthKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// "Oktober 2026" aus "2026-10".
    static func monthTitle(_ key: String, withYear: Bool = true) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2,
              let d = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)) else { return key }
        let month = d.formatted(.dateTime.month(.wide))
        return withYear ? "\(month) \(parts[0])" : month
    }
}

/// Bild-Fingerabdruck aus waagrechtem und senkrechtem Helligkeitsgefaelle (128 Bit).
struct DHash: Hashable {
    let h: UInt64
    let v: UInt64

    func distance(_ o: DHash) -> Int {
        (h ^ o.h).nonzeroBitCount + (v ^ o.v).nonzeroBitCount
    }
}

enum CleanupSort: String, CaseIterable, Identifiable {
    case date = "Datum"
    case size = "Größe"
    case suggested = "Vorschlag"
    var id: String { rawValue }
}
