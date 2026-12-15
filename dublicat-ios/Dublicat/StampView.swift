import SwiftUI
import PhotosUI

/// Nach dem Aufraeumen: der Stempel mit freigegebenem Platz, zum Teilen als Bild.
struct StampView: View {
    let info: StampInfo
    @Environment(\.dismiss) private var dismiss
    @State private var shown: Int64 = 0
    @State private var shareImage: Image?
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 18) {
            StampCard(monthKey: info.monthKey, bytes: shown, count: info.record.count, roomFor: info.roomFor)
                .frame(width: 300, height: 380)
                .scaleEffect(appeared ? 1 : 1.6)
                .rotationEffect(.degrees(appeared ? -4 : -18))
                .opacity(appeared ? 1 : 0)
            if let shareImage {
                ShareLink(item: shareImage,
                          preview: SharePreview("\(Day.monthTitle(info.monthKey)) aufgeräumt", image: shareImage)) {
                    Label("Stempel teilen", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            Button { dismiss() } label: { Text("Fertig").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Text("Gelöschte Fotos liegen noch 30 Tage unter „Zuletzt gelöscht“.")
                .font(.footnote).foregroundStyle(Theme.ink3)
        }
        .padding(24)
        .presentationDetents([.large])
        .sensoryFeedback(.success, trigger: appeared)
        .task {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { appeared = true }
            let renderer = ImageRenderer(content:
                StampCard(monthKey: info.monthKey, bytes: info.record.bytes, count: info.record.count, roomFor: info.roomFor)
                    .frame(width: 300, height: 380)
                    .padding(30)
                    .background(Theme.bg))
            renderer.scale = 3
            if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
            for step in 1...24 {
                try? await Task.sleep(for: .milliseconds(40))
                withAnimation { shown = info.record.bytes * Int64(step) / 24 }
            }
        }
    }
}

/// Der eigentliche Stempel: Monat, freigegebener Platz, wie viele Fotos jetzt reinpassen.
struct StampCard: View {
    let monthKey: String
    let bytes: Int64
    let count: Int
    let roomFor: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.card)
                .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 4, dash: [10, 6]))
                .padding(12)
            VStack(spacing: 10) {
                DoubleCat(back: Theme.fav, front: Theme.accent, face: Theme.card)
                    .frame(width: 70, height: 70)
                Text(Day.monthTitle(monthKey))
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("AUFGERÄUMT")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 3))
                    .rotationEffect(.degrees(-6))
                Divider().padding(.horizontal, 40)
                Text(Format.bytes(bytes))
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .foregroundStyle(Theme.keep)
                    .contentTransition(.numericText())
                Text(count > 0 ? "\(count) Fotos gelöscht" : "Alles behalten")
                    .font(.subheadline).foregroundStyle(Theme.ink2)
                if roomFor > 0 {
                    Text("Platz für ca. \(roomFor.formatted()) neue Fotos")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                }
            }
            .padding(24)
        }
    }
}

/// Einstellungen: Erinnerung, Aufraeum-Verlauf, Beiseitegelegtes, Favoriten, Fortschritt.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Abendliche Erinnerung", isOn: Binding(
                        get: { store.reminder.enabled },
                        set: { var r = store.reminder; r.enabled = $0; store.setReminder(r) }))
                    if store.reminder.enabled {
                        DatePicker("Uhrzeit", selection: Binding(
                            get: {
                                Calendar.current.date(from: DateComponents(hour: store.reminder.hour, minute: store.reminder.minute)) ?? .now
                            },
                            set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                var r = store.reminder
                                r.hour = c.hour ?? 21
                                r.minute = c.minute ?? 0
                                store.setReminder(r)
                            }), displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Jeden Abend schlägt DUBLICAT einen Monat zum Aufräumen vor.")
                }

                Section("Aufräum-Verlauf") {
                    let entries = store.cleaned.sorted { $0.key > $1.key }
                    if entries.isEmpty {
                        Text("Noch kein Monat aufgeräumt.").foregroundStyle(Theme.ink3)
                    }
                    ForEach(entries, id: \.key) { key, record in
                        HStack {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.keep)
                            VStack(alignment: .leading) {
                                Text(Day.monthTitle(key)).font(.headline)
                                Text("am \(record.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(Theme.ink3)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(Format.bytes(record.bytes)).font(.subheadline.weight(.semibold))
                                Text("\(record.count) gelöscht").font(.caption).foregroundStyle(Theme.ink3)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                Section("Sammlungen") {
                    NavigationLink { ArchiveView() } label: {
                        Label("Beiseitegelegt (\(store.archived.count))", systemImage: "tray.full")
                    }
                    NavigationLink { FavoritesView() } label: {
                        Label("Favoriten", systemImage: "heart")
                    }
                    NavigationLink { StatsView() } label: {
                        Label("Fortschritt", systemImage: "flame")
                    }
                }

                Section {
                    Text("Alles passiert auf diesem Gerät. Fotos werden nicht hochgeladen.")
                        .font(.footnote).foregroundStyle(Theme.ink3)
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { dismiss() } }
        }
    }
}

struct FlipbookEditorTarget: Identifiable {
    let id = UUID()
    let book: Flipbook?
}

/// Eigenes Fotobuch anlegen oder seine Fotos aendern.
struct FlipbookEditor: View {
    let target: FlipbookEditorTarget
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var selection: [PhotosPickerItem] = []
    @State private var ids: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Titel") {
                    TextField("z. B. Sommerurlaub", text: $title)
                }
                Section {
                    PhotosPicker(selection: $selection, maxSelectionCount: 500, selectionBehavior: .ordered,
                                 matching: .any(of: [.images, .videos]), photoLibrary: .shared()) {
                        Label(ids.isEmpty ? "Fotos auswählen" : "\(ids.count) Fotos ausgewählt", systemImage: "photo.on.rectangle.angled")
                    }
                } footer: {
                    Text("Wähle die Fotos für dein Buch, zum Beispiel eine Reise oder ein Fest.")
                }
            }
            .navigationTitle(target.book == nil ? "Neues Fotobuch" : "Fotobuch bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if let book = target.book {
                            store.updateFlipbook(book.id, ids: ids)
                            if !title.isEmpty { store.rename(.flipbook(book.id), to: title) }
                        } else {
                            let book = store.addFlipbook(title: title, ids: ids)
                            store.openBook = .flipbook(book.id)
                        }
                        dismiss()
                    }
                    .disabled(ids.isEmpty)
                }
            }
            .onChange(of: selection) { _, items in
                ids = items.compactMap(\.itemIdentifier)
            }
            .onAppear {
                if let book = target.book {
                    title = book.title
                    ids = book.ids
                }
            }
        }
    }
}
