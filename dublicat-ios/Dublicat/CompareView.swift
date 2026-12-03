import SwiftUI

/// Aehnliche Fotos nebeneinander: antippen wechselt zwischen Behalten und Archiv.
struct CompareView: View {
    let set: CompareSet
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var groupIndex = 0
    @State private var choice: [String: Verdict] = [:]

    private var wide: Bool { hSize == .regular && vSize == .regular }
    private var group: [MediaItem]? { groupIndex < set.groups.count ? set.groups[groupIndex] : nil }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(Theme.ink)
                        .frame(width: 42, height: 42).background(Theme.card, in: Circle())
                }
                .accessibilityLabel("Schließen")
                Spacer()
                Text("Ähnliche Fotos").font(.headline)
                Spacer()
                Text("\(min(groupIndex + 1, set.groups.count))/\(set.groups.count)")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(Theme.ink2)
                    .frame(minWidth: 42, alignment: .trailing)
            }
            Text("Tippe ein Foto an, um zwischen Behalten und Archiv zu wechseln. Vorausgewählt ist die größte Datei.")
                .font(.footnote).foregroundStyle(Theme.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let group {
                ScrollView {
                    if wide {
                        // Auf dem aufgeklappten Duo: je zwei Bilder links und rechts vom Falz.
                        HStack(alignment: .top, spacing: Theme.foldGap) {
                            grid(Array(group.enumerated().filter { ($0.offset / 2) % 2 == 0 }.map(\.element)))
                            grid(Array(group.enumerated().filter { ($0.offset / 2) % 2 == 1 }.map(\.element)))
                        }
                    } else {
                        grid(group)
                    }
                }
                HStack(spacing: 10) {
                    Button { advance() } label: { Text("Überspringen").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).controlSize(.large)
                    Button { apply(group) } label: { Text("Übernehmen").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
        }
        .padding(16)
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { preset() }
        .onChange(of: groupIndex) { _, _ in preset() }
    }

    private func grid(_ items: [MediaItem]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(items) { item in
                let v = choice[item.id] ?? .keep
                let color = v == .keep ? Theme.keep : Theme.accent
                AssetThumb(item: item, side: 400)
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .opacity(v == .archive ? 0.5 : 1)
                    .overlay(alignment: .topLeading) {
                        Text(v == .keep ? "Behalten" : "Archiv")
                            .font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(color, in: Capsule())
                            .padding(8)
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text([store.size(item) > 0 ? Format.bytes(store.size(item)) : nil, "\(item.width)×\(item.height)"]
                                .compactMap { $0 }.joined(separator: " · "))
                            Text(item.date.formatted(date: .abbreviated, time: .standard))
                        }
                        .font(.caption2).foregroundStyle(.white).shadow(radius: 2)
                        .padding(8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(color, lineWidth: 4))
                    .contentShape(Rectangle())
                    .onTapGesture { choice[item.id] = v == .keep ? .archive : .keep }
                    .accessibilityLabel("\(Format.date(item.date)), \(v == .keep ? "behalten" : "Archiv")")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func preset() {
        guard let group else { return }
        choice = Dictionary(uniqueKeysWithValues: group.enumerated().map { ($0.element.id, $0.offset == 0 ? Verdict.keep : .archive) })
    }

    private func apply(_ group: [MediaItem]) {
        for item in group where store.isUnsorted(item) {
            store.decide(item, choice[item.id] ?? .keep)
        }
        advance()
    }

    private func advance() {
        if groupIndex + 1 >= set.groups.count {
            store.toast = "Alle Gruppen durchgesehen ✓"
            dismiss()
        } else {
            groupIndex += 1
        }
    }
}
