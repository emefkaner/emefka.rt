import SwiftUI
import Photos
import Observation
import AVFoundation

/// Zentraler Zustand: Mediathek, Entscheidungen, Fortschritt.
@MainActor
@Observable
final class AppStore {
    var access: Access = Library.shared.access
    var items: [MediaItem] = []
    var sizes: [String: Int64] = [:]
    var decisions: [String: Decision] = [:]
    var stats = Stats()
    var loading = false
    var toast: String?
    var tab: AppTab = .sort
    var session: SwipeSession?
    var compare: CompareSet?
    var similarProgress: Double?

    @ObservationIgnored private var assets: [String: PHAsset] = [:]
    @ObservationIgnored private var hashes: [String: DHash] = [:]

    private static var storeURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dublicat.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.storeURL),
           let saved = try? JSONDecoder().decode(Persisted.self, from: data) {
            decisions = saved.decisions
            stats = saved.stats
        }
        if canRead { Task { await reload() } }
    }

    // MARK: Zugriff und Laden

    var canRead: Bool { access == .full || access == .limited }

    func requestAccess() async {
        access = await Library.shared.requestAccess()
        if canRead { await reload() }
    }

    func refreshAccess() {
        let before = access
        access = Library.shared.access
        if canRead && (before != access || items.isEmpty) { Task { await reload() } }
    }

    func reload() async {
        loading = items.isEmpty
        let result = await Task.detached(priority: .userInitiated) { Library.shared.fetchAll() }.value
        items = result.items
        assets = result.assets
        loading = false
        computeSizes()
    }

    /// Dateigroessen im Hintergrund ermitteln, in Paketen, damit die Oberflaeche fluessig bleibt.
    private func computeSizes() {
        let todo = assets.filter { sizes[$0.key] == nil }.map { ($0.key, $0.value) }
        guard !todo.isEmpty else { return }
        Task {
            for start in stride(from: 0, to: todo.count, by: 400) {
                let part = Array(todo[start..<min(start + 400, todo.count)])
                let done = await Task.detached(priority: .utility) { () -> [String: Int64] in
                    var batch: [String: Int64] = [:]
                    for (id, asset) in part { batch[id] = Library.shared.fileSize(asset) }
                    return batch
                }.value
                sizes.merge(done) { $1 }
            }
        }
    }

    func asset(_ id: String) -> PHAsset? { assets[id] }
    func size(_ item: MediaItem) -> Int64 { sizes[item.id] ?? 0 }

    /// `pixels`: Kantenlaenge in Bildpunkten (Punkte mal displayScale).
    func thumbnail(_ id: String, pixels: CGFloat) async -> UIImage? {
        guard let a = assets[id] else { return nil }
        return await Library.shared.image(a, side: pixels, fill: true)
    }

    func fullImage(_ id: String, side: CGFloat) async -> UIImage? {
        guard let a = assets[id] else { return nil }
        return await Library.shared.image(a, side: side, fill: false)
    }

    func playerItem(_ id: String) async -> AVPlayerItem? {
        guard let a = assets[id] else { return nil }
        return await Library.shared.playerItem(a)
    }

    // MARK: Abgeleitete Listen

    func isUnsorted(_ item: MediaItem) -> Bool { decisions[item.id] == nil }

    var archived: [MediaItem] { items.filter { decisions[$0.id]?.verdict == .archive } }
    var kept: [MediaItem] { items.filter { decisions[$0.id]?.verdict == .keep } }
    var favorites: [MediaItem] {
        items.filter { if let d = decisions[$0.id] { return d.verdict == .keep && d.favorite } else { return false } }
    }
    var unsortedCount: Int { items.reduce(0) { $0 + (decisions[$1.id] == nil ? 1 : 0) } }

    var collections: [MediaCollection] {
        let cal = Calendar.current
        let now = cal.dateComponents([.year, .month, .day], from: .now)
        let onThisDay = items.filter {
            let c = cal.dateComponents([.year, .month, .day], from: $0.date)
            return c.month == now.month && c.day == now.day && (c.year ?? 0) < (now.year ?? 0)
        }
        return [
            MediaCollection(id: "all", title: "Alle unsortierten", symbol: "square.stack.3d.up.fill", tint: Theme.keep, items: items),
            MediaCollection(id: "random", title: "Zufällig", symbol: "shuffle", tint: Theme.fav, items: items, shuffle: true),
            MediaCollection(id: "otd", title: "An diesem Tag", symbol: "calendar", tint: Theme.accent, items: onThisDay),
            MediaCollection(id: "shots", title: "Screenshots", symbol: "iphone", tint: .blue, items: items.filter { $0.isScreenshot }),
            MediaCollection(id: "videos", title: "Videos", symbol: "video.fill", tint: .purple, items: items.filter { $0.isVideo }),
            MediaCollection(id: "big", title: "Größte Dateien", symbol: "externaldrive.fill", tint: .gray,
                            items: items.sorted { (sizes[$0.id] ?? 0) > (sizes[$1.id] ?? 0) }),
        ]
    }

    var monthGroups: [MonthGroup] {
        var out: [MonthGroup] = []
        var key: String?
        var date = Date()
        var bucket: [MediaItem] = []
        for item in items {
            if item.monthKey != key {
                if let key, !bucket.isEmpty { out.append(MonthGroup(id: key, date: date, items: bucket)) }
                key = item.monthKey
                date = item.date
                bucket = []
            }
            bucket.append(item)
        }
        if let key, !bucket.isEmpty { out.append(MonthGroup(id: key, date: date, items: bucket)) }
        return out
    }

    // MARK: Wischen

    func startSwipe(_ title: String, _ list: [MediaItem], shuffle: Bool = false) {
        var queue = list.filter(isUnsorted)
        if shuffle { queue.shuffle() }
        guard !queue.isEmpty else {
            toast = "Hier ist schon alles sortiert ✓"
            return
        }
        session = SwipeSession(title: title, queue: queue)
    }

    @discardableResult
    func decide(_ item: MediaItem, _ verdict: Verdict, favorite: Bool = false) -> HistoryEntry {
        let previous = decisions[item.id]
        let wasFav = previous?.favorite ?? false
        if favorite && !wasFav { syncFavorite([item.id], true) }
        decisions[item.id] = Decision(verdict: verdict, favorite: favorite || (verdict == .keep && wasFav), time: .now)
        let day = Day.key()
        stats.days[day, default: 0] += 1
        if stats.days[day] == stats.goal { toast = "Tagesziel erreicht! 🎉" }
        save()
        return HistoryEntry(id: item.id, previous: previous, day: day)
    }

    func undo(_ h: HistoryEntry) {
        if decisions[h.id]?.favorite == true && !(h.previous?.favorite ?? false) { syncFavorite([h.id], false) }
        decisions[h.id] = h.previous
        stats.days[h.day] = max(0, (stats.days[h.day] ?? 1) - 1)
        save()
    }

    private func syncFavorite(_ ids: [String], _ value: Bool) {
        Task.detached { await Library.shared.setFavorite(ids, value) }
    }

    // MARK: Archiv und Favoriten

    func restore(_ ids: Set<String>) {
        for id in ids { decisions[id] = nil }
        save()
    }

    func keep(_ ids: Set<String>) {
        for id in ids { decisions[id] = Decision(verdict: .keep, favorite: false, time: .now) }
        save()
    }

    func unfavorite(_ ids: Set<String>) {
        for id in ids { decisions[id]?.favorite = false }
        syncFavorite(Array(ids), false)
        save()
    }

    /// Loescht das Archiv ueber den Systemdialog. Liefert freigegebene Bytes und Anzahl.
    func emptyArchive() async -> (bytes: Int64, count: Int)? {
        let list = archived
        guard !list.isEmpty else { return nil }
        do {
            try await Library.shared.delete(list.map(\.id))
        } catch {
            toast = "Löschen abgebrochen"
            return nil
        }
        let ids = Set(list.map(\.id))
        let bytes = list.reduce(Int64(0)) { $0 + size($1) }
        items.removeAll { ids.contains($0.id) }
        for id in ids {
            decisions[id] = nil
            assets[id] = nil
            sizes[id] = nil
        }
        stats.freed += bytes
        stats.deleted += list.count
        save()
        return (bytes, list.count)
    }

    // MARK: Aehnliche Fotos

    func findSimilar() async {
        let candidates = items.filter { !$0.isVideo && isUnsorted($0) }.sorted { $0.date < $1.date }
        guard candidates.count > 1 else {
            toast = "Keine ähnlichen Fotos gefunden"
            return
        }
        similarProgress = 0
        for (i, item) in candidates.enumerated() where hashes[item.id] == nil {
            if let a = assets[item.id], let h = await Library.shared.hash(a) { hashes[item.id] = h }
            if i % 20 == 0 { similarProgress = Double(i) / Double(candidates.count) }
        }
        similarProgress = nil

        let list = candidates.filter { hashes[$0.id] != nil }
        var parent = Array(list.indices)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        func unite(_ a: Int, _ b: Int) { parent[find(a)] = find(b) }
        var exact: [DHash: Int] = [:]
        for i in list.indices {
            let hi = hashes[list[i].id]!
            if let j = exact[hi] { unite(i, j) } else { exact[hi] = i }
            // Gleicher Fingerabdruck = Duplikat, egal wann. Aehnlich nur innerhalb von 30 Minuten.
            var j = i + 1
            while j < list.count, list[j].date.timeIntervalSince(list[i].date) <= 30 * 60 {
                if hi.distance(hashes[list[j].id]!) <= 20 { unite(i, j) }
                j += 1
            }
        }
        var groups: [Int: [MediaItem]] = [:]
        for i in list.indices { groups[find(i), default: []].append(list[i]) }
        let result = groups.values
            .filter { $0.count > 1 }
            .map { group in group.sorted { a, b in size(a) > size(b) } }
            .sorted { a, b in a[0].date > b[0].date }
        if result.isEmpty {
            toast = "Keine ähnlichen Fotos gefunden"
        } else {
            compare = CompareSet(groups: result)
        }
    }

    // MARK: Fortschritt

    var today: Int { stats.days[Day.key()] ?? 0 }

    var streak: Int {
        var n = 0
        var d = Date()
        if (stats.days[Day.key(d)] ?? 0) == 0 { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        while (stats.days[Day.key(d)] ?? 0) > 0 {
            n += 1
            d = Calendar.current.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }

    var longestStreak: Int {
        let keys = stats.days.filter { $0.value > 0 }.keys.sorted()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var best = 0, cur = 0
        var prev: Date?
        for k in keys {
            guard let d = f.date(from: k) else { continue }
            if let prev, Calendar.current.dateComponents([.day], from: prev, to: d).day == 1 { cur += 1 } else { cur = 1 }
            best = max(best, cur)
            prev = d
        }
        return best
    }

    var totalSorted: Int { stats.days.values.reduce(0, +) }

    func setGoal(_ g: Int) {
        stats.goal = g
        save()
    }

    func resetProgress() {
        decisions = [:]
        stats = Stats(goal: stats.goal)
        save()
    }

    private func save() {
        let snapshot = Persisted(decisions: decisions, stats: stats)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: Self.storeURL, options: .atomic)
        }
    }
}
