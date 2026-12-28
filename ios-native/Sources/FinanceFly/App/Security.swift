import Foundation
import LocalAuthentication
import Security
import SwiftUI
import UIKit

/// Face ID / Touch ID app lock. Falls back to the iPhone passcode, so the user is never locked out.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    @Published var locked: Bool
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "faceIDEnabled") }
    }
    @Published private(set) var unlockedAt: Date?
    private var backgroundAt: Date?
    /// Lock again when the app was in the background longer than this.
    private let relockAfter: TimeInterval = 30

    init() {
        let on = UserDefaults.standard.bool(forKey: "faceIDEnabled")
        enabled = on
        locked = on
    }

    var biometryAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "رمز گوشی"
        }
    }

    var biometryIcon: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        default: return "lock.fill"
        }
    }

    /// True right after a successful unlock, so we don't ask twice in a row.
    var justUnlocked: Bool {
        guard let unlockedAt else { return false }
        return Date().timeIntervalSince(unlockedAt) < 15
    }

    func authenticate(reason: String) async -> Bool {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "رمز گوشی"
        ctx.localizedCancelTitle = "انصراف"
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            // No passcode set on the phone: nothing to check against.
            return true
        }
        do {
            return try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }

    func unlock() async {
        if await authenticate(reason: "باز کردن FinanceFly") {
            unlockedAt = Date()
            locked = false
        }
    }

    func didEnterBackground() { backgroundAt = Date() }

    func didBecomeActive() {
        defer { backgroundAt = nil }
        guard enabled, let t = backgroundAt, Date().timeIntervalSince(t) > relockAfter else { return }
        locked = true
    }
}

/// Saved username/password for one server, stored in the iOS Keychain (this device only).
struct SavedLogin: Codable {
    var username: String
    var password: String
}

enum LoginStore {
    private static let service = "FinanceFly.login"

    static func load(server: String) -> SavedLogin? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(SavedLogin.self, from: data)
    }

    static func save(_ login: SavedLogin, server: String) {
        delete(server: server)
        guard let data = try? JSONEncoder().encode(login) else { return }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(server: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// The session token for one server, stored in the iOS Keychain (this device only).
enum TokenStore {
    private static let service = "FinanceFly.token"

    private static func query(_ server: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: server]
    }

    static func load(server: String) -> String? {
        var q = query(server)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String, server: String) {
        delete(server: server)
        var q = query(server)
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(server: String) {
        SecItemDelete(query(server) as CFDictionary)
    }
}

/// A window above the whole app (sheets included) for the lock and the privacy cover.
@MainActor
enum CoverWindow {
    enum Kind { case lock, privacy }
    private static var window: UIWindow?
    private static var kind: Kind?

    static func show(_ new: Kind, theme: String) {
        if kind == new { return } // keep the lock view alive: recreating it would ask for Face ID again
        hide()
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.overrideUserInterfaceStyle = theme == "light" ? .light : theme == "dark" ? .dark : .unspecified
        let host: UIViewController = new == .lock
            ? UIHostingController(rootView: LockView(lock: AppLock.shared))
            : UIHostingController(rootView: PrivacyCover())
        w.rootViewController = host
        w.isHidden = false
        window = w
        kind = new
    }

    static func hide() {
        window?.isHidden = true
        window = nil
        kind = nil
    }
}

/// Full-screen lock shown at launch and after the app was in the background.
struct LockView: View {
    @ObservedObject var lock: AppLock
    @State private var appeared = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                AppLogo()
                    .frame(width: 96, height: 96)
                    .scaleEffect(appeared ? 1 : 0.8)
                    .opacity(appeared ? 1 : 0)
                Text("FinanceFly").ff(.largeTitle, .bold).foregroundStyle(Theme.ink)
                Text("برای ادامه، هویت خود را تأیید کنید").ff(.callout).foregroundStyle(Theme.muted)
                Spacer()
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("باز کردن با \(lock.biometryName)", systemImage: lock.biometryIcon)
                }
                .buttonStyle(FilledButtonStyle())
                .padding(.horizontal, 28)
                .padding(.bottom, 30)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
            Task {
                try? await Task.sleep(nanoseconds: 450_000_000)
                await lock.unlock()
            }
        }
    }
}

/// Hides the content in the app switcher.
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            AppLogo().frame(width: 84, height: 84)
        }
    }
}
