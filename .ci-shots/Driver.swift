import SwiftUI

/// CI only (never part of the app): signs in to the demo server and opens one screen for a screenshot.
@MainActor
enum ScreenshotDriver {
    static func run(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let screen = env["SHOT"], let server = env["SERVER"] else { return }
        await open(screen, server, model)
        // the screen loads its own data after it appears; then tell the script it may take the picture
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        FileManager.default.createFile(atPath: docs.appendingPathComponent("ready-\(screen)").path, contents: Data())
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
            switch screen {
            case "home", "home-dark": break
            case "contracts": model.tab = .contracts
            case "invoices": model.tab = .invoices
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
