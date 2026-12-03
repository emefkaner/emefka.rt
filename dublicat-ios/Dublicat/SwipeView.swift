import SwiftUI
import UIKit
import AVFoundation

/// Wisch-Ansicht: links = Archiv, rechts = behalten, doppelt tippen = Favorit.
struct SwipeView: View {
    let session: SwipeSession
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var index = 0
    @State private var history: [HistoryEntry] = []
    @State private var drag: CGSize = .zero
    @State private var busy = false
    @State private var burst = false
    @State private var feedback = 0

    private var wide: Bool { hSize == .regular && vSize == .regular }
    private var current: MediaItem? { index < session.queue.count ? session.queue[index] : nil }
    private var next: MediaItem? { index + 1 < session.queue.count ? session.queue[index + 1] : nil }

    var body: some View {
        VStack(spacing: 10) {
            if wide {
                HStack(alignment: .top, spacing: Theme.foldGap) {
                    deck
                    VStack(alignment: .leading, spacing: 14) {
                        header
                        progress
                        if let current { SidePanel(item: current, upNext: Array(session.queue.dropFirst(index + 1).prefix(8))) }
                        Spacer(minLength: 0)
                        if current != nil { controls }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                header
                progress
                deck
                if current != nil { controls }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.bg.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .medium), trigger: feedback)
    }

    // MARK: Teile

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 42, height: 42)
                    .background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Schließen")
            Spacer()
            Text(session.title).font(.headline).lineLimit(1)
            Spacer()
            Text(current != nil ? "\(index + 1)/\(session.queue.count)" : "")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Theme.ink2)
                .frame(minWidth: 42, alignment: .trailing)
        }
    }

    private var progress: some View {
        ProgressBar(value: Double(index) / Double(max(session.queue.count, 1)))
    }

    private var deck: some View {
        ZStack {
            if let current {
                if let next {
                    MediaCard(item: next, playing: false)
                        .scaleEffect(0.94)
                        .offset(y: 14)
                        .opacity(0.75)
                        .allowsHitTesting(false)
                }
                MediaCard(item: current, playing: true)
                    .id(current.id)
                    .overlay(alignment: .topLeading) { stamp("Behalten", Color.green, -12).opacity(Double(max(0, drag.width) / 100)) }
                    .overlay(alignment: .topTrailing) { stamp("Archiv", Color.red, 12).opacity(Double(max(0, -drag.width) / 100)) }
                    .offset(x: drag.width, y: drag.height * 0.35)
                    .rotationEffect(.degrees(Double(drag.width / 18)))
                    .gesture(dragGesture)
                    .onTapGesture(count: 2) { favorite() }
                    .accessibilityAction(named: "Behalten") { act(.keep) }
                    .accessibilityAction(named: "Archivieren") { act(.archive) }
                    .accessibilityAction(named: "Favorit") { favorite() }
                if burst {
                    Image(systemName: "star.fill")
                        .font(.system(size: 110))
                        .foregroundStyle(Theme.fav)
                        .shadow(radius: 12)
                        .transition(.scale.combined(with: .opacity))
                }
            } else {
                summary
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stamp(_ text: String, _ color: Color, _ angle: Double) -> some View {
        Text(text.uppercased())
            .font(.system(size: 26, weight: .black))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(color, lineWidth: 4))
            .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            .rotationEffect(.degrees(angle))
            .padding(24)
    }

    private var controls: some View {
        HStack(spacing: 18) {
            RoundButton(symbol: "arrow.uturn.backward", tint: Theme.ink2) { undo() }
                .disabled(history.isEmpty)
                .opacity(history.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Rückgängig")
            RoundButton(symbol: "xmark", tint: Theme.accent, large: true) { act(.archive) }
                .accessibilityLabel("Archivieren")
            RoundButton(symbol: "checkmark", tint: Theme.keep, large: true) { act(.keep) }
                .accessibilityLabel("Behalten")
            RoundButton(symbol: "star.fill", tint: Theme.fav) { favorite() }
                .accessibilityLabel("Favorit")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var summary: some View {
        let done = session.queue.prefix(index)
        let kept = done.filter { store.decisions[$0.id]?.verdict == .keep }.count
        let archived = done.filter { store.decisions[$0.id]?.verdict == .archive }
        let favs = done.filter { store.decisions[$0.id]?.favorite == true }.count
        let bytes = archived.reduce(Int64(0)) { $0 + store.size($1) }
        return VStack(spacing: 14) {
            Text(archived.isEmpty ? "🎉" : "🧺").font(.system(size: 60))
            Text("Geschafft!").font(.system(size: 30, weight: .heavy, design: .rounded))
            Text("„\(session.title)“ ist durchsortiert.").foregroundStyle(Theme.ink2)
            HStack(spacing: 8) {
                counter(kept, "behalten")
                counter(archived.count, "archiviert")
                counter(favs, "Favoriten")
            }
            if !archived.isEmpty {
                Text("\(Format.bytes(bytes)) können freigegeben werden.").foregroundStyle(Theme.ink2)
                Button {
                    store.tab = .archive
                    dismiss()
                } label: { Text("Zum Archiv").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            Button { dismiss() } label: { Text("Zur Übersicht").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .controlSize(.large)
            if !history.isEmpty {
                Button("Letzte Entscheidung zurücknehmen") { undo() }
            }
        }
        .frame(maxWidth: 380)
        .padding()
    }

    private func counter(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.title2.weight(.heavy))
            Text(label).font(.footnote).foregroundStyle(Theme.ink2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .card()
    }

    // MARK: Gesten und Aktionen

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { v in if !busy { drag = v.translation } }
            .onEnded { v in
                guard !busy else { return }
                let dx = v.translation.width
                let fling = v.predictedEndTranslation.width
                if abs(dx) > 110 || abs(fling) > 320 {
                    act(dx + fling * 0.2 > 0 ? .keep : .archive)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }
                }
            }
    }

    private func favorite() {
        guard current != nil, !busy else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { burst = true }
        act(.keep, favorite: true)
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation { burst = false }
        }
    }

    private func act(_ verdict: Verdict, favorite fav: Bool = false) {
        guard let item = current, !busy else { return }
        busy = true
        history.append(store.decide(item, verdict, favorite: fav))
        feedback += 1
        let dir: CGFloat = verdict == .archive ? -1 : 1
        withAnimation(.easeIn(duration: 0.24)) {
            drag = CGSize(width: dir * 900, height: drag.height + 80)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            drag = .zero
            index += 1
            busy = false
        }
    }

    private func undo() {
        guard !busy, let last = history.popLast() else { return }
        store.undo(last)
        index = max(0, index - 1)
        drag = .zero
    }
}

/// Eine Karte mit Foto oder Video.
struct MediaCard: View {
    let item: MediaItem
    let playing: Bool
    @Environment(AppStore.self) private var store
    @State private var image: UIImage?
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var muted = true

    var body: some View {
        Color.black
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: 30).opacity(0.5)
                }
            }
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .overlay {
                if let player { PlayerView(player: player) }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 120)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if store.decisions[item.id]?.favorite == true {
                            Image(systemName: "star.fill").foregroundStyle(Theme.fav)
                        }
                        Text(Format.date(item.date)).font(.headline)
                    }
                    Text(meta).font(.caption).opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .overlay(alignment: .topTrailing) {
                if let player {
                    Button {
                        muted.toggle()
                        player.isMuted = muted
                    } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.35), in: Circle())
                    }
                    .accessibilityLabel(muted ? "Ton an" : "Ton aus")
                    .padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
            .contentShape(Rectangle())
            .task(id: item.id) {
                image = await store.fullImage(item.id, side: 1800)
                if item.isVideo && playing, let template = await store.playerItem(item.id) {
                    let q = AVQueuePlayer()
                    q.isMuted = true
                    looper = AVPlayerLooper(player: q, templateItem: template)
                    player = q
                    q.play()
                }
            }
            .onDisappear {
                player?.pause()
                player = nil
                looper = nil
            }
    }

    private var meta: String {
        var parts: [String] = []
        if item.isVideo {
            let s = Int(item.duration.rounded())
            parts.append("Video · \(s / 60):\(String(format: "%02d", s % 60))")
        }
        let size = store.size(item)
        if size > 0 { parts.append(Format.bytes(size)) }
        parts.append("\(item.width)×\(item.height)")
        return parts.joined(separator: " · ")
    }
}

/// Rechte Spalte der Wisch-Ansicht auf dem aufgeklappten iPhone Duo.
struct SidePanel: View {
    let item: MediaItem
    let upNext: [MediaItem]
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.date(item.date)).font(.system(size: 26, weight: .heavy, design: .rounded))
                Text([item.isVideo ? "Video" : nil,
                      store.size(item) > 0 ? Format.bytes(store.size(item)) : nil,
                      "\(item.width)×\(item.height)"].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(Theme.ink2)
            }
            if !upNext.isEmpty {
                Text("Als Nächstes").font(.footnote).foregroundStyle(Theme.ink3)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(upNext) { i in
                        AssetThumb(item: i, side: 100)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }
}
