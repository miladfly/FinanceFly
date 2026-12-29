import SwiftUI

enum AppTab: Hashable { case home, contracts, invoices, more }

/// Screens pushed inside a tab.
enum Route: Hashable {
    case party(Int)
    case invoice(Int)
    case quote(Int)
    case invoiceList(contractId: Int?, partyId: Int?, title: String)
    case parties(String?)
    case payments
    case quotes
    case partners
    case cheques
    case settings
}

struct PaymentSeed {
    var direction = "in"
    var partyId: Int? = nil
    var invoiceId: Int? = nil
    var amount: Double? = nil
    var partnerId: Int? = nil
    var editing: Payment? = nil
}

struct InvoiceSeed {
    var kind = "sale"
    var partyId: Int? = nil
    var editing: Invoice? = nil
}

struct SettlementSeed {
    var from: Int? = nil
    var to: Int? = nil
    var amount: Double? = nil
}

/// Forms, shown as sheets over everything.
enum SheetRoute: Identifiable {
    case payment(PaymentSeed)
    case invoice(InvoiceSeed)
    case contract(Contract?, partyId: Int?)
    case party(Party?, kind: String)
    case partner(Partner?)
    case settlement(SettlementSeed)

    var id: String {
        switch self {
        case .payment(let s): return "payment-\(s.editing?.id ?? 0)"
        case .invoice(let s): return "invoice-\(s.kind)-\(s.editing?.id ?? 0)"
        case .contract(let c, _): return "contract-\(c?.id ?? 0)"
        case .party(let p, _): return "party-\(p?.id ?? 0)"
        case .partner(let p): return "partner-\(p?.id ?? 0)"
        case .settlement: return "settlement"
        }
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var isError = false
}

/// The signed-in session, shared data for pickers, and navigation.
@MainActor
final class AppModel: ObservableObject {
    @Published var server: String
    @Published private(set) var token: String?
    @Published var username: String
    @Published var settings = Settings()
    @Published var partners: [Partner] = []
    @Published var parties: [Party] = []
    /// bumped after every change so screens reload
    @Published private(set) var version = 0

    @Published var tab: AppTab = .home
    /// which invoices the invoices tab shows; the dashboard sets it when it links there
    @Published var invoiceKind = "all"
    @Published var paths: [AppTab: [Route]] = [:]
    @Published var sheet: SheetRoute?
    @Published var toast: Toast?

    private(set) var api: APIClient

    init() {
        let server = UserDefaults.standard.string(forKey: "serverURL") ?? ""
        let token = server.isEmpty ? nil : TokenStore.load(server: server)
        self.server = server
        self.token = token
        self.username = UserDefaults.standard.string(forKey: "username") ?? ""
        self.api = APIClient(server: server, token: token)
    }

    var currency: String {
        if let c = settings.currency, !c.isEmpty { return c }
        return "تومان"
    }
    var selfPartner: Partner? { partners.first { $0.isMe } }
    var serverHost: String { URL(string: server)?.host ?? server }

    func party(_ id: Int?) -> Party? { parties.first { $0.id == id } }
    func partner(_ id: Int?) -> Partner? { partners.first { $0.id == id } }

    // MARK: navigation

    func path(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func open(_ route: Route) { paths[tab, default: []].append(route) }

    // MARK: server and sign-in

    func connect(to url: String) {
        UserDefaults.standard.set(url, forKey: "serverURL")
        server = url
        let saved = TokenStore.load(server: url)
        api = APIClient(server: url, token: saved)
        token = saved
    }

    func changeServer() {
        UserDefaults.standard.set(server, forKey: "lastServerURL")
        UserDefaults.standard.removeObject(forKey: "serverURL")
        clearSession()
        server = ""
    }

    func signIn(_ username: String, _ password: String) async throws {
        let r = try await api.send("POST", "/auth/login", ["username": username, "password": password])
        try adopt(r.token, username: username, password: password)
    }

    func setUp(username: String, password: String, ownerName: String, businessName: String) async throws {
        let r = try await api.send("POST", "/auth/setup", ["username": username, "password": password,
                                                          "owner_name": ownerName, "business_name": businessName])
        try adopt(r.token, username: username, password: password)
    }

    private func adopt(_ newToken: String?, username: String, password: String) throws {
        guard let newToken else { throw APIError(status: 0, message: "سرور توکن ورود نداد. سرور را به آخرین نسخه به‌روز کنید.") }
        api.token = newToken
        TokenStore.save(newToken, server: server)
        LoginStore.save(SavedLogin(username: username, password: password), server: server)
        UserDefaults.standard.set(username, forKey: "username")
        self.username = username
        token = newToken
    }

    /// After a password change the server issues a new token and ends the others.
    func changePassword(current: String, next: String) async throws {
        let r = try await send("POST", "/auth/password", ["current": current, "next": next])
        try adopt(r.token, username: username, password: next)
    }

    func signOut(everywhere: Bool = false) async {
        _ = try? await api.send("POST", everywhere ? "/auth/logout-all" : "/auth/logout")
        LoginStore.delete(server: server)
        clearSession()
    }

    private func clearSession() {
        TokenStore.delete(server: server)
        api.token = nil
        token = nil
        parties = []
        partners = []
        settings = Settings()
        paths = [:]
        sheet = nil
        tab = .home
    }

    // MARK: requests (signing in again when the session expired)

    private func authed<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch let e as APIError where e.status == 401 {
            if await signInAgain() { return try await work() }
            clearSession()
            notify("نشست شما تمام شد؛ دوباره وارد شوید.", error: true)
            throw e
        }
    }

    private func signInAgain() async -> Bool {
        guard let saved = LoginStore.load(server: server) else { return false }
        do {
            try await signIn(saved.username, saved.password)
            return true
        } catch {
            return false
        }
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await authed { try await api.get(path) }
    }

    @discardableResult
    func send(_ method: String, _ path: String, _ body: [String: Any?]? = nil) async throws -> Ok {
        try await authed { try await api.send(method, path, body) }
    }

    func raw(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        try await authed { try await api.data(method, path, body: body) }
    }

    // MARK: shared data

    func refreshBasics() async {
        do {
            let status: AuthStatus = try await get("/auth/status")
            if let name = status.user?.username { username = name }
            else if token != nil, !(await signInAgain()) { clearSession(); return }
            settings = try await get("/settings")
            partners = try await get("/partners")
            parties = try await get("/parties")
        } catch {}
    }

    func changed(_ message: String? = nil) {
        version += 1
        if let message { notify(message) }
    }

    func notify(_ text: String, error: Bool = false) {
        toast = Toast(text: text, isError: error)
        if error { Haptics.failure() } else { Haptics.success() }
    }
}
