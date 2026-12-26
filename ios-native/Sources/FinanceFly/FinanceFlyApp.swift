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

enum Brand {
    static let indigo = Color(red: 0.388, green: 0.400, blue: 0.945)   // #6366f1
    static let violet = Color(red: 0.310, green: 0.275, blue: 0.898)   // #4f46e5
    static let cyan = Color(red: 0.024, green: 0.714, blue: 0.831)     // #06b6d4
    static let background = Color(red: 0.957, green: 0.961, blue: 0.984)
    static let gradient = LinearGradient(colors: [indigo, violet, Color(red: 0.055, green: 0.647, blue: 0.914)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// The FinanceFly logo drawn natively (gradient tile with a rising line).
struct AppLogo: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.25, style: .continuous)
                    .fill(Brand.gradient)
                Path { p in
                    p.move(to: CGPoint(x: s * 0.28, y: s * 0.69))
                    p.addLine(to: CGPoint(x: s * 0.47, y: s * 0.44))
                    p.addLine(to: CGPoint(x: s * 0.59, y: s * 0.56))
                    p.addLine(to: CGPoint(x: s * 0.75, y: s * 0.31))
                }
                .stroke(.white, style: StrokeStyle(lineWidth: s * 0.08, lineCap: .round, lineJoin: .round))
                Circle()
                    .fill(.white)
                    .frame(width: s * 0.125, height: s * 0.125)
                    .position(x: s * 0.75, y: s * 0.31)
            }
            .frame(width: s, height: s)
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(color: Brand.indigo.opacity(0.45), radius: 14, y: 8)
    }
}
