import SwiftUI

extension View {
    /// app font (IRANSans when installed)
    func ff(_ style: Font.TextStyle, _ weight: Font.Weight = .regular, size: CGFloat? = nil) -> some View {
        font(AppFont.font(style, size: size, weight: weight))
    }
}

/// A scrolling page with the app background; bottom space for the tab bar.
struct Screen<Content: View>: View {
    var refresh: (() async -> Void)? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content() }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 110)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.bg.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await refresh?() }
    }
}

struct Card<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

private struct ButtonLooks: View {
    let configuration: ButtonStyle.Configuration
    let color: Color
    let ink: Color
    let full: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .ff(full ? .headline : .subheadline, .semibold)
            .lineLimit(1)
            .frame(maxWidth: full ? .infinity : nil)
            .padding(.vertical, full ? 14 : 8)
            .padding(.horizontal, full ? 16 : 13)
            .foregroundStyle(ink)
            .background(color, in: RoundedRectangle(cornerRadius: full ? 15 : 11, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct FilledButtonStyle: ButtonStyle {
    var color: Color = Theme.fill
    var ink: Color = Theme.onFill
    var full = true
    func makeBody(configuration: Configuration) -> some View {
        ButtonLooks(configuration: configuration, color: color, ink: ink, full: full)
    }
}

/// tinted, quieter
struct SoftButtonStyle: ButtonStyle {
    var color: Color = Theme.accent
    var full = false
    func makeBody(configuration: Configuration) -> some View {
        ButtonLooks(configuration: configuration, color: color.opacity(0.12), ink: color, full: full)
    }
}

struct Badge: View {
    let label: Label2
    init(_ label: Label2) { self.label = label }
    var body: some View {
        Text(label.text)
            .ff(.caption, .semibold)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .foregroundStyle(label.tone.color)
            .background(label.tone.color.opacity(0.13), in: Capsule())
            .lineLimit(1)
    }
}

struct SectionTitle: View {
    let title: String
    var count: Int? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(title).ff(.title3, .bold).foregroundStyle(Theme.ink)
            if let count, count > 0 {
                Text(Fmt.fa(count))
                    .ff(.footnote, .bold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1)
                    .foregroundStyle(Theme.onFill)
                    .background(Theme.fill, in: Capsule())
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action).ff(.subheadline, .semibold)
            }
        }
        .padding(.top, 6)
    }
}

struct EmptyState: View {
    var icon = "tray"
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.muted)
            Text(title).ff(.headline, .semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            if let message {
                Text(message).ff(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(FilledButtonStyle(full: false)).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 16)
    }
}

struct ErrorBanner: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).ff(.subheadline)
        }
        .foregroundStyle(Theme.red)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// Loads something from the server and keeps the last value while reloading.
@MainActor
final class Loader<T>: ObservableObject {
    @Published private(set) var value: T?
    @Published private(set) var error: String?

    func load(_ work: () async throws -> T) async {
        do {
            value = try await work()
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct Loaded<T, Content: View>: View {
    @ObservedObject var loader: Loader<T>
    let retry: () async -> Void
    @ViewBuilder var content: (T) -> Content

    var body: some View {
        if let value = loader.value {
            if let error = loader.error { ErrorBanner(error) }
            content(value)
        } else if let error = loader.error {
            EmptyState(icon: "wifi.exclamationmark", title: "بارگذاری نشد", message: error, actionTitle: "تلاش دوباره") {
                Task { await retry() }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 60)
        }
    }
}

struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                segment(options[i].0, options[i].1)
            }
        }
        .padding(4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border))
    }

    private func segment(_ value: T, _ title: String) -> some View {
        let on = value == selection
        return Button {
            Haptics.tap()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = value }
        } label: {
            Text(title)
                .ff(.subheadline, on ? .bold : .medium)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(on ? Theme.onFill : Theme.muted)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.fill)
                            .matchedGeometryEffect(id: "on", in: ns)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SearchBox: View {
    @Binding var text: String
    var placeholder = "جستجو"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            InputField(placeholder: placeholder, text: $text, returnKey: .search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .accessibilityLabel("پاک کردن")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.border))
    }
}

/// «۱۲,۵۰۰,۰۰۰ تومان»
struct Money: View {
    @EnvironmentObject private var model: AppModel
    let value: Double
    var style: Font.TextStyle = .headline
    var weight: Font.Weight = .bold
    var color: Color = Theme.ink
    var compact = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(compact ? Fmt.compact(value) : Fmt.money(value)).ff(style, weight)
            Text(model.currency).ff(.caption2).opacity(0.7)
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

struct StatTile: View {
    let title: String
    let value: Double
    var color: Color = Theme.ink
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).ff(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            Money(value: value, style: .headline, color: color, compact: abs(value) >= 10_000_000)
            if let subtitle { Text(subtitle).ff(.caption2).foregroundStyle(Theme.muted).lineLimit(1) }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
    }
}

/// A label on one side, a value on the other.
struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).ff(.subheadline).foregroundStyle(Theme.muted)
            Spacer(minLength: 12)
            Text(value).ff(.subheadline, .semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }
    }
}

struct Initial: View {
    let name: String
    var color: Color = Theme.accent
    var size: CGFloat = 38

    var body: some View {
        Text(String(name.prefix(1)))
            .ff(.headline, .bold)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
    }
}

/// A tappable row inside cards.
struct RowButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            content().frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Tab roots hide the navigation bar: keep scrolled content from showing behind the clock.
    func coversStatusBar() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(Theme.bg, ignoresSafeAreaEdges: .top)
        }
    }

    /// Pushed screens: inline title and the app background.
    func pageTitle(_ title: String) -> some View {
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
