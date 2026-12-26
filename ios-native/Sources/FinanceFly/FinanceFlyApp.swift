import SwiftUI

@main
struct FinanceFlyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Shows the server-address screen until a server is saved, then the FinanceFly web app.
struct RootView: View {
    @AppStorage("serverURL") private var serverURL: String = ""
    @AppStorage("lastServerURL") private var lastServerURL: String = ""

    var body: some View {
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
    }
}

enum Brand {
    static let indigo = Color(red: 0.388, green: 0.400, blue: 0.945)   // #6366f1
    static let cyan = Color(red: 0.024, green: 0.714, blue: 0.831)     // #06b6d4
    static let background = Color(red: 0.957, green: 0.961, blue: 0.984)
    static let gradient = LinearGradient(colors: [indigo, cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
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
