import Foundation
import LocalAuthentication
import Security
import SwiftUI

/// Face ID / Touch ID app lock. Falls back to the iPhone passcode, so the user is never locked out.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    static let unlockedNotification = Notification.Name("FinanceFlyUnlocked")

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
            withAnimation(.easeOut(duration: 0.3)) { locked = false }
            NotificationCenter.default.post(name: Self.unlockedNotification, object: nil)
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

/// Full-screen lock shown at launch and after the app was in the background.
struct LockView: View {
    @ObservedObject var lock: AppLock
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.10, blue: 0.23), Color(red: 0.19, green: 0.18, blue: 0.51), Brand.indigo],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            Circle().fill(Brand.cyan.opacity(0.25)).frame(width: 320).blur(radius: 90).offset(x: -120, y: -260)
            Circle().fill(Brand.indigo.opacity(0.45)).frame(width: 300).blur(radius: 90).offset(x: 140, y: 260)

            VStack(spacing: 22) {
                Spacer()
                AppLogo()
                    .frame(width: 96, height: 96)
                    .scaleEffect(appeared ? 1 : 0.8)
                    .opacity(appeared ? 1 : 0)
                Text("FinanceFly")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text("برای ادامه، هویت خود را تأیید کنید")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("باز کردن با \(lock.biometryName)", systemImage: lock.biometryIcon)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .foregroundStyle(Brand.indigo)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 30)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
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
            Brand.gradient.ignoresSafeArea()
            AppLogo().frame(width: 84, height: 84)
        }
    }
}
