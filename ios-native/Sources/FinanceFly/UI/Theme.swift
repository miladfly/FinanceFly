import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: alpha))
    }

    /// "#3b4a78" from the server
    init(web: String?) {
        let s = (web ?? "").replacingOccurrences(of: "#", with: "")
        if s.count == 6, let v = UInt32(s, radix: 16) { self.init(hex: v) } else { self.init(hex: 0x4E576F) }
    }
}

/// Navy and peach, the same tokens as the website (light and dark).
enum Theme {
    static func adaptive(_ light: UInt32, _ dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { t in
            t.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light)
        })
    }

    static let navy = Color(hex: 0x2D3652)
    static let hero = adaptive(0x2D3652, 0x242B45)
    static let peach = Color(hex: 0xF5C3A0)
    static let peachStrong = Color(hex: 0xEE9A6A)
    static let bg = adaptive(0xF4F5FA, 0x10131E)
    static let surface = adaptive(0xFFFFFF, 0x191D2C)
    static let surface2 = adaptive(0xF6F7FA, 0x1F2437)
    static let border = adaptive(0xE5E8F0, 0x282E45)
    static let ink = adaptive(0x1F2740, 0xE9EBF4)
    static let muted = adaptive(0x656F88, 0x8B93AD)
    /// text and icon tint
    static let accent = adaptive(0x3B4A78, 0xAEBCF0)
    /// filled buttons: navy by day, peach at night
    static let fill = adaptive(0x3B4A78, 0xF5C3A0)
    static let onFill = adaptive(0xFFFFFF, 0x2D3652)
    static let green = adaptive(0x11804F, 0x5FD39B)
    static let red = adaptive(0xC0341D, 0xFF8A75)
    static let amber = adaptive(0x935600, 0xF3B74D)
    static let blue = adaptive(0x2F63AD, 0x86B6EE)
    static let violet = adaptive(0x3B4A78, 0xAEBCF0)
    static let seriesIn = adaptive(0x4A66B5, 0x6C86D6)
    static let seriesOut = adaptive(0xD2743C, 0xD9804E)
}

extension Tone {
    var color: Color {
        switch self {
        case .green: return Theme.green
        case .blue: return Theme.blue
        case .gray: return Theme.muted
        case .red: return Theme.red
        case .amber: return Theme.amber
        case .violet: return Theme.violet
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// The FinanceFly mark: a peach tile with a navy "F" and a dot (favicon.svg on a 64-unit grid).
struct AppLogo: View {
    var body: some View {
        ZStack {
            LogoTile().fill(Theme.peach)
            LogoGlyph().fill(Theme.navy)
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight) // a drawing: never mirrored
    }
}

/// rounded square, 15/64 corner
private struct LogoTile: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height)
        return Path(roundedRect: CGRect(x: r.minX, y: r.minY, width: s, height: s), cornerRadius: s * 15 / 64, style: .continuous)
    }
}

/// the strokes of the "F" (stem with a rising top arm, and the middle arm), plus the dot
private struct LogoGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let u = min(r.width, r.height) / 64
        var f = Path()
        f.move(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 46 * u))
        f.addLine(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 20.5 * u))
        f.addLine(to: CGPoint(x: r.minX + 42 * u, y: r.minY + 15.5 * u))
        f.move(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 33.5 * u))
        f.addLine(to: CGPoint(x: r.minX + 34 * u, y: r.minY + 30.5 * u))
        var p = f.strokedPath(StrokeStyle(lineWidth: 7 * u, lineCap: .round, lineJoin: .round))
        p.addEllipse(in: CGRect(x: r.minX + 38.5 * u, y: r.minY + 39.5 * u, width: 9 * u, height: 9 * u))
        return p
    }
}
