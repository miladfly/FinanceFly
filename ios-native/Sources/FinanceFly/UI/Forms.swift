import SwiftUI
import UIKit

struct FieldBox<Content: View>: View {
    let label: String
    var hint: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).ff(.subheadline, .semibold).foregroundStyle(Theme.muted)
            content()
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.border))
            if let hint { Text(hint).ff(.caption).foregroundStyle(Theme.muted) }
        }
    }
}

struct TextBox: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var keyboard: UIKeyboardType = .default
    var lines = 1
    var secure = false

    var body: some View {
        FieldBox(label: label) {
            if secure {
                SecureField(placeholder, text: $text)
            } else if lines > 1 {
                TextField(placeholder, text: $text, axis: .vertical).lineLimit(lines...(lines + 4))
            } else {
                TextField(placeholder, text: $text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(keyboard != .default)
            }
        }
    }
}

/// Money typed with thousands separators, in Persian digits.
struct AmountBox: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    @Binding var value: Double
    var words = true
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FieldBox(label: label) {
                HStack {
                    TextField("۰", text: $text)
                        .keyboardType(.numberPad)
                        .ff(.title3, .bold)
                    Text(model.currency).ff(.footnote).foregroundStyle(Theme.muted)
                }
            }
            if words && value >= 1000 {
                Text(Fmt.rtl("\(Fmt.words(value)) \(model.currency)")).ff(.caption).foregroundStyle(Theme.muted)
            }
        }
        .onAppear { sync(value) }
        .onChange(of: value) { _, v in if Fmt.parseNumber(text) != v { sync(v) } }
        .onChange(of: text) { _, new in
            let n = Fmt.parseNumber(new)
            let formatted = new.isEmpty ? "" : Fmt.money(n)
            if formatted != new { text = formatted }
            if n != value { value = n }
        }
    }

    private func sync(_ v: Double) { text = v == 0 ? "" : Fmt.money(v) }
}

/// A plain number (quantity, percent, days) that may have decimals.
struct NumberBox: View {
    let label: String
    @Binding var value: Double
    var suffix = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        FieldBox(label: label) {
            HStack {
                TextField("۰", text: $text).keyboardType(.decimalPad).focused($focused)
                if !suffix.isEmpty { Text(suffix).ff(.footnote).foregroundStyle(Theme.muted) }
            }
        }
        .onAppear { sync() }
        .onChange(of: value) { _, _ in if !focused { sync() } }
        .onChange(of: text) { _, new in
            let n = Fmt.parseNumber(new)
            if focused && n != value { value = n }
        }
    }

    private func sync() { text = value == 0 ? "" : Fmt.percent(value) }
}

/// A row that opens a chooser.
struct SelectRow: View {
    let label: String
    let value: String?
    var placeholder = "انتخاب کنید"
    var icon = "chevron.up.chevron.down"
    let action: () -> Void

    var body: some View {
        FieldBox(label: label) {
            Button {
                Haptics.tap()
                action()
            } label: {
                HStack {
                    Text(value ?? placeholder).foregroundStyle(value == nil ? Theme.muted : Theme.ink).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A short list of choices in a menu.
struct MenuRow<T: Hashable>: View {
    let label: String
    let options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        FieldBox(label: label) {
            Menu {
                ForEach(options.indices, id: \.self) { i in
                    Button {
                        selection = options[i].0
                    } label: {
                        if options[i].0 == selection { Label(options[i].1, systemImage: "checkmark") } else { Text(options[i].1) }
                    }
                }
            } label: {
                HStack {
                    Text(options.first { $0.0 == selection }?.1 ?? "انتخاب کنید").foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
        }
    }
}

struct ToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ff(.body, .medium).foregroundStyle(Theme.ink)
                if let subtitle { Text(subtitle).ff(.caption).foregroundStyle(Theme.muted) }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.border))
    }
}

struct PickerItem: Identifiable, Hashable {
    let id: Int
    let title: String
    var subtitle = ""
}

/// A searchable list in a sheet, with an optional "add new" row.
struct PickerSheet: View {
    let title: String
    let items: [PickerItem]
    var selected: Int? = nil
    var addTitle: String? = nil
    var onAdd: (() -> Void)? = nil
    let onPick: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var shown: [PickerItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? items : items.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.subtitle.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    SearchBox(text: $query)
                    if let addTitle, let onAdd {
                        Button {
                            dismiss()
                            onAdd()
                        } label: {
                            Label(addTitle, systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(SoftButtonStyle(full: true))
                    }
                    if shown.isEmpty { EmptyState(icon: "magnifyingglass", title: "چیزی پیدا نشد") }
                    ForEach(shown) { item in row(item) }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .pageTitle(title)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("بستن") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ item: PickerItem) -> some View {
        RowButton {
            onPick(item.id)
            dismiss()
        } content: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).ff(.body, .semibold).foregroundStyle(Theme.ink)
                    if !item.subtitle.isEmpty { Text(item.subtitle).ff(.caption).foregroundStyle(Theme.muted) }
                }
                Spacer()
                if item.id == selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
            }
            .padding(13)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border))
        }
    }
}

/// Picks a customer or supplier.
struct PartyRow: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    @Binding var partyId: Int?
    /// which parties to offer
    var filter: (Party) -> Bool = { _ in true }
    var newKind = "customer"
    @State private var open = false
    @State private var adding = false

    private var selected: Party? { model.party(partyId) }

    var body: some View {
        SelectRow(label: label, value: selected?.name, placeholder: "انتخاب طرف حساب") { open = true }
            .sheet(isPresented: $open) {
                PickerSheet(title: label, items: items, selected: partyId, addTitle: "طرف حساب جدید", onAdd: {
                    Task {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        adding = true
                    }
                }) { partyId = $0 }
                .environmentObject(model)
            }
            .sheet(isPresented: $adding) {
                PartyEditor(party: nil, kind: newKind) { partyId = $0 }
                    .environmentObject(model)
            }
    }

    private var items: [PickerItem] {
        model.parties.filter { (!$0.isArchived && filter($0)) || $0.id == partyId }.map { p in
            PickerItem(id: p.id, title: p.name, subtitle: balanceText(p))
        }
    }

    private func balanceText(_ p: Party) -> String {
        let b = p.balance ?? 0
        if b > 0 { return "\(Labels.partyKind(p.kind)) · \(Fmt.money(b)) بدهکار به شما" }
        if b < 0 { return "\(Labels.partyKind(p.kind)) · \(Fmt.money(-b)) بستانکار" }
        return Labels.partyKind(p.kind)
    }
}

/// The frame of every form: title, cancel, save, error.
struct FormSheet<Content: View>: View {
    let title: String
    var saveTitle = "ذخیره"
    var busy = false
    var canSave = true
    var error: String? = nil
    let onSave: () -> Void
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let error { ErrorBanner(error).id("error") }
                        content()
                        Button(action: onSave) {
                            if busy { ProgressView().tint(Theme.onFill) } else { Text(saveTitle) }
                        }
                        .buttonStyle(FilledButtonStyle())
                        .disabled(busy || !canSave)
                        .padding(.top, 6)
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
                .onChange(of: error) { _, e in
                    if e != nil { withAnimation { proxy.scrollTo("error", anchor: .top) } }
                }
            }
            .background(Theme.bg)
            .scrollDismissesKeyboard(.interactively)
            .pageTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("انصراف") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ذخیره", action: onSave).disabled(busy || !canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("بستن کیبورد") { hideKeyboard() }
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }
}

@MainActor
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
