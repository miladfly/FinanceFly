import SwiftUI
import UIKit

/// CI only (never part of the app): signs in to the demo server and opens one screen for a screenshot.
@MainActor
enum ScreenshotDriver {
    static func run(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let screen = env["SHOT"], let server = env["SERVER"] else { return }
        await open(screen, server, model)
        // the screen loads its own data after it appears; then tell the script it may take the picture
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        // «-2» and «-3» screens: the same page scrolled down
        for (suffix, pages) in [("-2", 1.0), ("-3", 2.0)] where screen.hasSuffix(suffix) {
            scroll(pages: pages)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        FileManager.default.createFile(atPath: docs.appendingPathComponent("ready-\(screen)").path, contents: Data())
    }

    private static func scroll(pages: Double) {
        func find(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height + 40 { return s }
            for sub in v.subviews { if let found = find(sub) { return found } }
            return nil
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        for window in windows where window.isKeyWindow {
            guard let s = find(window) else { continue }
            let bottom = s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom
            let y = min(bottom, pages * (s.bounds.height - 180) - s.adjustedContentInset.top)
            s.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        }
    }

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    }

    private static func all<T: UIView>(_ type: T.Type) -> [T] {
        var out: [T] = []
        func walk(_ v: UIView) {
            if let t = v as? T { out.append(t) }
            v.subviews.forEach(walk)
        }
        windows.forEach(walk)
        return out
    }

    private static func typeInto(_ field: UITextField, _ text: String) async {
        field.becomeFirstResponder()
        for ch in text {
            field.insertText(String(ch))
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        print("shot field: [\(field.text ?? "")]")
    }

    private static func open(_ screen: String, _ server: String, _ model: AppModel) async {
        if screen == "login" {
            TokenStore.delete(server: server)
            model.connect(to: server)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if let user = all(UITextField.self).first(where: { !$0.isSecureTextEntry }) { await typeInto(user, "demo") }
            if let pass = all(UITextField.self).first(where: { $0.isSecureTextEntry }) { await typeInto(pass, "secret123") }
            return
        }
        if model.server != server { model.connect(to: server) }
        try? await Task.sleep(nanoseconds: 400_000_000)
        do {
            if model.token == nil { try await model.signIn("demo", "demo-12345") }
            await model.refreshBasics()
            let invoices: [Invoice] = try await model.get("/invoices")
            let sale = invoices.first { $0.kind == "sale" }
            let parties = model.parties
            let sepidar = parties.first { $0.name.contains("سپیدار") }
            if screen.hasPrefix("home") {
                UserDefaults.standard.set(screen.hasPrefix("home-invoices") ? "invoices" : "contracts", forKey: "dashboardView")
            }
            if screen == "type" {
                model.sheet = .payment(PaymentSeed(direction: "in", partyId: sepidar?.id))
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                let fields = all(UITextField.self)
                if let note = fields.first(where: { $0.keyboardType == .default && !$0.isSecureTextEntry }) { await typeInto(note, "کد ۱۲۳ ABC") }
                if let amount = fields.first(where: { $0.keyboardType == .numberPad }) { await typeInto(amount, "15000000") }
                return
            }
            if screen == "menu" {
                model.sheet = .payment(PaymentSeed(direction: "in", partyId: sepidar?.id))
                return
            }
            switch screen {
            case "contracts", "contracts-2": model.tab = .contracts
            case "invoices", "invoices-2": model.tab = .invoices
            case "more": model.tab = .more
            case "invoice": model.tab = .invoices; if let sale { model.open(.invoice(sale.id)) }
            case "quote":
                let quotes: [Invoice] = try await model.get("/quotes")
                model.tab = .more
                if let q = quotes.first { model.open(.quote(q.id)) }
            case "quotes": model.tab = .more; model.open(.quotes)
            case "party": model.tab = .more; if let sepidar { model.open(.party(sepidar.id)) }
            case "parties": model.tab = .more; model.open(.parties(nil))
            case "payments": model.tab = .more; model.open(.payments)
            case "partners": model.tab = .more; model.open(.partners)
            case "cheques": model.tab = .more; model.open(.cheques)
            case "settings": model.tab = .more; model.open(.settings)
            case "payment": model.sheet = .payment(PaymentSeed(direction: "in", partyId: sepidar?.id, amount: 80_000_000))
            case "contract-editor":
                let contracts: [Contract] = try await model.get("/contracts")
                model.tab = .contracts
                if let c = contracts.first(where: { $0.shares.count == 3 }) { model.sheet = .contract(c, partyId: nil) }
            case "invoice-editor":
                if let sale { let full: Invoice = try await model.get("/invoices/\(sale.id)"); model.sheet = .invoice(InvoiceSeed(kind: "sale", editing: full)) }
            case "pdf":
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                if let sale {
                    let full: Invoice = try await model.get("/invoices/\(sale.id)")
                    if let file = InvoicePDF.render(full, settings: model.settings, currency: model.currency) {
                        try? FileManager.default.copyItem(at: file.url, to: docs.appendingPathComponent("invoice.pdf"))
                    }
                }
                if let sepidar {
                    let detail: PartyDetail = try await model.get("/parties/\(sepidar.id)")
                    if let file = StatementPDF.render(detail, settings: model.settings, currency: model.currency) {
                        try? FileManager.default.copyItem(at: file.url, to: docs.appendingPathComponent("statement.pdf"))
                    }
                }
            default: break
            }
            print("shot ready: \(screen)")
        } catch {
            print("shot failed: \(screen): \(error)")
        }
    }
}
