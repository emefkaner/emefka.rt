import SwiftUI

/// Einen Monat aufraeumen: die Fotos eines Tages liegen im Bogen,
/// nach rechts wischen legt beiseite, nach links behaelt. Schuetteln macht rueckgaengig.
struct CleanupView: View {
    let target: CleanupTarget
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var piles: [String: [Pile]] = [:]
    @State private var loading = true
    @State private var dayIndex = 0
    @State private var sort: CleanupSort = .date
    @State private var history: [UndoStep] = []
    @State private var drag: CGSize = .zero
    @State private var busy = false
    @State private var openStack: Pile?
    @State private var feedback = 0
    @State private var deleting = false

    private var wide: Bool { hSize == .regular && vSize == .regular }
    private var days: [DayGroup] { store.days(target.monthKey) }

    private func remaining(_ day: DayGroup) -> [Pile] {
        let list = (piles[day.id] ?? []).filter { p in p.items.contains { store.isUnsorted($0) } }
        return store.sortPiles(list, by: sort)
    }

    var body: some View {
        @Bindable var store = store
        let days = self.days
        let day = dayIndex < days.count ? days[dayIndex] : nil
        let rest = day.map(remaining) ?? []
        let aside = store.setAsideIn(target.monthKey)
        let asideBytes = aside.reduce(Int64(0)) { $0 + store.size($1) }
        let allDone = store.unsortedCount(store.monthItems(target.monthKey)) == 0

        VStack(spacing: 10) {
            header(aside: aside.count)
            dayStrip(days)
            if wide {
                HStack(alignment: .top, spacing: Theme.foldGap) {
                    arcArea(day: day, rest: rest, allDone: allDone, aside: aside.count, bytes: asideBytes)
                    VStack(spacing: 16) {
                        if let day { dayInfo(day, rest: rest) }
                        Spacer()
                        controls(rest: rest)
                        deleteBar(aside: aside.count, bytes: asideBytes, allDone: allDone)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                arcArea(day: day, rest: rest, allDone: allDone, aside: aside.count, bytes: asideBytes)
                if !rest.isEmpty { controls(rest: rest) }
                deleteBar(aside: aside.count, bytes: asideBytes, allDone: allDone)
            }
        }
        .padding(16)
        .background(Theme.bg.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .medium), trigger: feedback)
        .onShake { undo() }
        .task { await loadPiles() }
        .sheet(item: $openStack) { pile in
            StackSheet(pile: pile) { steps in history.append(contentsOf: steps) }
        }
        .sheet(item: $store.stamp, onDismiss: { dismiss() }) { StampView(info: $0) }
    }

    // MARK: Laden

    private func loadPiles() async {
        var result: [String: [Pile]] = [:]
        for d in days { result[d.id] = await store.piles(for: d.items) }
        piles = result
        if let start = target.dayKey, let i = days.firstIndex(where: { $0.id == start }) {
            dayIndex = i
        } else {
            dayIndex = days.firstIndex { !remaining($0).isEmpty } ?? 0
        }
        loading = false
    }

    // MARK: Teile

    private func header(aside: Int) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(Theme.ink)
                    .frame(width: 42, height: 42).background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Schließen")
            Spacer()
            VStack(spacing: 0) {
                Text(Day.monthTitle(target.monthKey)).font(.headline)
                Text("\(aside) beiseitegelegt").font(.caption).foregroundStyle(Theme.ink2)
            }
            Spacer()
            Menu {
                Picker("Sortieren", selection: $sort) {
                    ForEach(CleanupSort.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down").font(.headline).foregroundStyle(Theme.ink)
                    .frame(width: 42, height: 42).background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Sortieren nach \(sort.rawValue)")
        }
    }

    private func dayStrip(_ days: [DayGroup]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                        let cleared = store.isDayCleared(d.items)
                        Button { dayIndex = i } label: {
                            VStack(spacing: 2) {
                                Text(d.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption2)
                                Text(d.date.formatted(.dateTime.day())).font(.headline)
                                Image(systemName: cleared ? "star.fill" : "circle.fill")
                                    .font(.system(size: cleared ? 9 : 4))
                                    .foregroundStyle(cleared ? Theme.fav : Theme.ink3)
                            }
                            .frame(width: 44, height: 62)
                            .foregroundStyle(i == dayIndex ? .white : Theme.ink)
                            .background(i == dayIndex ? Theme.accent : Theme.card,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .id(i)
                        .accessibilityLabel("\(Format.date(d.date))\(cleared ? ", aufgeräumt" : "")")
                    }
                }
            }
            .onChange(of: dayIndex) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
        }
    }

    @ViewBuilder
    private func arcArea(day: DayGroup?, rest: [Pile], allDone: Bool, aside: Int, bytes: Int64) -> some View {
        ZStack {
            if loading {
                ProgressView("Ähnliche Fotos werden gestapelt…")
            } else if let day, !rest.isEmpty {
                arc(rest)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        Text(Format.date(day.date))
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Theme.card, in: Capsule())
                    }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: allDone ? "checkmark.seal.fill" : "star.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(allDone ? Theme.keep : Theme.fav)
                    Text(allDone ? "Monat durchgesehen" : "Tag geschafft")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                    if allDone {
                        Text(aside > 0
                             ? "\(aside) Fotos liegen beiseite (\(Format.bytes(bytes))). Tippe auf „Löschen“, um Platz zu schaffen."
                             : "Du hast alles behalten.")
                            .multilineTextAlignment(.center).foregroundStyle(Theme.ink2)
                    } else if let next = days.indices.first(where: { !remaining(days[$0]).isEmpty }) {
                        Button("Weiter mit \(Format.date(days[next].date))") { dayIndex = next }
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Bis zu fuenf Stapel im Bogen; vorne liegt der aktuelle.
    private func arc(_ rest: [Pile]) -> some View {
        let shown = Array(rest.prefix(5))
        return GeometryReader { g in
            let cardW = min(g.size.width * 0.62, 340)
            let cardH = min(g.size.height * 0.78, cardW * 1.4)
            ZStack {
                ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { i, pile in
                    let side: Double = i == 0 ? 0 : (i % 2 == 1 ? 1 : -1)
                    let step = Double((i + 1) / 2)
                    let isFront = i == 0
                    PileCard(pile: pile, isFront: isFront)
                        .frame(width: cardW, height: cardH)
                        .scaleEffect(isFront ? 1 : 0.86 - 0.04 * step)
                        .rotationEffect(.degrees(side * step * 9), anchor: .bottom)
                        .offset(x: side * step * cardW * 0.34, y: step * 22)
                        .opacity(isFront ? 1 : 0.9)
                        .overlay(alignment: .topLeading) {
                            if isFront { stamp("Behalten", Theme.keep, -12).opacity(Double(max(0, -drag.width) / 100)) }
                        }
                        .overlay(alignment: .topTrailing) {
                            if isFront { stamp("Weg", Theme.accent, 12).opacity(Double(max(0, drag.width) / 100)) }
                        }
                        .offset(isFront ? CGSize(width: drag.width, height: drag.height * 0.3) : .zero)
                        .rotationEffect(.degrees(isFront ? Double(drag.width / 20) : 0))
                        .zIndex(Double(10 - i))
                        .allowsHitTesting(isFront)
                        .gesture(isFront ? dragGesture(pile) : nil)
                        .onTapGesture {
                            if pile.isStack {
                                openStack = pile
                            } else {
                                store.viewer = ViewerTarget(items: [pile.best], start: 0)
                            }
                        }
                        .accessibilityAction(named: "Beiseitelegen") { act(pile, aside: true) }
                        .accessibilityAction(named: "Behalten") { act(pile, aside: false) }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .offset(y: -24)
        }
    }

    private func stamp(_ text: String, _ color: Color, _ angle: Double) -> some View {
        Text(text.uppercased())
            .font(.system(size: 24, weight: .black))
            .foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, lineWidth: 4))
            .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
            .rotationEffect(.degrees(angle))
            .padding(18)
    }

    private func dayInfo(_ day: DayGroup, rest: [Pile]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Format.date(day.date)).font(.system(size: 26, weight: .heavy, design: .rounded))
            Text("\(Format.count(day.items.count, "Foto", "Fotos")) · \(rest.count) Stapel offen").foregroundStyle(Theme.ink2)
            Text("Nach rechts wischen legt beiseite, nach links behält. Schütteln macht den letzten Schritt rückgängig.")
                .font(.footnote).foregroundStyle(Theme.ink3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controls(rest: [Pile]) -> some View {
        HStack(spacing: 18) {
            RoundButton(symbol: "arrow.uturn.backward", tint: Theme.ink2) { undo() }
                .disabled(history.isEmpty).opacity(history.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Rückgängig")
            RoundButton(symbol: "heart.fill", tint: Theme.keep, large: true) {
                if let p = rest.first { act(p, aside: false) }
            }
            .accessibilityLabel("Behalten")
            RoundButton(symbol: "arrow.right", tint: Theme.accent, large: true) {
                if let p = rest.first { act(p, aside: true) }
            }
            .accessibilityLabel("Beiseitelegen")
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func deleteBar(aside: Int, bytes: Int64, allDone: Bool) -> some View {
        if aside > 0 || allDone {
            Button {
                deleting = true
                Task {
                    await store.finishMonth(target.monthKey)
                    deleting = false
                }
            } label: {
                Label(aside > 0 ? "Löschen · \(Format.count(aside, "Foto", "Fotos")) · \(Format.bytes(bytes))" : "Monat abschließen",
                      systemImage: aside > 0 ? "trash" : "checkmark.seal")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(aside > 0 ? Theme.accent : Theme.keep)
            .controlSize(.large)
            .disabled(deleting)
        }
    }

    // MARK: Aktionen

    private func dragGesture(_ pile: Pile) -> some Gesture {
        DragGesture()
            .onChanged { v in if !busy { drag = v.translation } }
            .onEnded { v in
                guard !busy else { return }
                let dx = v.translation.width + v.predictedEndTranslation.width * 0.2
                if abs(v.translation.width) > 100 || abs(v.predictedEndTranslation.width) > 320 {
                    act(pile, aside: dx > 0)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }
                }
            }
    }

    private func act(_ pile: Pile, aside: Bool) {
        guard !busy else { return }
        busy = true
        feedback += 1
        withAnimation(.easeIn(duration: 0.22)) {
            drag = CGSize(width: aside ? 900 : -900, height: drag.height + 60)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            history.append(aside ? store.setAside(pile) : store.keep(pile))
            drag = .zero
            busy = false
            advanceIfDayDone()
        }
    }

    private func advanceIfDayDone() {
        let days = self.days
        guard dayIndex < days.count, remaining(days[dayIndex]).isEmpty else { return }
        if let next = days.indices.first(where: { $0 > dayIndex && !remaining(days[$0]).isEmpty }) {
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation { dayIndex = next }
            }
        }
    }

    private func undo() {
        guard !busy, let step = history.popLast() else { return }
        store.undo(step)
        feedback += 1
        if let id = step.previous.keys.first, let i = days.firstIndex(where: { $0.items.contains { $0.id == id } }) {
            dayIndex = i
        }
        store.toast = "Rückgängig gemacht"
    }
}

/// Karte eines Stapels mit Schildern fuer Art und Anzahl.
struct PileCard: View {
    let pile: Pile
    let isFront: Bool
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            if pile.isStack {
                // Angedeutete Fotos darunter
                ForEach(1..<min(pile.items.count, 3), id: \.self) { k in
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Theme.card2)
                        .rotationEffect(.degrees(Double(k) * 3.5))
                        .offset(x: CGFloat(k) * 5, y: CGFloat(k) * -4)
                        .shadow(color: .black.opacity(0.1), radius: 4)
                }
            }
            MediaCard(item: pile.best, playing: isFront, showMeta: false, cornerRadius: 22)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
        }
        .overlay(alignment: .topLeading) {
            if let tag = MediaLabel.tag(pile.best) {
                Text(tag).font(.caption.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(10)
            }
        }
        .overlay(alignment: .topTrailing) {
            if pile.isStack {
                Label("\(pile.items.count)", systemImage: "square.stack.fill")
                    .font(.caption.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.accent, in: Capsule())
                    .padding(10)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            let size = store.pileSize(pile)
            if size > 0 {
                Text(Format.bytes(size)).font(.caption2.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pile.isStack
                            ? "Stapel mit \(pile.items.count) ähnlichen Fotos, \(Format.date(pile.best.date))"
                            : "\(MediaLabel.tag(pile.best) ?? "Foto"), \(Format.date(pile.best.date))")
    }
}

/// Einen Stapel oeffnen und selbst waehlen, was bleibt.
struct StackSheet: View {
    let pile: Pile
    let onDone: ([UndoStep]) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choice: [String: Verdict] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Das beste Foto liegt vorn. Tippe Fotos an, um zwischen Behalten und Weg zu wechseln.")
                    .font(.footnote).foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(pile.items) { item in
                        let v = choice[item.id] ?? .keep
                        let color = v == .keep ? Theme.keep : Theme.accent
                        AssetThumb(item: item, side: 400)
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .opacity(v == .archive ? 0.5 : 1)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color, lineWidth: 4))
                            .overlay(alignment: .topLeading) {
                                Text(item.id == pile.best.id ? "Bestes" : (v == .keep ? "Behalten" : "Weg"))
                                    .font(.caption.weight(.heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(color, in: Capsule()).padding(8)
                            }
                            .onTapGesture { choice[item.id] = v == .keep ? .archive : .keep }
                            .accessibilityLabel("\(Format.date(item.date)), \(v == .keep ? "behalten" : "weg")")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding()
            }
            .navigationTitle("Stapel · \(pile.items.count) Fotos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        let steps = pile.items.map { store.decide($0, choice[$0.id] ?? .keep) }
                        onDone(steps)
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            choice = Dictionary(uniqueKeysWithValues: pile.items.map { ($0.id, $0.id == pile.best.id ? Verdict.keep : .archive) })
        }
    }
}
