import SwiftUI

struct MoreScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var lock = AppLock.shared
    @AppStorage("appTheme") private var theme = "system"
    @State private var confirmServer = false
    @State private var confirmLogout = false

    private static let links: [(Route, String, String)] = [
        (.parties(nil), "مشتریان و تامین‌کنندگان", "building.2"),
        (.payments, "دریافت و پرداخت", "arrow.up.arrow.down"),
        (.quotes, "پیش‌فاکتورها", "doc.text.magnifyingglass"),
        (.partners, "شرکا و تسهیم", "person.2"),
        (.cheques, "چک‌ها", "doc.text"),
        (.settings, "تنظیمات و پشتیبان", "gearshape"),
    ]

    var body: some View {
        Screen(refresh: { await model.refreshBasics() }) {
            Text("بیشتر").ff(.title2, .bold).foregroundStyle(Theme.ink)
            account
            menu
            appearance
            security
            Button { confirmLogout = true } label: { Label("خروج از حساب", systemImage: "rectangle.portrait.and.arrow.right") }
                .buttonStyle(SoftButtonStyle(color: Theme.red, full: true))
                .confirmationDialog("از حساب خارج می‌شوید؟", isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("خروج", role: .destructive) { Task { await model.signOut() } }
                    Button("انصراف", role: .cancel) {}
                }
            Text("FinanceFly · build 7")
                .ff(.caption2)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.refreshBasics() }
    }

    private var account: some View {
        HStack(spacing: 12) {
            AppLogo().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.settings.businessName ?? "FinanceFly").ff(.headline, .bold).foregroundStyle(.white)
                Text("\(model.username) · \(Fmt.ltr(model.serverHost))").ff(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
        }
        .padding(16)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var menu: some View {
        VStack(spacing: 0) {
            ForEach(Self.links.indices, id: \.self) { i in
                RowButton {
                    model.open(Self.links[i].0)
                } content: {
                    HStack(spacing: 12) {
                        Image(systemName: Self.links[i].2)
                            .font(.body)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 34, height: 34)
                            .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text(Self.links[i].1).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                if i < Self.links.count - 1 { Divider().padding(.leading, 58) }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border))
    }

    private var appearance: some View {
        Card(spacing: 10) {
            Text("ظاهر").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
            Segmented(options: [("system", "خودکار"), ("light", "روشن"), ("dark", "تیره")], selection: $theme)
        }
    }

    private var lockBinding: Binding<Bool> {
        Binding(get: { lock.enabled }, set: { on in
            guard on else { lock.enabled = false; return }
            Task {
                if await lock.authenticate(reason: "فعال‌سازی قفل برنامه") { lock.enabled = true }
            }
        })
    }

    private var security: some View {
        Card(spacing: 12) {
            ToggleRow(title: "قفل و ورود با \(lock.biometryName)",
                      subtitle: "بعد از ۳۰ ثانیه دور بودن از برنامه دوباره می‌پرسد", isOn: lockBinding)
            Divider()
            Button { confirmServer = true } label: { Label("تغییر آدرس سرور", systemImage: "server.rack") }
                .buttonStyle(SoftButtonStyle(full: true))
                .confirmationDialog("از حساب خارج می‌شوید و آدرس سرور جدید را وارد می‌کنید.", isPresented: $confirmServer, titleVisibility: .visible) {
                    Button("ادامه") { model.changeServer() }
                    Button("انصراف", role: .cancel) {}
                }
        }
    }
}
