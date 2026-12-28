import SwiftUI

@main
struct FinanceFlyApp: App {
    init() {
        AppFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Server address → sign in → the app, behind the Face ID lock.
struct RootView: View {
    @StateObject private var model = AppModel()
    @StateObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appTheme") private var theme = "system"

    var body: some View {
        content
        .environmentObject(model)
        .font(AppFont.font(.body))
        .tint(Theme.accent)
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: lock.didEnterBackground()
            case .active: lock.didBecomeActive()
            default: break
            }
            updateCover(phase)
        }
        .onChange(of: lock.locked) { _, locked in
            if locked { updateCover(scenePhase) } else { CoverWindow.hide() }
        }
        .onChange(of: model.token) { _, _ in updateCover(scenePhase) }
        .onAppear { updateCover(scenePhase) }
    }

    /// The lock and the app-switcher cover sit in their own window, above any open form.
    private func updateCover(_ phase: ScenePhase) {
        let signedIn = model.token != nil
        if signedIn && lock.locked {
            CoverWindow.show(.lock, theme: theme)
        } else if signedIn && lock.enabled && phase != .active {
            CoverWindow.show(.privacy, theme: theme)
        } else {
            CoverWindow.hide()
        }
    }

    @ViewBuilder private var content: some View {
        if model.server.isEmpty {
            ServerSetupView()
        } else if model.token == nil {
            LoginView()
        } else {
            // hidden (not removed) while locked, so open screens and forms keep their state
            MainView().opacity(lock.locked ? 0 : 1)
        }
    }
}
