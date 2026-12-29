import SwiftUI

struct InvoicesScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<[Invoice]>()
    @State private var status = ""
    @State private var query = ""
    @State private var export: ExportFile?
    private var kind: String { model.invoiceKind }

    private static let statusOptions: [(String, String)] = [
        ("", "همه وضعیت‌ها"), ("open", "باز (مانده‌دار)"), ("overdue", "معوق"), ("paid", "تسویه شده"),
        ("partial", "پرداخت ناقص"), ("unpaid", "پرداخت نشده"), ("cancelled", "لغو شده"),
    ]

    var body: some View {
        Screen(refresh: { await load() }) {
            titleRow
            Loaded(loader: data, retry: load) { list in content(list) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .coversStatusBar()
        .task(id: model.version) { await load() }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
    }

    private func load() async {
        await data.load { try await model.get("/invoices") }
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Text("فاکتورها").ff(.title2, .bold).foregroundStyle(Theme.ink)
            Spacer()
            Button("پیش‌فاکتورها") { model.open(.quotes) }.buttonStyle(SoftButtonStyle())
            Menu {
                Button { model.sheet = .invoice(InvoiceSeed(kind: "sale")) } label: { Label("فاکتور فروش", systemImage: "cart") }
                Button { model.sheet = .invoice(InvoiceSeed(kind: "purchase")) } label: { Label("فاکتور خرید", systemImage: "shippingbox") }
                Button { model.sheet = .invoice(InvoiceSeed(kind: "service")) } label: { Label("صورتحساب خدمات", systemImage: "wrench.and.screwdriver") }
            } label: {
                Label("جدید", systemImage: "plus")
                    .ff(.subheadline, .semibold)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .foregroundStyle(Theme.onFill)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
    }

    private func filtered(_ list: [Invoice]) -> [Invoice] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return list.filter { r in
            if kind != "all" && r.kind != kind { return false }
            switch status {
            case "open": if !(r.owed > 0 && !r.isCancelled) { return false }
            case "overdue": if !(r.status ?? "").hasPrefix("overdue") { return false }
            case "": break
            default: if r.status != status { return false }
            }
            if q.isEmpty { return true }
            let text = "\(r.number ?? "") \(r.partyName ?? "") \(r.contractTitle ?? "") \(r.notes ?? "")"
            return text.localizedCaseInsensitiveContains(q) || Fmt.fa(text).localizedCaseInsensitiveContains(q)
        }
    }

    @ViewBuilder
    private func content(_ list: [Invoice]) -> some View {
        let rows = filtered(list)
        Segmented(options: [("all", "همه"), ("sale", "فروش"), ("purchase", "خرید"), ("service", "قرارداد")], selection: $model.invoiceKind)
        stats(rows)
        HStack(spacing: 8) {
            SearchBox(text: $query, placeholder: "شماره، نام، قرارداد...")
            Menu {
                ForEach(Self.statusOptions, id: \.0) { option in
                    Button {
                        status = option.0
                    } label: {
                        if option.0 == status { Label(option.1, systemImage: "checkmark") } else { Text(option.1) }
                    }
                }
            } label: {
                Image(systemName: status.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .font(.title2)
                    .frame(width: 42, height: 42)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.border))
            }
            .accessibilityLabel("فیلتر وضعیت")
        }
        if rows.isEmpty {
            EmptyState(icon: "doc.plaintext", title: "فاکتوری پیدا نشد",
                       message: list.isEmpty ? "اولین فاکتور خود را بسازید." : "فیلترها را تغییر دهید.")
        }
        ForEach(rows) { r in
            InvoiceRow(invoice: r) { model.open(.invoice(r.id)) }
        }
        if !rows.isEmpty {
            Button {
                exportCSV(rows)
            } label: {
                Label("خروجی اکسل", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SoftButtonStyle(full: true))
        }
    }

    private func stats(_ rows: [Invoice]) -> some View {
        let live = rows.filter { !$0.isCancelled }
        var total = 0.0, paid = 0.0, rest = 0.0, profit = 0.0
        for r in live {
            total += r.total
            paid += r.paid ?? 0
            rest += r.owed
            if r.kind == "sale" { profit += r.total - (r.cost ?? 0) }
        }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "جمع مبلغ", value: total)
            StatTile(title: "پرداخت شده", value: paid, color: Theme.green)
            StatTile(title: "مانده", value: rest, color: rest > 0 ? Theme.red : Theme.ink)
            if kind == "sale" || kind == "all" { StatTile(title: "سود فروش", value: profit) }
        }
    }

    private func exportCSV(_ rows: [Invoice]) {
        let data = CSV.make(["شماره", "نوع", "تاریخ", "طرف حساب", "مبلغ", "پرداخت شده", "مانده", "وضعیت"], rows.map { r in
            [r.number ?? "", Labels.kind(r.kind), Fmt.date(r.date), r.partyName ?? "", Self.num(r.total), Self.num(r.paid ?? 0), Self.num(r.owed), Labels.status(r.status).text]
        })
        export = ExportFile.write(data, name: "invoices.csv")
    }

    private static func num(_ v: Double) -> String { String(Int(v.rounded())) }
}

struct InvoiceRow: View {
    let invoice: Invoice
    var showParty = true
    let action: () -> Void

    var body: some View {
        RowButton(action: action) {
            HStack(alignment: .top, spacing: 10) {
                kindTag
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).ff(.subheadline, .bold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Text(subtitle).ff(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                    Badge(badge)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.money(invoice.total)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                        .strikethrough(invoice.isCancelled)
                    if invoice.owed > 0 && !invoice.isCancelled && !invoice.isQuote {
                        Text("مانده \(Fmt.money(invoice.owed))").ff(.caption2)
                            .foregroundStyle((invoice.status ?? "").hasPrefix("overdue") ? Theme.red : Theme.muted)
                    }
                }
            }
            .padding(13)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
            .opacity(invoice.isCancelled ? 0.6 : 1)
        }
    }

    private var badge: Label2 {
        invoice.isQuote ? Labels.quoteState(invoice.state) : Labels.status(invoice.status)
    }

    private var title: String {
        if showParty { return invoice.partyName ?? "—" }
        return "\(Labels.title(invoice.kind)) \(invoice.number ?? "")"
    }

    private var subtitle: String {
        var parts: [String] = []
        if showParty, let n = invoice.number, !n.isEmpty { parts.append(Fmt.ltr(n)) }
        parts.append(Fmt.date(invoice.date))
        if invoice.isQuote {
            if let n = invoice.invoiceNumber, !n.isEmpty { parts.append("فاکتور \(Fmt.ltr(n))") }
            else if let v = invoice.validUntil, !v.isEmpty { parts.append("اعتبار تا \(Fmt.date(v))") }
        }
        if let key = invoice.periodKey { parts.append("بابت \(Fmt.period(key))") }
        else if let t = invoice.contractTitle { parts.append(t) }
        return parts.joined(separator: " · ")
    }

    private var kindTag: some View {
        let color: Color = invoice.kind == "purchase" ? Theme.seriesOut : Theme.accent
        return Text(Labels.kind(invoice.kind))
            .ff(.caption2, .bold)
            .foregroundStyle(color)
            .frame(minWidth: 40)
            .padding(.vertical, 5)
            .padding(.horizontal, 4)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Price offers for customers; an accepted one becomes a sale invoice with one tap.
struct QuotesScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<[Invoice]>()
    @State private var tab = "all"
    @State private var query = ""
    @State private var export: ExportFile?

    var body: some View {
        Screen(refresh: { await load() }) {
            Button {
                model.sheet = .invoice(InvoiceSeed(kind: "quote"))
            } label: {
                Label("پیش‌فاکتور جدید", systemImage: "plus")
            }
            .buttonStyle(FilledButtonStyle())
            Loaded(loader: data, retry: load) { list in content(list) }
        }
        .pageTitle("پیش‌فاکتورها")
        .task(id: model.version) { await load() }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
    }

    private func load() async {
        await data.load { try await model.get("/quotes") }
    }

    private static func isOpen(_ q: Invoice) -> Bool { q.state == "sent" || q.state == "draft" }
    private static func isWon(_ q: Invoice) -> Bool { q.state == "accepted" || q.state == "converted" }

    private func filtered(_ list: [Invoice]) -> [Invoice] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return list.filter { r in
            switch tab {
            case "open": if !Self.isOpen(r) { return false }
            case "won": if !Self.isWon(r) { return false }
            case "closed": if Self.isOpen(r) || Self.isWon(r) { return false }
            default: break
            }
            if q.isEmpty { return true }
            let text = "\(r.number ?? "") \(r.partyName ?? "") \(r.notes ?? "")"
            return text.localizedCaseInsensitiveContains(q) || Fmt.fa(text).localizedCaseInsensitiveContains(q)
        }
    }

    @ViewBuilder
    private func content(_ list: [Invoice]) -> some View {
        let rows = filtered(list)
        let won = list.filter(Self.isWon)
        let decided = list.filter { !Self.isOpen($0) }.count
        let rate = decided > 0 ? Int((Double(won.count) / Double(decided) * 100).rounded()) : 0
        HStack(spacing: 10) {
            StatTile(title: "در انتظار پاسخ", value: list.filter(Self.isOpen).reduce(0) { $0 + $1.total },
                     subtitle: "\(Fmt.fa(list.filter(Self.isOpen).count)) مورد")
            StatTile(title: "تأیید شده", value: won.reduce(0) { $0 + $1.total }, color: Theme.green,
                     subtitle: "نرخ تأیید \(Fmt.fa(rate))٪")
        }
        Segmented(options: [("all", "همه"), ("open", "در انتظار"), ("won", "تأیید شده"), ("closed", "رد/منقضی")], selection: $tab)
        SearchBox(text: $query, placeholder: "شماره، نام مشتری...")
        if rows.isEmpty {
            EmptyState(icon: "doc.text.magnifyingglass", title: "پیش‌فاکتوری پیدا نشد",
                       message: list.isEmpty ? "برای مشتری قیمت بدهید؛ بعد از تأیید، با یک دکمه فاکتور فروش صادر می‌شود." : "فیلتر را تغییر دهید.")
        }
        ForEach(rows) { r in
            InvoiceRow(invoice: r) { model.open(.quote(r.id)) }
        }
        if !rows.isEmpty {
            Button {
                exportCSV(rows)
            } label: {
                Label("خروجی اکسل", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SoftButtonStyle(full: true))
        }
    }

    private func exportCSV(_ rows: [Invoice]) {
        let data = CSV.make(["شماره", "تاریخ", "مشتری", "اعتبار تا", "مبلغ", "وضعیت", "فاکتور"], rows.map { r in
            [r.number ?? "", Fmt.date(r.date), r.partyName ?? "", r.validUntil.map { Fmt.date($0) } ?? "",
             String(Int(r.total.rounded())), Labels.quoteState(r.state).text, r.invoiceNumber ?? ""]
        })
        export = ExportFile.write(data, name: "quotes.csv")
    }
}

/// The bills of one contract, or of one company.
struct InvoiceSublist: View {
    @EnvironmentObject private var model: AppModel
    let contractId: Int?
    let partyId: Int?
    let title: String
    @StateObject private var data = Loader<[Invoice]>()

    var body: some View {
        Screen(refresh: { await load() }) {
            Loaded(loader: data, retry: load) { list in
                if list.isEmpty { EmptyState(icon: "doc.plaintext", title: "هنوز صورتحسابی صادر نشده") }
                ForEach(list) { r in
                    InvoiceRow(invoice: r, showParty: false) { model.open(.invoice(r.id)) }
                }
            }
        }
        .pageTitle(title)
        .task(id: model.version) { await load() }
    }

    private func load() async {
        var query: [String] = []
        if let contractId { query.append("contract_id=\(contractId)") }
        if let partyId { query.append("party_id=\(partyId)") }
        let path = "/invoices" + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
        await data.load { try await model.get(path) }
    }
}
