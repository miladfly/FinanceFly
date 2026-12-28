import SwiftUI

/// Floating tab bar with a raised "+" button in the middle.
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
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6))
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
                    .ff(.caption2, on ? .bold : .medium, size: 10.5)
                    .lineLimit(1)
            }
            .foregroundStyle(on ? Theme.accent : Theme.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Theme.accent.opacity(0.13))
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
                .foregroundStyle(Theme.navy)
                .frame(width: 56, height: 56)
                .background(Theme.peach, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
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
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The "+" sheet: everything that can be recorded.
struct QuickSheet: View {
    let onPick: (SheetRoute) -> Void

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ثبت سریع").ff(.title2, .bold).foregroundStyle(Theme.ink)
            LazyVGrid(columns: columns, spacing: 12) {
                tile("ثبت دریافتی", "پول از مشتری", "arrow.down.circle.fill", Theme.green) { .payment(PaymentSeed(direction: "in")) }
                tile("ثبت پرداختی", "به تامین‌کننده", "arrow.up.circle.fill", Theme.seriesOut) { .payment(PaymentSeed(direction: "out")) }
                tile("فاکتور فروش", "قطعه یا خدمات", "cart.fill", Theme.accent) { .invoice(InvoiceSeed(kind: "sale")) }
                tile("فاکتور خرید", "از تامین‌کننده", "shippingbox.fill", Theme.accent) { .invoice(InvoiceSeed(kind: "purchase")) }
                tile("پیش‌فاکتور", "قیمت پیشنهادی", "doc.text.magnifyingglass", Theme.accent) { .invoice(InvoiceSeed(kind: "quote")) }
                tile("قرارداد جدید", "صورتحساب خودکار", "arrow.triangle.2.circlepath", Theme.accent) { .contract(nil, partyId: nil) }
            }
            Button {
                Haptics.tap()
                onPick(.party(nil, kind: "customer"))
            } label: {
                Label("طرف حساب جدید", systemImage: "person.badge.plus")
            }
            .buttonStyle(SoftButtonStyle(full: true))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .background(Theme.bg)
    }

    private func tile(_ title: String, _ subtitle: String, _ icon: String, _ color: Color, _ route: @escaping () -> SheetRoute) -> some View {
        Button {
            Haptics.tap()
            onPick(route())
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 42, height: 42)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                Text(title).ff(.headline, .semibold).foregroundStyle(Theme.ink)
                Text(subtitle).ff(.caption).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border))
        }
        .buttonStyle(PressStyle())
    }
}
