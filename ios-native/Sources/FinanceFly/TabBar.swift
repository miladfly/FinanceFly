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
            .foregroundStyle(on ? Brand.accent : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Brand.accent.opacity(0.14))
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
                .foregroundStyle(Brand.onFill)
                .frame(width: 56, height: 56)
                .background(Brand.fill, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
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
                tile(.receive, "ثبت دریافتی", "پول از مشتری", "arrow.down.circle.fill", Brand.accent)
                tile(.pay, "ثبت پرداختی", "به تامین‌کننده", "arrow.up.circle.fill", Brand.accent)
                tile(.sale, "فاکتور فروش", "قطعه یا خدمات", "cart.fill.badge.plus", Brand.accent)
                tile(.purchase, "فاکتور خرید", "از تامین‌کننده", "shippingbox.fill", Brand.accent)
            }
            wideTile(.quote, "پیش‌فاکتور", "قیمت پیشنهادی برای مشتری", "doc.text.magnifyingglass", Brand.accent)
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
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.font(.headline, weight: .semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(AppFont.font(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.left").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.font(.headline, weight: .semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(AppFont.font(.caption)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
            // Pure SwiftUI (no List): UIKit table cells came out mirrored in this RTL app.
            ScrollView {
                VStack(spacing: 22) {
                    group {
                        HStack(spacing: 14) {
                            Text(String(model.username.prefix(1)).uppercased())
                                .font(AppFont.font(.title2, weight: .bold))
                                .foregroundStyle(Brand.onFill)
                                .frame(width: 54, height: 54)
                                .background(Brand.fill, in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.username.isEmpty ? "کاربر" : model.username)
                                    .font(AppFont.font(.headline, weight: .semibold))
                                Text(model.serverHost)
                                    .font(AppFont.font(.footnote))
                                    .foregroundStyle(.secondary)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    section("حساب‌ها") {
                        row("پیش‌فاکتورها", "doc.text.magnifyingglass", Brand.accent, "/quotes")
                        divider
                        row("دریافت و پرداخت", "arrow.left.arrow.right", Brand.accent, "/payments")
                        divider
                        row("مشتریان و تامین‌کنندگان", "building.2.fill", Brand.accent, "/parties")
                        divider
                        row("شرکا و تسهیم", "person.2.fill", Brand.accent, "/partners")
                        divider
                        row("چک‌ها", "banknote.fill", Brand.accent, "/cheques")
                    }

                    section("تنظیمات") {
                        row("تنظیمات کسب‌وکار", "gearshape.fill", Brand.accent, "/settings")
                        divider
                        toggleRow("تم تاریک", "moon.fill", Brand.accent,
                                  Binding(get: { model.dark }, set: { model.setTheme(dark: $0) }))
                        if lock.biometryAvailable {
                            divider
                            toggleRow("قفل و ورود با \(lock.biometryName)", lock.biometryIcon, Brand.accent,
                                      Binding(get: { lock.enabled }, set: { setFaceID($0) }))
                        }
                    }

                    VStack(spacing: 10) {
                        group {
                            actionRow("تغییر آدرس سرور", "server.rack", Brand.accent, tint: Brand.accent) {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onChangeServer() }
                            }
                            divider
                            actionRow("خروج از حساب", "rectangle.portrait.and.arrow.right", .red, tint: .red) {
                                confirmLogout = true
                            }
                        }
                        Text("FinanceFly \(appVersion) · build 5")
                            .font(AppFont.font(.footnote))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .environment(\.layoutDirection, .rightToLeft)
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

    // MARK: grouped-list look, built from plain SwiftUI views

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(AppFont.font(.footnote))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
            group(content)
        }
    }

    private var divider: some View {
        Divider().padding(.leading, 58)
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
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .foregroundStyle(.primary)
    }

    private func toggleRow(_ title: String, _ icon: String, _ color: Color, _ isOn: Binding<Bool>) -> some View {
        HStack {
            rowLabel(title, icon, color)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(Brand.accent)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
    }

    private func actionRow(_ title: String, _ icon: String, _ color: Color, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                rowLabel(title, icon, color)
                    .foregroundStyle(tint)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    private func rowLabel(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
                .font(AppFont.font(.body))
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

/// Highlights a row while it is pressed, like a table cell.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.primary.opacity(0.08) : .clear)
    }
}
