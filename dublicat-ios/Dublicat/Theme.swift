import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Farben der App, hell und dunkel, passend zur Web-Version.
enum Theme {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let accent = Color(uiColor: UIColor(hex: 0xE0483E))
    static let keep = Color(uiColor: UIColor(hex: 0x2F9E5B))
    static let fav = Color(uiColor: UIColor(hex: 0xF2A516))
    static let bg = dynamic(0xF6EFE3, 0x16130F)
    static let card = dynamic(0xFFFAF2, 0x221D18)
    static let card2 = dynamic(0xF1E7D6, 0x2B241D)
    static let ink = dynamic(0x2A211A, 0xF3EBE0)
    static let ink2 = dynamic(0x6D5F52, 0xB5A796)
    static let ink3 = dynamic(0xA39483, 0x7C6F61)

    /// Abstand zwischen zwei Spalten auf dem aufgeklappten iPhone Duo: liegt auf dem Falz.
    static let foldGap: CGFloat = 40
}

/// Ein Katzenkopf im Koordinatensystem des Logos (Mitte bei 0,0, Breite 29, Hoehe 30).
enum CatPath {
    static func head(cx: CGFloat, cy: CGFloat, s: CGFloat) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + x * s, y: cy + y * s) }
        var path = Path()
        path.move(to: p(-14, -2))
        path.addLine(to: p(-13.5, -17))
        path.addLine(to: p(-5, -10.5))
        path.addQuadCurve(to: p(5, -10.5), control: p(0, -12))
        path.addLine(to: p(13.5, -17))
        path.addLine(to: p(14, -2))
        path.addQuadCurve(to: p(0, 13), control: p(14.5, 12.5))
        path.addQuadCurve(to: p(-14, -2), control: p(-14.5, 12.5))
        path.closeSubpath()
        return path
    }
}

/// Das DUBLICAT-Logo: zwei versetzte Katzenkoepfe.
struct DoubleCat: View {
    var back: Color = Theme.fav
    var front: Color = Theme.accent
    var face: Color = Theme.bg
    var background: Color? = nil

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            if let background {
                let rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
                ctx.fill(Path(roundedRect: rect, cornerRadius: side * 0.24, style: .continuous), with: .color(background))
            }
            // Das Logo nutzt den Ausschnitt 6...58 des 64er-Rasters.
            let s = side / 52
            let ox = (size.width - 52 * s) / 2 - 6 * s
            let oy = (size.height - 52 * s) / 2 - 6 * s
            ctx.fill(CatPath.head(cx: ox + 25 * s, cy: oy + 28 * s, s: s), with: .color(back.opacity(0.8)))
            ctx.fill(CatPath.head(cx: ox + 37 * s, cy: oy + 37 * s, s: s), with: .color(front))
            let eyes: [CGFloat] = [-5.2, 5.2]
            for ex in eyes {
                let r = CGRect(x: ox + (37 + ex - 2) * s, y: oy + (37 - 1 - 2.6) * s, width: 4 * s, height: 5.2 * s)
                ctx.fill(Path(ellipseIn: r), with: .color(face))
            }
            var nose = Path()
            nose.move(to: CGPoint(x: ox + 35.4 * s, y: oy + 41 * s))
            nose.addLine(to: CGPoint(x: ox + 38.6 * s, y: oy + 41 * s))
            nose.addLine(to: CGPoint(x: ox + 37 * s, y: oy + 43 * s))
            nose.closeSubpath()
            ctx.fill(nose, with: .color(face))
        }
        .accessibilityHidden(true)
    }
}

/// Karte mit abgerundeten Ecken im Stil der App.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

/// Duenner Fortschrittsbalken.
struct ProgressBar: View {
    var value: Double
    var tint: Color = Theme.keep

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.card2)
                Capsule().fill(tint).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .frame(height: 6)
    }
}

enum Format {
    /// "1 Foto" / "3 Fotos" – Einzahl und Mehrzahl richtig.
    static func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n.formatted()) \(n == 1 ? one : many)"
    }
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    static func date(_ d: Date) -> String {
        d.formatted(date: .long, time: .omitted)
    }

    static func month(_ d: Date) -> String {
        d.formatted(.dateTime.month(.wide))
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n.formatted()) \(n == 1 ? one : many)"
    }
}
