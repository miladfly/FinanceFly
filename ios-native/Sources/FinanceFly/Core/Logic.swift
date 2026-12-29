import Foundation

// Same rules as the web app, so both show the same numbers.

enum Tone: String, Hashable { case green, blue, gray, red, amber, violet }

struct Label2: Hashable { let text: String; let tone: Tone }

enum Labels {
    static func kind(_ k: String) -> String {
        ["sale": "فروش", "purchase": "خرید", "service": "قرارداد", "quote": "پیش‌فاکتور"][k] ?? k
    }
    static func title(_ k: String) -> String {
        ["sale": "فاکتور فروش", "purchase": "فاکتور خرید", "service": "صورتحساب خدمات", "quote": "پیش‌فاکتور"][k] ?? k
    }
    static func englishTitle(_ k: String) -> String {
        ["sale": "SALES INVOICE", "purchase": "PURCHASE INVOICE", "service": "SERVICE INVOICE", "quote": "PROFORMA INVOICE"][k] ?? "INVOICE"
    }
    static func partyKind(_ k: String) -> String {
        ["customer": "مشتری", "supplier": "تامین‌کننده", "both": "مشتری و تامین‌کننده"][k] ?? k
    }
    static let methods: [(String, String)] = [
        ("transfer", "کارت به کارت / انتقال"), ("cash", "نقدی"), ("card", "واریز به حساب"),
        ("pos", "کارتخوان"), ("cheque", "چک"), ("other", "سایر"),
    ]
    static func method(_ m: String?) -> String { methods.first { $0.0 == m }?.1 ?? "سایر" }

    static func status(_ s: String?) -> Label2 {
        switch s {
        case "paid": return Label2(text: "تسویه شده", tone: .green)
        case "partial": return Label2(text: "پرداخت ناقص", tone: .blue)
        case "unpaid": return Label2(text: "پرداخت نشده", tone: .gray)
        case "overdue": return Label2(text: "معوق", tone: .red)
        case "overdue_partial": return Label2(text: "معوق (ناقص)", tone: .red)
        case "cancelled": return Label2(text: "لغو شده", tone: .gray)
        case "upcoming": return Label2(text: "هنوز سررسید نشده", tone: .amber)
        default: return Label2(text: s ?? "—", tone: .gray)
        }
    }
    static func quoteState(_ s: String?) -> Label2 {
        switch s {
        case "draft": return Label2(text: "پیش‌نویس", tone: .gray)
        case "sent": return Label2(text: "در انتظار پاسخ", tone: .blue)
        case "accepted": return Label2(text: "تأیید مشتری", tone: .green)
        case "rejected": return Label2(text: "رد شده", tone: .red)
        case "expired": return Label2(text: "منقضی", tone: .amber)
        case "converted": return Label2(text: "تبدیل به فاکتور", tone: .violet)
        default: return Label2(text: s ?? "—", tone: .gray)
        }
    }
    static func chequeStatus(_ s: String?) -> Label2 {
        switch s {
        case "cleared": return Label2(text: "وصول شد", tone: .green)
        case "bounced": return Label2(text: "برگشتی", tone: .red)
        default: return Label2(text: "در انتظار وصول", tone: .amber)
        }
    }
    static let intervals: [(Int, String)] = [(1, "ماهانه"), (2, "هر ۲ ماه"), (3, "سه‌ماهه"), (6, "شش‌ماهه"), (12, "سالانه")]
    static func interval(_ i: Int) -> String { intervals.first { $0.0 == i }?.1 ?? "ماهانه" }
}

// MARK: - Dashboards: what needs doing today

struct Job: Identifiable, Hashable {
    enum Kind: Hashable { case receive, pay, cheque, quote }
    enum Look: Hashable { case late, lateCheque, cheque, purchase, accepted }
    var id: String
    var kind: Kind
    var look: Look
    var due: String
    var title: String
    var partyId: Int
    var amount: Double
    var detail: String
    /// the oldest open invoice of the group, so the money stays on the dashboard's side
    var invoiceId: Int?
    /// who usually receives this customer's money
    var partnerId: Int?
    var quoteId: Int?

    var tag: String {
        switch look {
        case .late: return "معوق"
        case .purchase: return "پرداخت"
        case .lateCheque, .cheque: return "چک"
        case .accepted: return "تأیید شده"
        }
    }
}

enum Jobs {
    static func dueIn(_ d: Int) -> String {
        if d == 0 { return "سررسید امروز" }
        return d > 0 ? "\(Fmt.fa(d)) روز تا سررسید" : "\(Fmt.fa(-d)) روز از سررسید گذشته"
    }

    /// «بابت آبان و آذر», or «۲ فاکتور» when the list mixes contract months and other invoices.
    static func billedFor(_ list: [OpenInvoice], year: Int) -> String {
        let names: [String] = list.compactMap { i in
            guard let key = i.periodKey, let k = Jalali.split(periodKey: key) else { return nil }
            return k.y == year ? Jalali.months[k.m - 1] : "\(Jalali.months[k.m - 1]) \(Fmt.fa(k.y))"
        }
        if names.count == list.count, let first = names.first, let last = names.last {
            if names.count > 3 { return "بابت \(Fmt.fa(names.count)) ماه (از \(first))" }
            if names.count == 1 { return "بابت \(first)" }
            return "بابت \(names.dropLast().joined(separator: "، ")) و \(last)"
        }
        if list.count == 1, let one = list.first { return "\(Labels.kind(one.kind)) \(Fmt.ltr(one.number ?? ""))" }
        return "\(Fmt.fa(list.count)) فاکتور"
    }

    private struct Group {
        var partyId: Int
        var name: String
        var sum: Double
        var list: [OpenInvoice]
        var due: String

        var oldestId: Int? { list.min { ($0.date, $0.id) < ($1.date, $1.id) }?.id }
    }

    /// Group open invoices by company; the group is as urgent as its oldest due date.
    private static func byParty(_ list: [OpenInvoice]) -> [Group] {
        var groups: [Group] = []
        for i in list {
            let due = i.dueDate ?? i.date
            if let k = groups.firstIndex(where: { $0.partyId == i.partyId }) {
                groups[k].sum += i.remaining
                groups[k].list.append(i)
                if due < groups[k].due { groups[k].due = due }
            } else {
                groups.append(Group(partyId: i.partyId, name: i.partyName ?? "—", sum: i.remaining, list: [i], due: due))
            }
        }
        return groups
    }

    /// Late customers. `receiverOf` names who usually collects from that company.
    static func receive(_ overdue: [OpenInvoice], today: String, receiverOf: (Int) -> Int? = { _ in nil }) -> [Job] {
        let year = Jalali.jdate(today)?.y ?? 0
        return byParty(overdue).map { g in
            Job(id: "in-\(g.partyId)", kind: .receive, look: .late, due: g.due, title: g.name, partyId: g.partyId, amount: g.sum,
                detail: "\(billedFor(g.list, year: year)) · \(Fmt.fa(Jalali.daysBetween(g.due, today))) روز تاخیر",
                invoiceId: g.oldestId, partnerId: receiverOf(g.partyId), quoteId: nil)
        }
    }

    /// Supplier bills due within 30 days.
    static func pay(_ payables: [OpenInvoice], today: String) -> [Job] {
        let soon = payables.filter { p in
            guard let due = p.dueDate else { return false }
            return Jalali.daysBetween(today, due) <= 30
        }
        return byParty(soon).map { g in
            let d = Jalali.daysBetween(today, g.due)
            return Job(id: "out-\(g.partyId)", kind: .pay, look: d < 0 ? .late : .purchase, due: g.due, title: g.name, partyId: g.partyId,
                       amount: g.sum, detail: "پرداخت خرید · \(dueIn(d))", invoiceId: g.oldestId, partnerId: nil, quoteId: nil)
        }
    }

    /// Cheques due within 14 days.
    static func cheques(_ list: [Payment], today: String) -> [Job] {
        list.compactMap { c in
            guard let due = c.chequeDueDate, Jalali.daysBetween(today, due) <= 14 else { return nil }
            let d = Jalali.daysBetween(today, due)
            var bank = ""
            if let b = c.chequeBank?.trimmingCharacters(in: .whitespaces), !b.isEmpty {
                bank = " · \(b.hasPrefix("بانک") ? b : "بانک \(b)")"
            }
            return Job(id: "cheque-\(c.id)", kind: .cheque, look: d < 0 ? .lateCheque : .cheque, due: due, title: "چک \(c.partyName ?? "")",
                       partyId: c.partyId, amount: c.amount, detail: "\(c.isIn ? "دریافتی" : "پرداختی")\(bank) · \(dueIn(d))",
                       invoiceId: nil, partnerId: nil, quoteId: nil)
        }
    }

    /// Quotes the customer accepted that still have no invoice.
    static func quotes(_ list: [DashQuote]) -> [Job] {
        list.filter { $0.state == "accepted" }.map { q in
            Job(id: "quote-\(q.id)", kind: .quote, look: .accepted, due: q.date, title: q.partyName ?? "—", partyId: q.partyId,
                amount: q.total, detail: "پیش‌فاکتور \(Fmt.ltr(q.number ?? "")) تأیید شده و هنوز فاکتور نشده",
                invoiceId: nil, partnerId: nil, quoteId: q.id)
        }
    }

    /// Most urgent first; equal dates keep their order.
    static func sorted(_ jobs: [Job]) -> [Job] {
        jobs.enumerated().sorted { ($0.element.due, $0.offset) < ($1.element.due, $1.offset) }.map(\.element)
    }
}

// MARK: - Payments

struct PlanLine: Hashable {
    var invoice: Invoice?
    var amount: Double
}

struct Proposal: Identifiable, Hashable {
    var from: Int
    var to: Int
    var amount: Double
    var percent: Double
    var on = true
    var id: Int { to }
}

enum PaymentRules {
    /// Open invoices a payment in this direction can pay, oldest first.
    static func open(_ rows: [Invoice], direction: String, keep: Int?) -> [Invoice] {
        rows.filter { r in
            !r.isCancelled && (r.owed > 0 || r.id == keep) && (direction == "in" ? r.kind != "purchase" : r.kind == "purchase")
        }
        .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// What this amount pays, the way the server applies it: the chosen invoice (for a contract, its months
    /// oldest first), then the other open invoices oldest first (those of the same kind before the rest);
    /// anything left is a credit.
    static func plan(open: [Invoice], selected: Int?, amount: Double) -> [PlanLine] {
        var rest = amount
        guard rest > 0 else { return [] }
        let owing = open.filter { $0.owed > 0 }
        var order: [Invoice] = []
        if let sel = owing.first(where: { $0.id == selected }) {
            order = sel.contractId == nil ? [sel] : owing.filter { $0.contractId == sel.contractId }
            order += owing.filter { $0.kind == sel.kind }
        }
        order += owing
        var out: [PlanLine] = []
        var seen = Set<Int>()
        for i in order where rest > 0 && !seen.contains(i.id) {
            seen.insert(i.id)
            let a = min(rest, i.owed)
            out.append(PlanLine(invoice: i, amount: a))
            rest -= a
        }
        if rest > 0 { out.append(PlanLine(invoice: nil, amount: rest)) }
        return out
    }

    /// The other partners' shares of a receipt that `holder` got.
    static func proposals(shares: [Share], holder: Int, amount: Double) -> [Proposal] {
        let sum = shares.reduce(0) { $0 + $1.percent.value }
        let total = sum == 0 ? 100 : sum
        return shares.filter { $0.pid != holder && $0.percent.value > 0 }
            .map { Proposal(from: holder, to: $0.pid, amount: (amount * $0.percent.value / total).rounded(), percent: $0.percent.value) }
    }
}

// MARK: - Contracts

struct ShareDraft: Identifiable, Hashable {
    let id = UUID()
    var partnerId: Int
    var percent: Double
}

enum Shares {
    /// high precision so typed amounts stay exact
    static func round8(_ x: Double) -> Double { (x * 1e8).rounded() / 1e8 }

    /// set a share's percent; with exactly two partners the other one gets the remainder
    static func setPercent(_ list: inout [ShareDraft], at i: Int, _ pct: Double) {
        guard list.indices.contains(i) else { return }
        list[i].percent = pct
        if list.count == 2 { list[1 - i].percent = round8(max(0, 100 - pct)) }
    }

    static func setAmount(_ list: inout [ShareDraft], at i: Int, _ amount: Double, total: Double) {
        guard total > 0 else { return }
        setPercent(&list, at: i, round8(min(amount, total) / total * 100))
    }

    static func equalize(_ list: inout [ShareDraft]) {
        let n = list.count
        guard n > 0 else { return }
        let base = (100.0 / Double(n) * 100).rounded(.down) / 100
        for i in 0..<n { list[i].percent = i == n - 1 ? ((100 - base * Double(n - 1)) * 100).rounded() / 100 : base }
    }

    static func sum(_ list: [ShareDraft]) -> Double { list.reduce(0) { $0 + $1.percent } }
}

/// Same rule as the server (generator.js): work period `k` of a contract and the day it is billed.
struct ContractBill: Equatable {
    var periodKey: String
    var from: String
    var date: String

    init?(start: String, billingDay: Int, interval: Int, k: Int = 0) {
        guard let s = Jalali.jdate(start) else { return nil }
        let work = Jalali.addMonths(s.y, s.m, k * interval)
        let pay = Jalali.addMonths(work.y, work.m, interval)
        periodKey = Jalali.periodKey(work.y, work.m)
        from = Jalali.iso(JDate(y: work.y, m: work.m, d: min(s.d, Jalali.monthLength(work.y, work.m))))
        date = Jalali.iso(JDate(y: pay.y, m: pay.m, d: min(billingDay, Jalali.monthLength(pay.y, pay.m))))
    }

    /// bills already due on `today` for a contract that starts now
    static func dueCount(start: String, billingDay: Int, interval: Int, end: String?, today: String) -> Int {
        var n = 0
        while n < 1200, let b = ContractBill(start: start, billingDay: billingDay, interval: interval, k: n), b.date <= today {
            if let end, !end.isEmpty, b.from >= end { break }
            n += 1
        }
        return n
    }
}

// MARK: - Invoice editor

struct ItemDraft: Identifiable, Hashable {
    let id = UUID()
    var description = ""
    var quantity: Double = 1
    var unitPrice: Double = 0
    var unitCost: Double = 0

    var lineTotal: Double { quantity * unitPrice }
}

struct InvoiceTotals {
    var subtotal: Double
    var cost: Double
    var discount: Double
    var tax: Double
    var total: Double
    var profit: Double

    init(items: [ItemDraft], discount: Double, taxPercent: Double) {
        subtotal = items.reduce(0) { $0 + $1.quantity * $1.unitPrice }
        cost = items.reduce(0) { $0 + $1.quantity * $1.unitCost }
        self.discount = discount
        tax = ((subtotal - discount) * taxPercent / 100).rounded()
        total = (subtotal - discount + tax).rounded()
        profit = total - tax - cost
    }
}

// MARK: - CSV

enum CSV {
    /// UTF-8 with BOM so Excel reads Persian correctly.
    static func make(_ header: [String], _ rows: [[String]]) -> Data {
        func esc(_ v: String) -> String { "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let lines = ([header] + rows).map { $0.map(esc).joined(separator: ",") }
        return Data(("\u{FEFF}" + lines.joined(separator: "\n")).utf8)
    }
}
