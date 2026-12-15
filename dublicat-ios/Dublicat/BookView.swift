import SwiftUI

enum BookPage: Identifiable {
    case cover
    case month(MonthGroup)
    case photos(Int, [MediaItem])

    var id: String {
        switch self {
        case .cover: return "cover"
        case .month(let m): return m.id
        case .photos(let i, _): return "p\(i)"
        }
    }
}

/// Ein Jahr oder eigenes Fotobuch als Buch, dessen Seiten sich in 3D umblaettern.
struct BookView: View {
    let kind: BookKind
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var progress: CGFloat = 0      // 0...1 der laufenden Umblaetterbewegung
    @State private var forward = true
    @State private var turning = false
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var pickingCover = false

    private var pages: [BookPage] {
        switch kind {
        case .year(let y):
            return [.cover] + store.months(inYear: y).map { .month($0) }
        case .flipbook:
            let list = store.bookItems(kind)
            let chunks = stride(from: 0, to: list.count, by: 4).map { Array(list[$0..<min($0 + 4, list.count)]) }
            return [.cover] + chunks.enumerated().map { .photos($0.offset, $0.element) }
        }
    }

    var body: some View {
        let pages = self.pages
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(Theme.ink)
                        .frame(width: 42, height: 42).background(Theme.card, in: Circle())
                }
                .accessibilityLabel("Schließen")
                Spacer()
                Text(store.title(for: kind)).font(.headline).lineLimit(1)
                Spacer()
                Text("\(min(page + 1, pages.count))/\(pages.count)")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(Theme.ink2)
                    .frame(minWidth: 42, alignment: .trailing)
            }

            GeometryReader { g in
                ZStack {
                    // Darunter: die Seite, die beim Umblaettern sichtbar wird.
                    if turning && forward, page + 1 < pages.count {
                        pageView(pages[page + 1], pages: pages)
                    } else {
                        pageView(pages[min(page, pages.count - 1)], pages: pages)
                    }
                    // Darueber: die Seite, die sich gerade dreht.
                    if turning {
                        let turningPage = forward ? pages[page] : pages[max(page - 1, 0)]
                        let angle = forward ? -180 * Double(progress) : -180 * Double(1 - progress)
                        ZStack {
                            pageView(turningPage, pages: pages).opacity(angle > -90 ? 1 : 0)
                            Paper().opacity(angle > -90 ? 0 : 1)
                        }
                        .overlay(Color.black.opacity(0.18 * sin(abs(angle) * .pi / 180)))
                        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
                        .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 15)
                        .onChanged { v in
                            let dx = v.translation.width
                            if !turning {
                                if dx < 0, page + 1 < pages.count { forward = true; turning = true }
                                else if dx > 0, page > 0 { forward = false; turning = true }
                                else { return }
                            }
                            progress = min(1, max(0, (forward ? -dx : dx) / max(g.size.width, 1)))
                        }
                        .onEnded { v in
                            guard turning else { return }
                            let fling = (forward ? -v.predictedEndTranslation.width : v.predictedEndTranslation.width) / max(g.size.width, 1)
                            finishTurn(complete: progress > 0.35 || fling > 0.8)
                        }
                )
            }

            HStack(spacing: 40) {
                Button { turn(forward: false) } label: { Image(systemName: "chevron.left").font(.title2.weight(.bold)) }
                    .disabled(page == 0 || turning)
                    .accessibilityLabel("Vorherige Seite")
                Button { turn(forward: true) } label: { Image(systemName: "chevron.right").font(.title2.weight(.bold)) }
                    .disabled(page + 1 >= pages.count || turning)
                    .accessibilityLabel("Nächste Seite")
            }
            .padding(.bottom, 6)
        }
        .padding(16)
        .background(Theme.bg.ignoresSafeArea())
        .alert("Buch umbenennen", isPresented: $renaming) {
            TextField("Titel", text: $newTitle)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") { store.rename(kind, to: newTitle) }
        }
        .sheet(isPresented: $pickingCover) { CoverPicker(kind: kind) }
    }

    // MARK: Umblaettern

    private func turn(forward f: Bool) {
        guard !turning else { return }
        forward = f
        progress = 0
        turning = true
        finishTurn(complete: true)
    }

    private func finishTurn(complete: Bool) {
        withAnimation(.easeOut(duration: 0.45)) {
            progress = complete ? 1 : 0
        } completion: {
            if complete { page += forward ? 1 : -1 }
            turning = false
            progress = 0
        }
    }

    // MARK: Seiten

    @ViewBuilder
    private func pageView(_ p: BookPage, pages: [BookPage]) -> some View {
        ZStack {
            Paper()
            switch p {
            case .cover: coverPage(pages: pages)
            case .month(let m): MonthPage(month: m)
            case .photos(_, let list): photosPage(list)
            }
        }
    }

    private func coverPage(pages: [BookPage]) -> some View {
        VStack(spacing: 14) {
            if let cover = store.cover(for: kind) {
                AssetThumb(item: cover, side: 600)
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            Button {
                newTitle = store.title(for: kind)
                renaming = true
            } label: {
                HStack(spacing: 6) {
                    Text(store.title(for: kind)).font(.system(size: 30, weight: .heavy, design: .rounded))
                    Image(systemName: "pencil").font(.footnote).foregroundStyle(Theme.ink3)
                }
                .foregroundStyle(Theme.ink)
            }
            .accessibilityHint("Titel ändern")
            Text("\(Format.count(store.bookItems(kind).count, "Foto", "Fotos")) · \(Format.count(pages.count - 1, "Seite", "Seiten"))")
                .foregroundStyle(Theme.ink2)
            Button("Titelbild wählen") { pickingCover = true }
                .font(.subheadline.weight(.semibold))
            Text("Zum Umblättern nach links wischen").font(.footnote).foregroundStyle(Theme.ink3)
        }
        .padding(24)
    }

    private func photosPage(_ list: [MediaItem]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(list) { item in
                Button {
                    let all = store.bookItems(kind)
                    store.viewer = ViewerTarget(items: all, start: all.firstIndex(of: item) ?? 0)
                } label: {
                    AssetThumb(item: item, side: 300)
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
    }
}

/// Papierseite mit leichtem Schatten am Bund.
struct Paper: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Theme.card)
            .overlay(alignment: .leading) {
                LinearGradient(colors: [.black.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .shadow(color: .black.opacity(0.12), radius: 10, y: 6)
    }
}

/// Monatsseite: Kalender mit einem Foto pro Tag und Sternen fuer aufgeraeumte Tage.
struct MonthPage: View {
    let month: MonthGroup
    @Environment(AppStore.self) private var store

    var body: some View {
        let cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month.date))!
        let daysInMonth = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = (cal.component(.weekday, from: first) + 5) % 7   // Montag = 0
        let byDay = Dictionary(grouping: store.monthItems(month.id), by: { cal.component(.day, from: $0.date) })
        let all = store.monthItems(month.id)
        let open = store.unsortedCount(all)
        let record = store.cleaned[month.id]

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Day.monthTitle(month.id, withYear: false))
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                Spacer()
                if store.isMonthCleaned(month.id) {
                    Label("Aufgeräumt", systemImage: "checkmark.seal.fill")
                        .font(.footnote.weight(.bold)).foregroundStyle(Theme.keep)
                }
            }
            Text("\(Format.count(all.count, "Foto", "Fotos")) · \(open.formatted()) unsortiert")
                .font(.subheadline).foregroundStyle(Theme.ink2)

            let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: cols, spacing: 4) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) {
                    Text($0).font(.caption2.weight(.bold)).foregroundStyle(Theme.ink3)
                }
                ForEach(0..<lead, id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
                ForEach(1...daysInMonth, id: \.self) { day in
                    let list = byDay[day] ?? []
                    DayCell(day: day, items: list, cleared: store.isDayCleared(list))
                        .onTapGesture {
                            if let firstItem = list.first {
                                store.cleanup = CleanupTarget(monthKey: month.id, dayKey: firstItem.dayKey)
                            }
                        }
                }
            }

            Spacer(minLength: 4)
            if let record, record.bytes > 0 {
                Text("\(Format.bytes(record.bytes)) freigegeben").font(.footnote).foregroundStyle(Theme.ink3)
            }
            Button {
                store.cleanup = CleanupTarget(monthKey: month.id)
            } label: {
                Text(open > 0 ? "\(Day.monthTitle(month.id, withYear: false)) aufräumen" : "Monat ansehen")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(20)
    }
}

struct DayCell: View {
    let day: Int
    let items: [MediaItem]
    let cleared: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Theme.card2)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let first = items.first {
                    AssetThumb(item: first, side: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text("\(day)")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(items.isEmpty ? Theme.ink3 : .white)
                    .shadow(radius: items.isEmpty ? 0 : 2)
                    .padding(3)
            }
            .overlay(alignment: .topTrailing) {
                if cleared {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.fav)
                        .shadow(radius: 1)
                        .padding(2)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(day). \(items.isEmpty ? "keine Fotos" : "\(items.count) Fotos")\(cleared ? ", aufgeräumt" : "")")
            .accessibilityAddTraits(items.isEmpty ? [] : .isButton)
    }
}

/// Titelbild eines Buches waehlen.
struct CoverPicker: View {
    let kind: BookKind
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(store.bookItems(kind).filter { !$0.isVideo }) { item in
                        AssetThumb(item: item)
                            .aspectRatio(1, contentMode: .fit)
                            .onTapGesture {
                                store.setCover(kind, item)
                                dismiss()
                            }
                    }
                }
            }
            .navigationTitle("Titelbild wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { dismiss() } }
        }
    }
}
