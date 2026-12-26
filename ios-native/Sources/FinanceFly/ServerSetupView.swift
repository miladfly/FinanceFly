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

struct ServerSetupView: View {
    var initial: String = ""
    let onConnect: (String) -> Void

    @State private var address = ""
    @State private var checking = false
    @State private var errorText: String?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Brand.background, Color(red: 0.878, green: 0.906, blue: 1.0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    AppLogo()
                        .frame(width: 76, height: 76)
                        .padding(.bottom, 6)
                    Text("اتصال به سرور")
                        .font(.largeTitle.bold())
                    Text("آدرس سایتی را وارد کنید که FinanceFly روی آن نصب شده است. فقط یک بار لازم است.")
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("آدرس سرور")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("https://finance.example.com", text: $address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit { Task { await connect() } }
                            .multilineTextAlignment(.leading)
                            .environment(\.layoutDirection, .leftToRight)
                            .padding(14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Brand.indigo.opacity(0.35), lineWidth: 1)
                            )
                        Text("مثلاً finance.example.com — یا برای تست در شبکه خانه: http://192.168.1.10:3000")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await connect() }
                    } label: {
                        HStack(spacing: 10) {
                            if checking { ProgressView().tint(.white) }
                            Text(checking ? "در حال بررسی..." : "اتصال").bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(.white)
                        .background(Brand.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(address.trimmingCharacters(in: .whitespaces).isEmpty ? 0.6 : 1)
                }
                .padding(24)
                .padding(.top, 50)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.light)
        .onAppear { if address.isEmpty { address = initial } }
    }

    @MainActor
    private func connect() async {
        errorText = nil
        guard let base = ServerAddress.normalize(address),
              let statusURL = URL(string: base + "/api/auth/status") else {
            errorText = "آدرس وارد شده معتبر نیست."
            return
        }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: statusURL)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard ok, json?["needsSetup"] != nil else {
                errorText = "این آدرس جواب داد ولی سرور FinanceFly نیست."
                return
            }
            onConnect(base)
        } catch {
            errorText = "سرور پاسخ نداد. آدرس، اینترنت و روشن بودن سرور را بررسی کنید."
        }
    }
}
