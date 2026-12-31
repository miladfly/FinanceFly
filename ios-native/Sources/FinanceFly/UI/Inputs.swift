import SwiftUI
import UIKit

// Plain UIKit text fields and an in-app chooser.
// On some iPhones SwiftUI's own TextField draws no text and the system menu draws it mirrored
// when the app runs right-to-left, so the app uses neither.

enum InputStyle {
    case body, subheadline, title

    var font: UIFont {
        switch self {
        case .body: return AppFont.uiFont(size: 17, bold: false)
        case .subheadline: return AppFont.uiFont(size: 15, bold: true)
        case .title: return AppFont.uiFont(size: 20, bold: true)
        }
    }
}

/// A one-line text field.
struct InputField: UIViewRepresentable {
    var placeholder = ""
    @Binding var text: String
    var style: InputStyle = .body
    var keyboard: UIKeyboardType = .default
    var secure = false
    var autocorrect = true
    var returnKey: UIReturnKeyType = .done
    /// Rewrites what was typed before anyone else sees it, e.g. to group digits.
    var format: ((String) -> String)? = nil
    var onFocus: ((Bool) -> Void)? = nil
    var onSubmit: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.textAlignment = .right
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // number pads have no return key
        if [.numberPad, .decimalPad, .phonePad].contains(keyboard) {
            field.inputAccessoryView = KeyboardBar()
        }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.font = style.font
        field.textColor = UIColor(Theme.ink)
        field.tintColor = UIColor(Theme.accent)
        field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: UIColor(Theme.muted).withAlphaComponent(0.7), .font: style.font,
        ])
        field.keyboardType = keyboard
        field.isSecureTextEntry = secure
        field.autocapitalizationType = .none
        field.autocorrectionType = autocorrect && keyboard == .default && !secure ? .default : .no
        field.returnKeyType = returnKey
        field.isEnabled = context.environment.isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        let natural = uiView.intrinsicContentSize
        let width = proposal.width.map { $0.isFinite ? $0 : natural.width } ?? natural.width
        return CGSize(width: width, height: max(natural.height, ceil(style.font.lineHeight)))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: InputField
        init(_ parent: InputField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            var typed = field.text ?? ""
            if let format = parent.format {
                typed = format(typed)
                if field.text != typed { field.text = typed }
            }
            parent.text = typed
        }
        func textFieldDidBeginEditing(_ field: UITextField) { parent.onFocus?(true) }
        func textFieldDidEndEditing(_ field: UITextField) { parent.onFocus?(false) }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            parent.onSubmit?()
            return true
        }
    }
}

/// A text field that grows with its text.
struct InputArea: View {
    var placeholder = ""
    @Binding var text: String
    var lines = 2

    var body: some View {
        AreaView(text: $text, lines: lines)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder).foregroundStyle(Theme.muted.opacity(0.7)).allowsHitTesting(false)
                }
            }
    }
}

private struct AreaView: UIViewRepresentable {
    @Binding var text: String
    let lines: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.textAlignment = .right
        view.isScrollEnabled = false
        view.inputAccessoryView = KeyboardBar()
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        view.font = InputStyle.body.font
        view.textColor = UIColor(Theme.ink)
        view.tintColor = UIColor(Theme.accent)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let needed = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let least = ceil(InputStyle.body.font.lineHeight * CGFloat(lines))
        return CGSize(width: width, height: max(needed, least))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AreaView
        init(_ parent: AreaView) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
    }
}

/// The bar above the keyboard with a button that closes it.
private final class KeyboardBar: UIToolbar {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let done = UIBarButtonItem(title: "بستن کیبورد", style: .plain, target: self, action: #selector(close))
        done.setTitleTextAttributes([.font: AppFont.uiFont(size: 16, bold: true)], for: .normal)
        items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), done]
        sizeToFit()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func close() { hideKeyboard() }
}

/// One line of a ChoiceMenu.
struct Choice {
    let title: String
    var icon: String? = nil
    var checked = false
    var destructive = false
    let action: () -> Void
}

/// A button that offers a few choices in a sheet from the bottom.
struct ChoiceMenu<Label: View>: View {
    let title: String
    let choices: [Choice]
    @ViewBuilder var label: () -> Label
    @State private var open = false
    @State private var picked: (() -> Void)?

    var body: some View {
        Button {
            hideKeyboard()
            Haptics.tap()
            open = true
        } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        // the choice runs after this sheet has closed, so it may open another one
        .sheet(isPresented: $open, onDismiss: {
            let run = picked
            picked = nil
            run?()
        }) { list }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).ff(.headline, .bold).foregroundStyle(Theme.ink).padding(.horizontal, 20).padding(.top, 24)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(choices.indices, id: \.self) { i in row(choices[i]).id(i) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }
                .onAppear {
                    if choices.count > 8, let i = choices.firstIndex(where: { $0.checked }) { scroll.scrollTo(i, anchor: .center) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.height(min(CGFloat(choices.count) * 52 + 100, 520))])
        .presentationDragIndicator(.visible)
    }

    private func row(_ choice: Choice) -> some View {
        Button {
            Haptics.tap()
            picked = choice.action
            open = false
        } label: {
            HStack(spacing: 12) {
                if let icon = choice.icon { Image(systemName: icon).frame(width: 24) }
                Text(choice.title).ff(.body, choice.checked ? .bold : .regular)
                Spacer()
                if choice.checked { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .foregroundStyle(choice.destructive ? Theme.red : Theme.ink)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
}
