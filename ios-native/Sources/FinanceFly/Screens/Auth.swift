import SwiftUI

enum ServerAddress {
    /// "finance.example.com" -> "https://finance.example.com" (Persian digits allowed, trailing / and /api removed)
    static func normalize(_ raw: String) -> String? {
        let persianDigits = Array("۰۱۲۳۴۵۶۷۸۹")
        var s = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).map { ch -> Character in
            if let i = persianDigits.firstIndex(of: ch) { return Character(String(i)) }
            return ch
        })
        if s.isEmpty { return nil }
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/api") { s.removeLast(4) }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
        return s
    }
}

/// Navy header with the logo, used by the sign-in screens.
struct AuthHeader: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppLogo().frame(width: 64, height: 64).padding(.bottom, 4)
            Text(title).ff(.title, .bold).foregroundStyle(.white)
            Text(text).ff(.subheadline).foregroundStyle(.white.opacity(0.75))
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct ServerSetupView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("lastServerURL") private var lastServerURL = ""
    @State private var address = ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AuthHeader(title: "اتصال به سرور",
                           text: "آدرس سایتی را وارد کنید که FinanceFly روی آن نصب شده است. فقط یک بار لازم است.")
                FieldBox(label: "آدرس سرور", hint: "مثلاً finance.example.com — یا برای تست در شبکه خانه: http://192.168.1.10:3000") {
                    TextField("finance.example.com", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { Task { await connect() } }
                }
                if let error { ErrorBanner(error) }
                Button {
                    Task { await connect() }
                } label: {
                    if checking { ProgressView().tint(Theme.onFill) } else { Text("اتصال") }
                }
                .buttonStyle(FilledButtonStyle())
                .disabled(checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(18)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { if address.isEmpty { address = lastServerURL } }
    }

    private func connect() async {
        error = nil
        guard let base = ServerAddress.normalize(address) else {
            error = "آدرس وارد شده معتبر نیست."
            return
        }
        checking = true
        defer { checking = false }
        do {
            let _: AuthStatus = try await APIClient(server: base).get("/auth/status")
            model.connect(to: base)
        } catch let e as APIError where e.status == 0 {
            error = "سرور پاسخ نداد. آدرس، اینترنت و روشن بودن سرور را بررسی کنید."
        } catch {
            self.error = "این آدرس جواب داد ولی سرور FinanceFly نیست."
        }
    }
}

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @State private var status: AuthStatus?
    @State private var username = ""
    @State private var password = ""
    @State private var ownerName = ""
    @State private var businessName = ""
    @State private var busy = false
    @State private var error: String?

    private var setup: Bool { status?.needsSetup == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AuthHeader(title: setup ? "راه‌اندازی اولیه" : "ورود به \(status?.businessName ?? "FinanceFly")",
                           text: setup ? "حساب مدیر را بسازید. این رمز برای ورود از سایت و اپ است."
                                       : "هر ماه دقیق بدانید کدام شرکت پرداخت کرده و کدام نه.")
                if setup {
                    TextBox(label: "نام کسب‌وکار", text: $businessName)
                    TextBox(label: "نام شما", text: $ownerName)
                }
                TextBox(label: "نام کاربری", text: $username, keyboard: .asciiCapable)
                TextBox(label: setup ? "رمز عبور (حداقل ۸ کاراکتر)" : "رمز عبور", text: $password, secure: true)
                if let error { ErrorBanner(error) }
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView().tint(Theme.onFill) } else { Text(setup ? "ساخت حساب و ورود" : "ورود") }
                }
                .buttonStyle(FilledButtonStyle())
                .disabled(busy || username.isEmpty || password.isEmpty)
                Button("تغییر سرور (\(model.serverHost))") { model.changeServer() }
                    .ff(.footnote)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(18)
        }
        .background(Theme.bg.ignoresSafeArea())
        .task {
            username = model.username
            do {
                status = try await model.api.get("/auth/status")
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func submit() async {
        hideKeyboard()
        error = nil
        busy = true
        defer { busy = false }
        do {
            if setup {
                try await model.setUp(username: username, password: password, ownerName: ownerName, businessName: businessName)
            } else {
                try await model.signIn(username, password)
            }
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
            Haptics.failure()
        }
    }
}
