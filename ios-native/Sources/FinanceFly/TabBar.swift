import SwiftUI

enum AppTab: Hashable {
    case home, contracts, invoices, more

    static func from(path: String) -> AppTab {
        let p = path.split(separator: "?").first.map(String.init) ?? path
        if p == "/" || p.isEmpty { return .home }
        if p.hasPrefix("/contracts") { return .contracts }
        if p.hasPrefix("/invoices") || p.hasPrefix("/quotes") { return .invoices }
        return .more
    }

    var path: String? {
        switch self {
        case .home: return "/"
        case .contracts: return "/contracts"
        case .invoices: return "/invoices"
        case .more: return nil
        }
    }
}

/// Floating native tab bar (blurred glass) with a raised "+" button in the middle.
struct AppTabBar: View {
    let selected: AppTab
    let onSelect: (AppTab) -> Void
    let onPlus: () -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            item(.home, "خانه", "house")
            item(.contracts, "قراردادها", "doc.text")
            plusButton
            item(.invoices, "فاکتورها", "list.bullet.rectangle.portrait")
            item(.more, "بیشتر", "square.grid.2x2")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.14), radius: 24, y: 10)
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: selected)
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        let on = selected == tab
        return Button {
            Haptics.tap()
            onSelect(tab)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: on ? icon + ".fill" : icon)
                    .font(.system(size: 19, weight: .semibold))
                    .symbolEffect(.bounce, value: on)
                    .frame(height: 24)
                Text(title)
                    .font(AppFont.font(.caption2, size: 10.5, weight: on ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(on ? Brand.indigo : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Brand.indigo.opacity(0.13))
                        .matchedGeometryEffect(id: "selection", in: ns)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var plusButton: some View {
        Button {
            Haptics.soft()
            onPlus()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Brand.gradient, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: Brand.indigo.opacity(0.55), radius: 12, y: 6)
        }
        .buttonStyle(PressStyle())
        .offset(y: -12)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("ثبت سریع")
    }
}

/// Shrinks a little while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - "+" sheet

enum QuickAction {
    case receive, pay, sale, purchase, quote
}

struct QuickSheet: View {
    let onAction: (QuickAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("ثبت سریع")
                .font(AppFont.font(.title2, weight: .bold))
                .padding(.top, 8)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tile(.receive, "ثبت دریافتی", "پول از مشتری", "arrow.down.circle.fill", .green)
                tile(.pay, "ثبت پرداختی", "به تامین‌کننده", "arrow.up.circle.fill", .red)
                tile(.sale, "فاکتور فروش", "قطعه یا خدمات", "cart.fill.badge.plus", Brand.indigo)
                tile(.purchase, "فاکتور خرید", "از تامین‌کننده", "shippingbox.fill", .orange)
            }
            wideTile(.quote, "پیش‌فاکتور", "قیمت پیشنهادی برای مشتری", "doc.text.magnifyingglass", .teal)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func wideTile(_ action: QuickAction, _ title: String, _ subtitle: String, _ icon: String, _ color: Color) -> some View {
        Button {
            Haptics.tap()
            onAction(action)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.font(.headline, weight: .semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(AppFont.font(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.left").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private func tile(_ action: QuickAction, _ title: String, _ subtitle: String, _ icon: String, _ color: Color) -> some View {
        Button {
            Haptics.tap()
            onAction(action)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.font(.headline, weight: .semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(AppFont.font(.caption)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - "More" sheet

struct MoreSheet: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject var lock: AppLock
    let onChangeServer: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text(String(model.username.prefix(1)).uppercased())
                            .font(AppFont.font(.title2, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(Brand.gradient, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.username.isEmpty ? "کاربر" : model.username).font(AppFont.font(.headline, weight: .semibold))
                            Text(model.serverHost)
                                .font(AppFont.font(.footnote))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("حساب‌ها") {
                    row("پیش‌فاکتورها", "doc.text.magnifyingglass", .teal, "/quotes")
                    row("دریافت و پرداخت", "arrow.left.arrow.right", .green, "/payments")
                    row("مشتریان و تامین‌کنندگان", "building.2.fill", .blue, "/parties")
                    row("شرکا و تسهیم", "person.2.fill", .purple, "/partners")
                    row("چک‌ها", "banknote.fill", .orange, "/cheques")
                }

                Section("تنظیمات") {
                    row("تنظیمات کسب‌وکار", "gearshape.fill", .gray, "/settings")
                    Toggle(isOn: Binding(get: { model.dark }, set: { model.setTheme(dark: $0) })) {
                        rowLabel("تم تاریک", "moon.fill", .indigo)
                    }
                    if lock.biometryAvailable {
                        Toggle(isOn: Binding(get: { lock.enabled }, set: { setFaceID($0) })) {
                            rowLabel("قفل و ورود با \(lock.biometryName)", lock.biometryIcon, .green)
                        }
                    }
                }

                Section {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onChangeServer() }
                    } label: {
                        rowLabel("تغییر آدرس سرور", "server.rack", .teal)
                    }
                    Button(role: .destructive) {
                        confirmLogout = true
                    } label: {
                        rowLabel("خروج از حساب", "rectangle.portrait.and.arrow.right", .red)
                    }
                } footer: {
                    Text("FinanceFly \(appVersion) · build 3 (rtl-fa)")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("بیشتر")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("بستن") { dismiss() }.bold()
                }
            }
            .confirmationDialog("از حساب خارج می‌شوید؟", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("خروج", role: .destructive) {
                    dismiss()
                    model.logout()
                }
                Button("انصراف", role: .cancel) {}
            }
        }
        .preferredColorScheme(model.dark ? .dark : .light)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private func row(_ title: String, _ icon: String, _ color: Color, _ path: String) -> some View {
        Button {
            Haptics.tap()
            dismiss()
            model.navigate(path)
        } label: {
            HStack {
                rowLabel(title, icon, color)
                Spacer()
                Image(systemName: "chevron.left")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
    }

    private func rowLabel(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
        }
    }

    private func setFaceID(_ on: Bool) {
        if on {
            Task {
                if await lock.authenticate(reason: "فعال‌سازی قفل FinanceFly") {
                    lock.enabled = true
                    Haptics.success()
                }
            }
        } else {
            lock.enabled = false
            LoginStore.delete(server: model.serverHost)
        }
    }
}
