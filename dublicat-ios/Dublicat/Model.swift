import Foundation
import SwiftUI

/// Ein Foto oder Video aus der Mediathek.
struct MediaItem: Identifiable, Hashable {
    let id: String
    let date: Date
    let isVideo: Bool
    let duration: TimeInterval
    let isScreenshot: Bool
    let width: Int
    let height: Int
    let monthKey: String
}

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

/// Was auf dem Geraet gespeichert wird: Entscheidungen und Fortschritt.
struct Persisted: Codable {
    var decisions: [String: Decision]
    var stats: Stats
}

/// Eine Wischrunde ueber eine Sammlung oder einen Monat.
struct SwipeSession: Identifiable {
    let id = UUID()
    let title: String
    let queue: [MediaItem]
}

/// Gruppen aehnlicher Fotos fuer den Vergleich.
struct CompareSet: Identifiable {
    let id = UUID()
    let groups: [[MediaItem]]
}

struct MediaCollection: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    let items: [MediaItem]
    var shuffle = false
}

struct MonthGroup: Identifiable {
    let id: String
    let date: Date
    let items: [MediaItem]
}

/// Ein Wisch-Schritt, damit er rueckgaengig gemacht werden kann.
struct HistoryEntry {
    let id: String
    let previous: Decision?
    let day: String
}

enum AppTab: Hashable {
    case sort, archive, favorites, stats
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
}

/// Bild-Fingerabdruck aus waagrechtem und senkrechtem Helligkeitsgefaelle (128 Bit).
struct DHash: Hashable {
    let h: UInt64
    let v: UInt64

    func distance(_ o: DHash) -> Int {
        (h ^ o.h).nonzeroBitCount + (v ^ o.v).nonzeroBitCount
    }
}
