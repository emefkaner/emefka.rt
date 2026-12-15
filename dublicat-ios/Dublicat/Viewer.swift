import SwiftUI
import UIKit
import AVFoundation

/// Ein Foto oder Video, bildschirmfuellend; Videos laufen mit Ton.
struct MediaCard: View {
    let item: MediaItem
    var playing = true
    var showMeta = true
    var cornerRadius: CGFloat = 26
    @Environment(AppStore.self) private var store
    @State private var image: UIImage?
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var muted = false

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
                if showMeta {
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showMeta {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Format.date(item.date)).font(.headline)
                        Text(MediaLabel.meta(item, size: store.size(item))).font(.caption).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                }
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
                    .padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: item.id) {
                image = await store.fullImage(item.id, side: 1800)
                if item.isVideo && playing, let template = await store.playerItem(item.id) {
                    let q = AVQueuePlayer()
                    q.isMuted = muted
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
}

enum MediaLabel {
    /// Kurzes Schild fuer Screenshots, Bildschirmaufnahmen, Serien und Videos.
    static func tag(_ item: MediaItem) -> String? {
        if item.isScreenRecording { return "Bildschirmaufnahme" }
        if item.isScreenshot { return "Screenshot" }
        if item.isBurst { return "Serie" }
        if item.isVideo { return duration(item.duration) }
        return nil
    }

    static func duration(_ d: TimeInterval) -> String {
        let s = Int(d.rounded())
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    static func meta(_ item: MediaItem, size: Int64) -> String {
        var parts: [String] = []
        if let tag = tag(item) { parts.append(item.isVideo && !item.isScreenRecording ? "Video \(tag)" : tag) }
        if size > 0 { parts.append(Format.bytes(size)) }
        parts.append("\(item.width)×\(item.height)")
        return parts.joined(separator: " · ")
    }
}

/// Vollbild zum Durchblaettern (An diesem Tag, Fotobuecher).
struct PhotoViewer: View {
    let target: ViewerTarget
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(target.items.enumerated()), id: \.element.id) { i, item in
                    MediaCard(item: item, playing: i == index, cornerRadius: 0)
                        .tag(i)
                        .ignoresSafeArea()
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                        .frame(width: 42, height: 42).background(.black.opacity(0.4), in: Circle())
                }
                .accessibilityLabel("Schließen")
                Spacer()
                if index < target.items.count {
                    let item = target.items[index]
                    let fav = store.decisions[item.id]?.favorite ?? item.isFavorite
                    Button { store.toggleFavorite(item) } label: {
                        Image(systemName: fav ? "heart.fill" : "heart").font(.headline)
                            .foregroundStyle(fav ? Theme.accent : .white)
                            .frame(width: 42, height: 42).background(.black.opacity(0.4), in: Circle())
                    }
                    .accessibilityLabel(fav ? "Kein Favorit mehr" : "Favorit")
                }
            }
            .padding()
        }
        .onAppear { index = target.start }
    }
}

// MARK: Schuetteln zum Rueckgaengigmachen

extension Notification.Name {
    static let deviceDidShake = Notification.Name("DublicatDeviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

extension View {
    func onShake(perform action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in action() }
    }
}
