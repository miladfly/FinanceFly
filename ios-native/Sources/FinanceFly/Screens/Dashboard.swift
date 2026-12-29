import SwiftUI

/// Two separate dashboards: IT contracts, and buying/selling invoices.
struct DashboardScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<Dashboard>()
    @AppStorage("dashboardView") private var view = "contracts"
    @State private var period = Jalali.periodKey(Jalali.today.y, Jalali.today.m)
    @State private var showAll = false

    private var currentPeriod: String { Jalali.periodKey(Jalali.today.y, Jalali.today.m) }
    private static let jobsShown = 6
    private static let listShown = 5

    var body: some View {
        Screen(refresh: { await load() }) {
            header
            Segmented(options: [("contracts", "داشبورد قراردادها"), ("invoices", "داشبورد فاکتورها")], selection: $view)
            Loaded(loader: data, retry: load) { d in
                if view == "invoices", let t = d.trade {
                    invoiceDashboard(d, t)
                } else if view != "invoices", let c = d.contracts {
                    contractDashboard(d, c)
                } else {
                    Card {
                        Text("برای دیدن داشبوردها، نسخه سرور را به‌روز کنید.").ff(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .coversStatusBar()
        .task(id: "\(model.version)-\(period)") { await load() }
        .onChange(of: view) { _, _ in showAll = false }
    }

    private func load() async {
        let p = period
        await data.load { try await model.get("/dashboard?period=\(p)") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppLogo().frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.settings.businessName?.isEmpty == false ? model.settings.businessName! : "FinanceFly")
                    .ff(.headline, .bold)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(Fmt.dayAndMonth(Jalali.todayIso)).ff(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button {
                Haptics.tap()
                model.tab = .more
                model.paths[.more] = [.parties(nil)]
            } label: {
                Image(systemName: "person.2")
                    .font(.body.weight(.semibold))
                    .frame(width: 42, height: 42)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.border))
            }
            .accessibilityLabel("طرف حساب‌ها")
        }
    }

    // MARK: contracts

    @ViewBuilder
    private func contractDashboard(_ d: Dashboard, _ c: ContractFigures) -> some View {
        let total = d.contractMonth.reduce(0) { $0 + $1.total }
        let got = d.contractMonth.reduce(0) { $0 + min($1.paid, $1.total) }
        let shared = d.partners.contains { !$0.isMe }
        hero(title: "وصول قراردادها", got: got, total: total,
             empty: "این ماه سررسید قراردادی ندارد.", button: "قرارداد جدید",
             action: { model.sheet = .contract(nil, partyId: nil) },
             stats: [
                HeroStat(title: "طلب از قراردادها", value: c.receivable, note: "همه ماه‌های باز") { openInvoices("service") },
                HeroStat(title: "سهم من در \(Fmt.monthName(period))", value: c.myShare, note: "از \(Fmt.compact(c.received)) دریافتی") { model.open(.partners) },
                HeroStat(title: "درآمد ماهانه", value: c.monthly, note: "\(Fmt.fa(c.running)) قرارداد فعال") {
                    model.tab = .contracts
                    model.paths[.contracts] = []
                },
             ])
        jobsSection(Jobs.sorted(
            Jobs.receive(c.overdue, today: d.today, receiverOf: { party in d.contractMonth.first { $0.partyId == party }?.receiverId })
            + Jobs.cheques(c.cheques, today: d.today)
        ), empty: "کار فوری‌ای ندارید: نه طلب معوق قراردادی، نه چکی که سررسیدش نزدیک باشد.")
        chartCard(shared ? "دریافتی قراردادها و سهم من" : "دریافتی قراردادها", c.chart,
                  labels: ("دریافتی", shared ? "سهم من" : nil), empty: "در این ۶ ماه دریافتی از قراردادها ثبت نشده.")
        paidCard(d)
        partnersCard(d)
    }

    // MARK: invoices

    @ViewBuilder
    private func invoiceDashboard(_ d: Dashboard, _ t: TradeFigures) -> some View {
        hero(title: "وصول فروش", got: t.collected, total: t.sales,
             empty: "در این ماه فاکتور فروشی نیست.", button: "فاکتور فروش جدید",
             action: { model.sheet = .invoice(InvoiceSeed(kind: "sale")) },
             stats: [
                HeroStat(title: "طلب از مشتریان", value: t.receivable, note: "فاکتورهای فروش باز") { openInvoices("sale") },
                HeroStat(title: "بدهی به تامین‌کننده", value: t.payable, note: "خریدهای باز") { openInvoices("purchase") },
                HeroStat(title: "سود فروش \(Fmt.monthName(period))", value: t.profit, note: "خرید ماه: \(Fmt.compact(t.purchases))") { openInvoices("sale") },
             ])
        jobsSection(Jobs.sorted(
            Jobs.receive(t.overdue, today: d.today)
            + Jobs.pay(t.payables, today: d.today)
            + Jobs.cheques(t.cheques, today: d.today)
            + Jobs.quotes(t.quotes)
        ), empty: "کار فوری‌ای ندارید: نه طلب معوق فروش، نه خرید یا چکی که سررسیدش نزدیک باشد.")
        chartCard("فروش و خرید", t.chart, labels: ("فروش", "خرید"), empty: "در این ۶ ماه فاکتوری ثبت نشده.")
        balancesCard("بدهکارها", t.debtors, note: "فاکتور باز", empty: "طلب بازی از فروش ندارید.", filter: "debtor")
        balancesCard("بستانکارها", t.creditors, note: "خرید باز", empty: "بدهی بازی به تامین‌کننده ندارید.", filter: "creditor")
        quotesCard(t.quotes.filter { $0.state != "accepted" })
        recentCard(t.recent)
        if let o = d.opening, o.receivable > 0 || o.payable > 0 {
            Text(openingNote(o)).ff(.caption).foregroundStyle(Theme.muted)
        }
    }

    private func openingNote(_ o: OpeningBalances) -> String {
        var note = "«مانده از قبل» طرف حساب‌ها در این ارقام نیست"
        if o.receivable > 0 { note += " · طلب \(Fmt.compact(o.receivable))" }
        if o.payable > 0 { note += " · بدهی \(Fmt.compact(o.payable))" }
        return Fmt.rtl(note)
    }

    // MARK: hero

    private struct HeroStat {
        let title: String
        let value: Double
        let note: String
        let action: () -> Void
    }

    private func hero(title: String, got: Double, total: Double, empty: String, button: String,
                      action: @escaping () -> Void, stats: [HeroStat]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Ring(progress: total > 0 ? got / total : nil)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).ff(.subheadline).foregroundStyle(.white.opacity(0.7))
                    if total > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Fmt.compact(got)).ff(.title, .bold).foregroundStyle(.white)
                            Text(model.currency).ff(.caption).foregroundStyle(.white.opacity(0.7))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        Text(got >= total ? "از \(Fmt.compact(total)) · همه دریافت شد" : "از \(Fmt.compact(total)) · \(Fmt.compact(total - got)) مانده")
                            .ff(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Text(empty).ff(.subheadline).foregroundStyle(.white)
                        Button(button, action: action)
                            .buttonStyle(FilledButtonStyle(color: Theme.peach, ink: Theme.navy, full: false))
                    }
                }
                Spacer(minLength: 0)
            }
            periodSwitch
            Divider().overlay(Color.white.opacity(0.15))
            HStack(alignment: .top, spacing: 8) {
                ForEach(stats.indices, id: \.self) { i in heroStat(stats[i]) }
            }
        }
        .padding(18)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var periodSwitch: some View {
        HStack(spacing: 12) {
            switchButton("chevron.backward", "ماه قبل") { period = Jalali.shift(periodKey: period, by: -1) }
            Text(Fmt.period(period)).ff(.subheadline, .bold).foregroundStyle(.white).frame(minWidth: 96)
            switchButton("chevron.forward", "ماه بعد") { period = Jalali.shift(periodKey: period, by: 1) }
            Spacer()
            if period != currentPeriod {
                Button("ماه جاری") { period = currentPeriod }.ff(.footnote, .bold).foregroundStyle(Theme.peach)
            }
        }
    }

    private func switchButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.1), in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func heroStat(_ stat: HeroStat) -> some View {
        RowButton(action: stat.action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stat.title).ff(.caption2).foregroundStyle(.white.opacity(0.65)).lineLimit(2).minimumScaleFactor(0.8)
                Text(Fmt.compact(stat.value)).ff(.headline, .bold).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                Text(Fmt.rtl(stat.note)).ff(.caption2).foregroundStyle(.white.opacity(0.45)).lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func openInvoices(_ kind: String) {
        model.invoiceKind = kind
        model.tab = .invoices
        model.paths[.invoices] = []
    }

    private func openParties(_ filter: String) {
        model.tab = .more
        model.paths[.more] = [.parties(filter)]
    }

    // MARK: jobs

    @ViewBuilder
    private func jobsSection(_ jobs: [Job], empty: String) -> some View {
        let shown = showAll ? jobs : Array(jobs.prefix(Self.jobsShown))
        SectionTitle(title: "کارهای امروز", count: jobs.count)
        if jobs.isEmpty {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.green)
                    Text(empty).ff(.subheadline).foregroundStyle(Theme.muted)
                }
            }
        } else {
            ForEach(shown) { job in jobCard(job) }
            if jobs.count > Self.jobsShown {
                Button(showAll ? "نمایش کمتر" : "نمایش همه (\(Fmt.fa(jobs.count)))") { showAll.toggle() }
                    .ff(.subheadline, .semibold)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func jobColor(_ job: Job) -> Color {
        switch job.look {
        case .late: return Theme.red
        case .lateCheque: return Theme.amber
        case .cheque, .accepted: return Theme.blue
        case .purchase: return Theme.accent
        }
    }

    private func jobCard(_ job: Job) -> some View {
        let color = jobColor(job)
        return Card(spacing: 10) {
            RowButton {
                model.open(job.quoteId.map { Route.quote($0) } ?? .party(job.partyId))
            } content: {
                HStack(alignment: .top, spacing: 10) {
                    Text(job.tag)
                        .ff(.caption, .bold)
                        .foregroundStyle(color)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(job.title).ff(.headline, .bold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        Text(Fmt.rtl(job.detail)).ff(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    Text(Fmt.compact(job.amount)).ff(.headline, .bold).foregroundStyle(job.look == .late ? Theme.red : Theme.ink)
                }
            }
            HStack {
                Spacer()
                jobButton(job)
            }
        }
    }

    @ViewBuilder
    private func jobButton(_ job: Job) -> some View {
        switch job.kind {
        case .cheque:
            Button("وضعیت چک") { model.open(.cheques) }.buttonStyle(SoftButtonStyle())
        case .quote:
            Button("صدور فاکتور") { model.open(.quote(job.quoteId ?? 0)) }.buttonStyle(SoftButtonStyle())
        case .receive:
            Button("ثبت دریافت") {
                model.sheet = .payment(PaymentSeed(direction: "in", partyId: job.partyId, invoiceId: job.invoiceId, amount: job.amount, partnerId: job.partnerId))
            }
            .buttonStyle(FilledButtonStyle(color: Theme.peach, ink: Theme.navy, full: false))
        case .pay:
            Button("ثبت پرداخت") {
                model.sheet = .payment(PaymentSeed(direction: "out", partyId: job.partyId, invoiceId: job.invoiceId, amount: job.amount))
            }
            .buttonStyle(SoftButtonStyle())
        }
    }

    // MARK: cards

    private func chartCard(_ title: String, _ points: [ChartPoint], labels: (String, String?), empty: String) -> some View {
        let six = Array(points.suffix(6))
        return Card(spacing: 12) {
            HStack {
                Text(title).ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Text("۶ ماه اخیر").ff(.footnote).foregroundStyle(Theme.muted)
            }
            if six.contains(where: { $0.inAmount > 0 || $0.out > 0 }) {
                MonthBars(points: six, inLabel: labels.0, outLabel: labels.1)
            } else {
                Text(empty).ff(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }

    private func paidCard(_ d: Dashboard) -> some View {
        let paid = d.contractMonth.filter { $0.status == "paid" }
        let upcoming = d.contractMonth.filter { $0.status == "upcoming" }.count
        let year = Jalali.split(periodKey: period)?.y
        return Card {
            Text(period == currentPeriod ? "پرداخت‌شده‌های این ماه" : "پرداخت‌شده‌های \(Fmt.monthName(period))")
                .ff(.headline, .bold)
                .foregroundStyle(Theme.ink)
            if paid.isEmpty {
                Text(d.contractMonth.isEmpty ? "سررسیدی در این ماه نیست." : "هنوز هیچ سررسیدی از این ماه کامل دریافت نشده.")
                    .ff(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(paid) { c in
                RowButton {
                    model.open(.party(c.partyId))
                } content: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.partyName).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                            Text("بابت \(Fmt.workMonths(c.periodKey, interval: c.intervalMonths, year: year))").ff(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text(Fmt.compact(c.total)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    }
                }
            }
            if upcoming > 0 {
                Button("\(Fmt.fa(upcoming)) قرارداد دیگر هنوز سررسید نشده · دیدن") {
                    model.tab = .contracts
                    model.paths[.contracts] = []
                }
                .ff(.footnote)
            }
        }
    }

    private func partnersCard(_ d: Dashboard) -> some View {
        let others = d.partners.filter { !$0.isMe }
        let me = d.partners.first { $0.isMe }
        return Card {
            HStack {
                Text("تسویه شرکا").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Button("جزئیات") { model.open(.partners) }.ff(.footnote, .semibold)
            }
            if others.isEmpty {
                Button("شریکی ثبت نشده · افزودن شریک") { model.sheet = .partner(nil) }.ff(.subheadline)
            }
            ForEach(others) { p in
                partnerRow(p, me: me)
            }
        }
    }

    private func partnerRow(_ p: Partner, me: Partner?) -> some View {
        let net = p.net ?? 0
        return HStack(spacing: 10) {
            Initial(name: p.name, color: Color(web: p.color), size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.name).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                Text(net < 0 ? "طلب دارد" : net > 0 ? "باید پرداخت کند" : "تسویه است").ff(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            if net != 0 {
                Text(Fmt.compact(abs(net))).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                if let me {
                    Button("تسویه") {
                        model.sheet = .settlement(net > 0 ? SettlementSeed(from: p.id, to: me.id, amount: net)
                                                          : SettlementSeed(from: me.id, to: p.id, amount: -net))
                    }
                    .buttonStyle(SoftButtonStyle())
                }
            }
        }
    }

    private func balancesCard(_ title: String, _ rows: [PartyOwed], note: String, empty: String, filter: String) -> some View {
        Card {
            HStack {
                Text(title).ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                if rows.count > Self.listShown {
                    Button("همه (\(Fmt.fa(rows.count)))") { openParties(filter) }.ff(.footnote, .semibold)
                }
            }
            if rows.isEmpty {
                Text(empty).ff(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(Array(rows.prefix(Self.listShown))) { r in
                listRow(r.name ?? "—", "\(Fmt.fa(r.count)) \(note)", r.balance) { model.open(.party(r.id)) }
            }
        }
    }

    private func quotesCard(_ quotes: [DashQuote]) -> some View {
        Card {
            HStack {
                Text("پیش‌فاکتورهای منتظر پاسخ").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Button("همه") { model.open(.quotes) }.ff(.footnote, .semibold)
            }
            if quotes.isEmpty {
                Text("پیش‌فاکتوری منتظر پاسخ نیست.").ff(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(Array(quotes.prefix(Self.listShown))) { q in
                let until = q.validUntil.map { " · اعتبار تا \(Fmt.date($0))" } ?? ""
                listRow(q.partyName ?? "—", Fmt.ltr(q.number ?? "") + until, q.total) { model.open(.quote(q.id)) }
            }
        }
    }

    private func recentCard(_ rows: [RecentInvoice]) -> some View {
        Card {
            HStack {
                Text("آخرین فاکتورها").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Button("همه فاکتورها") { openInvoices("all") }.ff(.footnote, .semibold)
            }
            if rows.isEmpty {
                Text("هنوز فاکتوری ثبت نشده.").ff(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(rows) { r in
                RowButton {
                    model.open(.invoice(r.id))
                } content: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.partyName ?? "—").ff(.subheadline, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(Fmt.rtl("\(Labels.kind(r.kind)) \(Fmt.ltr(r.number ?? "")) · \(Fmt.date(r.date))"))
                                .ff(.caption)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 4)
                        Badge(Labels.status(r.status))
                        Text(Fmt.compact(r.total)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    }
                }
            }
        }
    }

    private func listRow(_ title: String, _ detail: String, _ amount: Double, action: @escaping () -> Void) -> some View {
        RowButton(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).ff(.subheadline, .semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Text(Fmt.rtl(detail)).ff(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                Text(Fmt.compact(amount)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
            }
        }
    }
}
