import SwiftUI

/// Archiv: hier landet alles, was nach links gewischt wurde.
struct ArchiveView: View {
    @Environment(AppStore.self) private var store
    @State private var selection: Set<String> = []
    @State private var freed: FreedResult?
    @State private var deleting = false

    var body: some View {
        let list = store.archived
        let bytes = list.reduce(Int64(0)) { $0 + store.size($1) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(Format.count(list.count, "Medium", "Medien")) · \(Format.bytes(bytes))")
                    .foregroundStyle(Theme.ink2)
                if list.isEmpty {
                    EmptyState(symbol: "archivebox", title: "Nichts beiseitegelegt",
                               text: "Alles, was du beim Aufräumen nach rechts wischst, landet hier. Gelöscht wird erst nach deiner Bestätigung.")
                } else {
                    Button(role: .destructive) {
                        deleting = true
                        Task {
                            if let r = await store.emptyArchive() { freed = FreedResult(bytes: r.bytes, count: r.count) }
                            selection = []
                            deleting = false
                        }
                    } label: {
                        Label("Alles löschen · \(Format.bytes(bytes)) freigeben", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.large)
                    .disabled(deleting)
                    SelectableGrid(items: list, selection: $selection)
                }
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Beiseitegelegt")
        .toolbar {
            if !list.isEmpty {
                Button(selection.count == list.count ? "Keine" : "Alle") {
                    selection = selection.count == list.count ? [] : Set(list.map(\.id))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !selection.isEmpty {
                SelectionBar(count: selection.count) {
                    Button("Zurücklegen") { store.restore(selection); selection = [] }
                    Button("Behalten") { store.keep(selection); selection = [] }
                }
            }
        }
        .sheet(item: $freed) { FreedSheet(result: $0) }
    }
}

struct FreedResult: Identifiable {
    let id = UUID()
    let bytes: Int64
    let count: Int
}

/// Zeigt nach dem Leeren, wie viel Platz frei geworden ist.
struct FreedSheet: View {
    let result: FreedResult
    @Environment(\.dismiss) private var dismiss
    @State private var shown: Int64 = 0

    var body: some View {
        VStack(spacing: 16) {
            Text("✨").font(.system(size: 56))
            Text(Format.bytes(shown))
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundStyle(Theme.keep)
                .contentTransition(.numericText())
            Text("\(Format.count(result.count, "Medium", "Medien")) gelöscht. So viel Platz hast du gerade freigemacht.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.ink2)
            Text("Die Medien liegen noch 30 Tage unter „Zuletzt gelöscht“.")
                .font(.footnote).foregroundStyle(Theme.ink3)
            Button { dismiss() } label: { Text("Super").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(28)
        .presentationDetents([.medium])
        .task {
            for step in 1...20 {
                try? await Task.sleep(for: .milliseconds(45))
                withAnimation { shown = result.bytes * Int64(step) / 20 }
            }
        }
    }
}

/// Favoriten: mit Stern markierte Medien; sie sind auch in der Fotos-App Favoriten.
struct FavoritesView: View {
    @Environment(AppStore.self) private var store
    @State private var selection: Set<String> = []

    var body: some View {
        let list = store.favorites
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(Format.count(list.count, "Medium", "Medien")).foregroundStyle(Theme.ink2)
                if list.isEmpty {
                    EmptyState(symbol: "star", title: "Noch keine Favoriten",
                               text: "Tippe in der Vollbildansicht auf das Herz. Favoriten erscheinen auch in der Fotos-App.")
                } else {
                    SelectableGrid(items: list, selection: $selection)
                }
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Favoriten")
        .safeAreaInset(edge: .bottom) {
            if !selection.isEmpty {
                SelectionBar(count: selection.count) {
                    Button("Kein Favorit mehr") { store.unfavorite(selection); selection = [] }
                }
            }
        }
    }
}

struct SelectionBar<Actions: View>: View {
    let count: Int
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            Text("\(count) ausgewählt").font(.headline)
            Spacer()
            actions().buttonStyle(.bordered)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 42)).foregroundStyle(Theme.ink3)
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

/// Fortschritt: Serie, Tagesziel, Kalender, Summen.
struct StatsView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmReset = false
    private let goals = [20, 50, 100, 200]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    Image(systemName: "flame.fill").font(.system(size: 44)).foregroundStyle(.orange)
                    VStack(alignment: .leading) {
                        Text(Format.count(store.streak, "Tag", "Tage")).font(.system(size: 32, weight: .heavy, design: .rounded))
                        Text("Serie · längste: \(Format.count(store.longestStreak, "Tag", "Tage"))").foregroundStyle(Theme.ink2)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Tagesziel").font(.headline)
                        Spacer()
                        Text("\(store.today) / \(store.stats.goal)").foregroundStyle(Theme.ink2)
                    }
                    ProgressBar(value: Double(store.today) / Double(max(store.stats.goal, 1)))
                    Picker("Tagesziel", selection: Binding(get: { store.stats.goal }, set: { store.setGoal($0) })) {
                        ForEach(goals, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Heatmap(days: store.stats.days, goal: store.stats.goal)
                }
                .padding(16).card()

                Text("INSGESAMT").font(.footnote.weight(.heavy)).tracking(1).foregroundStyle(Theme.ink3).padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    stat(store.totalSorted.formatted(), "sortiert")
                    stat(Format.bytes(store.stats.freed), "freigegeben")
                    stat(store.kept.count.formatted(), "behalten")
                    stat(store.archived.count.formatted(), "im Archiv")
                    stat(store.favorites.count.formatted(), "Favoriten")
                    stat(store.stats.deleted.formatted(), "gelöscht")
                }

                Button("Fortschritt zurücksetzen", role: .destructive) { confirmReset = true }
                    .padding(.top, 12)
                Text("Alles wird nur auf diesem Gerät gespeichert. Fotos werden nicht hochgeladen.")
                    .font(.footnote).foregroundStyle(Theme.ink3)
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Fortschritt")
        .confirmationDialog("Fortschritt zurücksetzen?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Zurücksetzen", role: .destructive) { store.resetProgress() }
        } message: {
            Text("Alle Entscheidungen und die Serie werden gelöscht. Deine Fotos bleiben unberührt.")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.footnote).foregroundStyle(Theme.ink3)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

/// Kalender der letzten 17 Wochen: je kraeftiger, desto naeher am Tagesziel.
struct Heatmap: View {
    let days: [String: Int]
    let goal: Int

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let weekday = (cal.component(.weekday, from: today) + 5) % 7  // Montag = 0
        let start = cal.date(byAdding: .day, value: -(16 * 7 + weekday), to: today)!
        let count = 16 * 7 + weekday + 1
        let rows = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)
        LazyHGrid(rows: rows, spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let n = days[Day.key(d)] ?? 0
                RoundedRectangle(cornerRadius: 3)
                    .fill(n == 0 ? Theme.card2 : Theme.keep.opacity(min(1, 0.3 + 0.7 * Double(n) / Double(max(goal, 1)))))
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if i == count - 1 { RoundedRectangle(cornerRadius: 3).stroke(Theme.ink, lineWidth: 1.5) }
                    }
            }
        }
        .frame(height: 7 * 14 + 6 * 3)
        .accessibilityLabel("Kalender der sortierten Medien")
    }
}
