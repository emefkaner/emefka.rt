import SwiftUI
import Photos
import Observation
import AVFoundation
import UserNotifications

/// Zentraler Zustand: Mediathek, Entscheidungen, Buecher, Verlauf.
@MainActor
@Observable
final class AppStore {
    var access: Access = Library.shared.access
    var items: [MediaItem] = []
    var sizes: [String: Int64] = [:]
    var decisions: [String: Decision] = [:]
    var stats = Stats()
    var books: [String: BookMeta] = [:]
    var flipbooks: [Flipbook] = []
    var cleaned: [String: CleanRecord] = [:]
    var reminder = Reminder()
    var loading = false
    var toast: String?

    // Was gerade geoeffnet ist.
    var openBook: BookKind?
    var cleanup: CleanupTarget?
    var stamp: StampInfo?
    var viewer: ViewerTarget?

    @ObservationIgnored private var assets: [String: PHAsset] = [:]
    @ObservationIgnored private var watcher: LibraryWatcher?
    @ObservationIgnored private var reloadPending = false
    @ObservationIgnored private var screenshotOpened = false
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
            books = saved.books
            flipbooks = saved.flipbooks
            cleaned = saved.cleaned
            reminder = saved.reminder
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
        if watcher == nil {
            watcher = LibraryWatcher { [weak self] in
                Task { @MainActor in self?.libraryChanged() }
            }
        }
        loading = items.isEmpty
        let result = await Task.detached(priority: .userInitiated) { Library.shared.fetchAll() }.value
        items = result.items
        assets = result.assets
        loading = false
        computeSizes()
        #if DEBUG
        openForScreenshot()
        #endif
        await scheduleReminder()
    }

    /// Mediathek hat sich geaendert (neue Fotos, ausserhalb geloescht, oder erst fertig eingerichtet):
    /// kurz sammeln, dann neu lesen.
    private func libraryChanged() {
        guard !reloadPending else { return }
        reloadPending = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            reloadPending = false
            await reload()
        }
    }

    #if DEBUG
    /// Nur fuer Bildschirmfotos im Simulator: `-DublicatOpen book|cleanup` oeffnet direkt eine Ansicht.
    private func openForScreenshot() {
        let args = ProcessInfo.processInfo.arguments
        guard !screenshotOpened, let i = args.firstIndex(of: "-DublicatOpen"), i + 1 < args.count else { return }
        screenshotOpened = true
        switch args[i + 1] {
        case "book":
            if let y = years.first { openBook = .year(y) }
        case "cleanup":
            if let key = items.first?.monthKey { cleanup = CleanupTarget(monthKey: key) }
        default:
            break
        }
    }
    #endif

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

    func size(_ item: MediaItem) -> Int64 { sizes[item.id] ?? 0 }
    func item(_ id: String) -> MediaItem? { items.first { $0.id == id } }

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

    // MARK: Jahre, Monate, Tage

    func isUnsorted(_ item: MediaItem) -> Bool { decisions[item.id] == nil }

    var years: [Int] { Array(Set(items.map(\.year))).sorted(by: >) }

    func items(inYear year: Int) -> [MediaItem] { items.filter { $0.year == year } }

    /// Monate eines Jahres, Januar zuerst (Reihenfolge im Buch).
    func months(inYear year: Int) -> [MonthGroup] {
        let list = items(inYear: year)
        let grouped = Dictionary(grouping: list, by: \.monthKey)
        return grouped.keys.sorted().map { key in
            let monthItems = grouped[key]!.sorted { $0.date < $1.date }
            return MonthGroup(id: key, date: monthItems[0].date, items: monthItems)
        }
    }

    func monthItems(_ key: String) -> [MediaItem] {
        items.filter { $0.monthKey == key }.sorted { $0.date < $1.date }
    }

    func days(_ monthKey: String) -> [DayGroup] {
        let grouped = Dictionary(grouping: monthItems(monthKey), by: \.dayKey)
        return grouped.keys.sorted().map { key in
            let list = grouped[key]!
            return DayGroup(id: key, date: list[0].date, items: list)
        }
    }

    func unsortedCount(_ list: [MediaItem]) -> Int { list.reduce(0) { $0 + (decisions[$1.id] == nil ? 1 : 0) } }

    /// Ein Tag ist geschafft, wenn ueber jedes Foto entschieden wurde.
    func isDayCleared(_ list: [MediaItem]) -> Bool { !list.isEmpty && unsortedCount(list) == 0 }

    func isMonthCleaned(_ key: String) -> Bool {
        let list = monthItems(key)
        return cleaned[key] != nil && unsortedCount(list) == 0
    }

    /// Der Monat mit den meisten unsortierten Fotos.
    var suggestedMonth: MonthGroup? {
        let grouped = Dictionary(grouping: items.filter(isUnsorted), by: \.monthKey)
        guard let best = grouped.max(by: { a, b in
            a.value.count == b.value.count ? a.key < b.key : a.value.count < b.value.count
        }) else { return nil }
        let list = best.value.sorted { $0.date < $1.date }
        return MonthGroup(id: best.key, date: list[0].date, items: list)
    }

    /// Fotos vom heutigen Kalendertag aus frueheren Jahren, neueste zuerst.
    var onThisDay: [MediaItem] {
        let cal = Calendar.current
        let now = cal.dateComponents([.year, .month, .day], from: .now)
        return items.filter {
            let c = cal.dateComponents([.year, .month, .day], from: $0.date)
            return c.month == now.month && c.day == now.day && (c.year ?? 0) < (now.year ?? 0)
        }
    }

    // MARK: Stapel aehnlicher Fotos

    /// Fasst Serien und kurz hintereinander gemachte, aehnliche Fotos zu Stapeln zusammen.
    /// Oben liegt das beste: Favorit zuerst, dann die groesste Datei, dann die hoechste Aufloesung.
    func piles(for list: [MediaItem]) async -> [Pile] {
        let sorted = list.sorted { $0.date < $1.date }
        for item in sorted where !item.isVideo && hashes[item.id] == nil {
            if let a = assets[item.id], let h = await Library.shared.hash(a) { hashes[item.id] = h }
        }
        var result: [[MediaItem]] = []
        for item in sorted {
            if var last = result.last, let prev = last.last, !item.isVideo, !prev.isVideo,
               item.date.timeIntervalSince(prev.date) <= 90,
               let a = hashes[item.id], let b = hashes[prev.id], a.distance(b) <= 22 {
                last.append(item)
                result[result.count - 1] = last
            } else {
                result.append([item])
            }
        }
        return result.map { group in
            Pile(items: group.sorted { a, b in
                let fa = a.isFavorite || decisions[a.id]?.favorite == true
                let fb = b.isFavorite || decisions[b.id]?.favorite == true
                if fa != fb { return fa }
                if size(a) != size(b) { return size(a) > size(b) }
                return a.width * a.height > b.width * b.height
            })
        }
    }

    func sortPiles(_ piles: [Pile], by sort: CleanupSort) -> [Pile] {
        switch sort {
        case .date:
            return piles.sorted { $0.best.date < $1.best.date }
        case .size:
            return piles.sorted { pileSize($0) > pileSize($1) }
        case .suggested:
            func score(_ p: Pile) -> Int {
                let b = p.best
                if b.isScreenshot || b.isScreenRecording { return 0 }
                if p.isStack { return 1 }
                if b.isVideo { return 2 }
                return 3
            }
            return piles.sorted { a, b in
                score(a) == score(b) ? pileSize(a) > pileSize(b) : score(a) < score(b)
            }
        }
    }

    func pileSize(_ p: Pile) -> Int64 { p.items.reduce(Int64(0)) { $0 + size($1) } }

    // MARK: Entscheiden

    private func set(_ ids: [String], _ verdict: Verdict) -> UndoStep {
        var previous: [String: Decision?] = [:]
        for id in ids {
            previous[id] = decisions[id]
            decisions[id] = Decision(verdict: verdict, favorite: decisions[id]?.favorite ?? false, time: .now)
        }
        let day = Day.key()
        stats.days[day, default: 0] += ids.count
        save()
        return UndoStep(previous: previous, day: day, count: ids.count)
    }

    /// Nach rechts gewischt: beiseitelegen. Bei einem Stapel bleibt das beste Foto.
    func setAside(_ pile: Pile) -> UndoStep {
        var step = set(pile.items.dropFirst().map(\.id), .archive)
        let keepBest = set([pile.best.id], pile.isStack ? .keep : .archive)
        step = UndoStep(previous: step.previous.merging(keepBest.previous) { a, _ in a },
                        day: step.day, count: step.count + keepBest.count)
        return step
    }

    /// Nach links gewischt: alles im Stapel behalten.
    func keep(_ pile: Pile) -> UndoStep { set(pile.items.map(\.id), .keep) }

    /// Einzelentscheidung im geoeffneten Stapel.
    func decide(_ item: MediaItem, _ verdict: Verdict) -> UndoStep { set([item.id], verdict) }

    func undo(_ step: UndoStep) {
        for (id, prev) in step.previous { decisions[id] = prev }
        stats.days[step.day] = max(0, (stats.days[step.day] ?? step.count) - step.count)
        save()
    }

    func toggleFavorite(_ item: MediaItem) {
        let now = !(decisions[item.id]?.favorite ?? item.isFavorite)
        var d = decisions[item.id] ?? Decision(verdict: .keep, favorite: now, time: .now)
        d.favorite = now
        if now { d.verdict = .keep }
        decisions[item.id] = d
        Task.detached { await Library.shared.setFavorite([item.id], now) }
        save()
    }

    func setAsideIn(_ monthKey: String) -> [MediaItem] {
        monthItems(monthKey).filter { decisions[$0.id]?.verdict == .archive }
    }

    /// Loescht die beiseitegelegten Fotos eines Monats ueber den Systemdialog und erzeugt den Stempel.
    func finishMonth(_ monthKey: String) async {
        let list = setAsideIn(monthKey)
        var bytes: Int64 = 0
        if !list.isEmpty {
            do {
                try await Library.shared.delete(list.map(\.id))
            } catch {
                toast = "Löschen abgebrochen"
                return
            }
            bytes = list.reduce(Int64(0)) { $0 + size($1) }
            remove(Set(list.map(\.id)))
            stats.freed += bytes
            stats.deleted += list.count
        }
        var record = cleaned[monthKey] ?? CleanRecord(date: .now, bytes: 0, count: 0)
        record.date = .now
        record.bytes += bytes
        record.count += list.count
        cleaned[monthKey] = record
        save()
        stamp = StampInfo(monthKey: monthKey, record: record, roomFor: roomFor(record.bytes))
        Task { await scheduleReminder(ask: true) }
    }

    /// Wie viele Fotos durchschnittlicher Groesse in den freien Platz passen.
    func roomFor(_ bytes: Int64) -> Int {
        let photos = items.filter { !$0.isVideo }.compactMap { sizes[$0.id] }.filter { $0 > 0 }
        guard !photos.isEmpty else { return 0 }
        let avg = photos.reduce(Int64(0), +) / Int64(photos.count)
        return avg > 0 ? Int(bytes / avg) : 0
    }

    private func remove(_ ids: Set<String>) {
        items.removeAll { ids.contains($0.id) }
        for id in ids {
            decisions[id] = nil
            assets[id] = nil
            sizes[id] = nil
        }
        for i in flipbooks.indices { flipbooks[i].ids.removeAll { ids.contains($0) } }
    }

    // MARK: Gesamtes Beiseitegelegte, Favoriten, Fortschritt

    var archived: [MediaItem] { items.filter { decisions[$0.id]?.verdict == .archive } }
    var kept: [MediaItem] { items.filter { decisions[$0.id]?.verdict == .keep } }
    var favorites: [MediaItem] {
        items.filter { decisions[$0.id]?.favorite ?? $0.isFavorite }
    }

    func restore(_ ids: Set<String>) {
        for id in ids { decisions[id] = nil }
        save()
    }

    func keep(_ ids: Set<String>) {
        for id in ids { decisions[id] = Decision(verdict: .keep, favorite: decisions[id]?.favorite ?? false, time: .now) }
        save()
    }

    func unfavorite(_ ids: Set<String>) {
        for id in ids {
            var d = decisions[id] ?? Decision(verdict: .keep, favorite: false, time: .now)
            d.favorite = false
            decisions[id] = d
        }
        let list = Array(ids)
        Task.detached { await Library.shared.setFavorite(list, false) }
        save()
    }

    /// Loescht alles Beiseitegelegte aus allen Monaten.
    func emptyArchive() async -> (bytes: Int64, count: Int)? {
        let list = archived
        guard !list.isEmpty else { return nil }
        do {
            try await Library.shared.delete(list.map(\.id))
        } catch {
            toast = "Löschen abgebrochen"
            return nil
        }
        let bytes = list.reduce(Int64(0)) { $0 + size($1) }
        remove(Set(list.map(\.id)))
        stats.freed += bytes
        stats.deleted += list.count
        save()
        return (bytes, list.count)
    }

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
        cleaned = [:]
        save()
    }

    // MARK: Buecher

    func title(for kind: BookKind) -> String {
        if let t = books[kind.id]?.title, !t.isEmpty { return t }
        switch kind {
        case .year(let y): return String(y)
        case .flipbook(let id): return flipbooks.first { $0.id == id }?.title ?? "Fotobuch"
        }
    }

    func rename(_ kind: BookKind, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .flipbook(let id) = kind, let i = flipbooks.firstIndex(where: { $0.id == id }), !t.isEmpty {
            flipbooks[i].title = t
        }
        books[kind.id, default: BookMeta()].title = t.isEmpty ? nil : t
        save()
    }

    func bookItems(_ kind: BookKind) -> [MediaItem] {
        switch kind {
        case .year(let y):
            return items(inYear: y).sorted { $0.date < $1.date }
        case .flipbook(let id):
            guard let book = flipbooks.first(where: { $0.id == id }) else { return [] }
            let lookup = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return book.ids.compactMap { lookup[$0] }
        }
    }

    func cover(for kind: BookKind) -> MediaItem? {
        if let id = books[kind.id]?.coverID, let item = item(id) { return item }
        let list = bookItems(kind)
        return list.first { $0.isFavorite || decisions[$0.id]?.favorite == true } ?? list.first
    }

    func setCover(_ kind: BookKind, _ item: MediaItem) {
        books[kind.id, default: BookMeta()].coverID = item.id
        save()
    }

    func addFlipbook(title: String, ids: [String]) -> Flipbook {
        let book = Flipbook(title: title.isEmpty ? "Neues Fotobuch" : title, ids: ids)
        flipbooks.insert(book, at: 0)
        save()
        return book
    }

    func updateFlipbook(_ id: String, ids: [String]) {
        guard let i = flipbooks.firstIndex(where: { $0.id == id }) else { return }
        flipbooks[i].ids = ids
        save()
    }

    func deleteFlipbook(_ id: String) {
        flipbooks.removeAll { $0.id == id }
        books["book-\(id)"] = nil
        save()
    }

    // MARK: Abendliche Erinnerung

    func setReminder(_ r: Reminder) {
        reminder = r
        save()
        Task { await scheduleReminder() }
    }

    /// `ask`: nur dann nach der Mitteilungs-Erlaubnis fragen, wenn der Nutzer gerade etwas getan hat
    /// (Erinnerung eingestellt oder ersten Monat abgeschlossen) – nicht schon beim ersten Start.
    func scheduleReminder(ask: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["evening"])
        guard reminder.enabled else { return }
        if !ask, await center.notificationSettings().authorizationStatus == .notDetermined { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "Zeit zum Aufräumen"
        if let m = suggestedMonth {
            content.body = "\(Day.monthTitle(m.id)) wartet: \(m.items.count == 1 ? "1 Foto ist" : "\(m.items.count.formatted()) Fotos sind") noch unsortiert."
        } else {
            content.body = "Schau, ob ein Monat Platz für neue Fotos machen kann."
        }
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: DateComponents(hour: reminder.hour, minute: reminder.minute), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: "evening", content: content, trigger: trigger))
    }

    // MARK: Speichern

    private func save() {
        let snapshot = Persisted(decisions: decisions, stats: stats, books: books,
                                 flipbooks: flipbooks, cleaned: cleaned, reminder: reminder)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: Self.storeURL, options: .atomic)
        }
    }
}
