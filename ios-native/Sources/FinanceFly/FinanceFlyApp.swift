import SwiftUI

@main
struct FinanceFlyApp: App {
    init() {
        AppFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(AppFont.font(.body))
                .tint(Brand.accent)
        }
    }
}

/// Shows the server-address screen until a server is saved, then the app (behind the Face ID lock).
struct RootView: View {
    @AppStorage("serverURL") private var serverURL: String = ""
    @AppStorage("lastServerURL") private var lastServerURL: String = ""
    @StateObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if !serverURL.isEmpty, let url = URL(string: serverURL) {
                BrowserView(url: url, onChangeServer: {
                    lastServerURL = serverURL
                    serverURL = ""
                })
                .id(serverURL)
            } else {
                ServerSetupView(initial: lastServerURL) { newURL in
                    serverURL = newURL
                }
            }

            if lock.enabled && scenePhase != .active && !lock.locked {
                PrivacyCover().transition(.opacity)
            }
            if lock.locked {
                LockView(lock: lock)
                    .transition(.opacity.combined(with: .scale(scale: 1.05)))
                    .zIndex(10)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: lock.didEnterBackground()
            case .active: lock.didBecomeActive()
            default: break
            }
        }
    }
}

/// The same identity as the website: a deep money-green band, lime for "here / done", coral only for trouble.
enum Brand {
    /// the band behind the status bar, the logo tile, filled buttons by day
    static let green = Color(red: 0.0, green: 0.275, blue: 0.235)             // #00463c
    /// the band in the dark theme
    static let bandNight = Color(red: 0.043, green: 0.188, blue: 0.161)       // #0b3029
    /// the page ground in the dark theme
    static let night = Color(red: 0.039, green: 0.078, blue: 0.071)           // #0a1412
    static let lime = Color(red: 0.902, green: 0.961, blue: 0.784)            // #e6f5c8
    static let coral = Color(red: 1.0, green: 0.435, blue: 0.349)             // #ff6f59
    /// coral light enough to read on the green band
    static let coralOnBand = Color(red: 1.0, green: 0.706, blue: 0.651)       // #ffb4a6
    static let background = Color.white
    /// text and icon tint: green by day, mint at night
    static let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.576, green: 0.859, blue: 0.718, alpha: 1)            // #93dbb7
        : UIColor(red: 0.0, green: 0.275, blue: 0.235, alpha: 1) })
    /// filled controls: green by day, lime at night ...
    static let fill = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.839, green: 0.937, blue: 0.706, alpha: 1)            // #d6efb4
        : UIColor(red: 0.0, green: 0.275, blue: 0.235, alpha: 1) })
    /// ... with this ink on top of them
    static let onFill = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.024, green: 0.169, blue: 0.145, alpha: 1)            // #062b25
        : UIColor.white })
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// The FinanceFly mark drawn natively: a green tile with a lime "F" and a dot (as favicon.svg, on a 64-unit grid).
/// Drawn with Shapes, which right-to-left layout never mirrors.
struct AppLogo: View {
    var body: some View {
        ZStack {
            LogoTile().fill(Brand.green)
            LogoGlyph().fill(Brand.lime)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// rounded square, 15/64 corner
private struct LogoTile: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height)
        return Path(roundedRect: CGRect(x: r.minX, y: r.minY, width: s, height: s), cornerRadius: s * 15 / 64, style: .continuous)
    }
}

/// the strokes of the "F" (stem with a rising top arm, and the middle arm)
private struct LogoF: Shape {
    func path(in r: CGRect) -> Path {
        let u = min(r.width, r.height) / 64
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 46 * u))
        p.addLine(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 20.5 * u))
        p.addLine(to: CGPoint(x: r.minX + 42 * u, y: r.minY + 15.5 * u))
        p.move(to: CGPoint(x: r.minX + 22 * u, y: r.minY + 33.5 * u))
        p.addLine(to: CGPoint(x: r.minX + 34 * u, y: r.minY + 30.5 * u))
        return p
    }
}

/// the "F" outlined at its 7-unit width, plus the dot, as one fillable shape
private struct LogoGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let u = min(r.width, r.height) / 64
        var p = LogoF().path(in: r).strokedPath(StrokeStyle(lineWidth: 7 * u, lineCap: .round, lineJoin: .round))
        p.addEllipse(in: CGRect(x: r.minX + 38.5 * u, y: r.minY + 39.5 * u, width: 9 * u, height: 9 * u))
        return p
    }
}
