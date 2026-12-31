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

    private static func dump(_ screen: String) {
        var lines: [String] = []
        func walk(_ v: UIView, _ depth: Int) {
            let t = v.layer.transform
            let s = v.layer.sublayerTransform
            var line = String(repeating: " ", count: depth) + String(describing: Swift.type(of: v))
            line += " dir=\(v.effectiveUserInterfaceLayoutDirection.rawValue) sem=\(v.semanticContentAttribute.rawValue)"
            if t.m11 != 1 || s.m11 != 1 { line += " FLIP t=\(t.m11) sub=\(s.m11)" }
            if let f = v as? UITextField { line += " text=[\(f.text ?? "")] frame=\(f.frame) align=\(f.textAlignment.rawValue) color=\(String(describing: f.textColor)) font=\(f.font?.fontName ?? "")" }
            lines.append(line)
            v.subviews.forEach { walk($0, depth + 1) }
        }
        windows.forEach { walk($0, 0) }
        // flipped views and text fields first, then the whole tree
        let key = lines.filter { $0.contains("FLIP") || $0.contains("text=[") }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? (key + ["----"] + lines).joined(separator: "\n").write(to: docs.appendingPathComponent("dump-\(screen).txt"), atomically: true, encoding: .utf8)
    }

    private static func open(_ screen: String, _ server: String, _ model: AppModel) async {
        if screen == "login" {
            TokenStore.delete(server: server)
            model.connect(to: server)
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
            if screen.hasPrefix("menu") || screen.hasPrefix("type") {
                model.sheet = .payment(PaymentSeed(direction: "in", partyId: sepidar?.id))
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if screen.hasPrefix("type") {
                    if let field = all(UITextField.self).first(where: { $0.keyboardType == .numberPad }) {
                        field.becomeFirstResponder()
                        for ch in "15000000" {
                            field.insertText(String(ch))
                            try? await Task.sleep(nanoseconds: 150_000_000)
                        }
                    } else { print("shot: no amount field") }
                } else {
                    let menus = all(UIControl.self).filter { $0.isContextMenuInteractionEnabled }
                    print("shot: menus \(menus.count) \(menus.map { String(describing: Swift.type(of: $0)) })")
                    if let c = menus.last {
                        if let b = c as? UIButton, #available(iOS 17.4, *) { b.performPrimaryAction() }
                        else if let i = c.contextMenuInteraction {
                            i.perform(NSSelectorFromString("_presentMenuAtLocation:"), with: NSValue(cgPoint: CGPoint(x: 10, y: 10)))
                        }
                    }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                dump(screen)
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
