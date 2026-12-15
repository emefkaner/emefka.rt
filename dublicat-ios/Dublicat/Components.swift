import SwiftUI
import AVFoundation
import UIKit

/// Quadratische Vorschau eines Mediums, laedt das Bild nach.
struct AssetThumb: View {
    let item: MediaItem
    var side: CGFloat = 120
    @Environment(AppStore.self) private var store
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(Theme.card2)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo {
                    Image(systemName: "play.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .clipped()
            .task(id: item.id) {
                image = await store.thumbnail(item.id, pixels: side * displayScale)
            }
    }
}

/// Videowiedergabe ohne Bedienelemente, damit Wischgesten frei bleiben.
final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.backgroundColor = .clear
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ v: PlayerUIView, context: Context) {
        v.playerLayer.player = player
    }
}

/// Runder Knopf der Wisch-Ansicht.
struct RoundButton: View {
    let symbol: String
    let tint: Color
    var large = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: large ? 28 : 21, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: large ? 70 : 52, height: large ? 70 : 52)
                .background(Theme.card, in: Circle())
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }
}

/// Kurzer Hinweis am unteren Rand.
struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Theme.ink, in: Capsule())
            .shadow(radius: 8)
    }
}

/// Fortschrittsring fuer das Tagesziel.
struct GoalRing: View {
    let value: Int
    let goal: Int

    var body: some View {
        let p = min(1, Double(value) / Double(max(goal, 1)))
        ZStack {
            Circle().stroke(Theme.card2, lineWidth: 4)
            Circle()
                .trim(from: 0, to: p)
                .stroke(p >= 1 ? Theme.keep : Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(value > 999 ? "1k+" : "\(value)")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(Theme.ink)
        }
        .frame(width: 34, height: 34)
        .accessibilityLabel("Heute \(value) von \(goal)")
    }
}

/// Raster aus Vorschaubildern mit Auswahl.
struct SelectableGrid: View {
    let items: [MediaItem]
    @Binding var selection: Set<String>
    var showStars = false
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: hSize == .regular ? 4 : 3)
        LazyVGrid(columns: cols, spacing: 3) {
            ForEach(items) { item in
                let selected = selection.contains(item.id)
                AssetThumb(item: item)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if selected {
                            Rectangle().strokeBorder(Theme.accent, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Theme.accent)
                                .padding(5)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if showStars, store.decisions[item.id]?.favorite == true {
                            Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.fav).shadow(radius: 2).padding(5)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selected { selection.remove(item.id) } else { selection.insert(item.id) }
                    }
                    .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
