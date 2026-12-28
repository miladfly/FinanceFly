import SwiftUI

/// Today's tasks: this month's collection, what needs doing (most urgent first), and the short views.
struct DashboardScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<Dashboard>()
    @State private var period = Jalali.periodKey(Jalali.today.y, Jalali.today.m)
    @State private var showAll = false

    private var currentPeriod: String { Jalali.periodKey(Jalali.today.y, Jalali.today.m) }
    private static let jobsShown = 6

    var body: some View {
        Screen(refresh: { await load() }) {
            header
            Loaded(loader: data, retry: load) { d in
                hero(d)
                jobsSection(d)
                chartCard(d)
                paidCard(d)
                partnersCard(d)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(model.version)-\(period)") { await load() }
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

    // MARK: hero

    private func hero(_ d: Dashboard) -> some View {
        let total = d.contractMonth.reduce(0) { $0 + $1.total }
        let got = d.contractMonth.reduce(0) { $0 + min($1.paid, $1.total) }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Ring(progress: total > 0 ? got / total : nil)
                VStack(alignment: .leading, spacing: 5) {
                    Text("وصول قراردادها").ff(.subheadline).foregroundStyle(.white.opacity(0.7))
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
                        Text("این ماه سررسید قراردادی ندارد.").ff(.subheadline).foregroundStyle(.white)
                        Button("قرارداد جدید") { model.sheet = .contract(nil, partyId: nil) }
                            .buttonStyle(FilledButtonStyle(color: Theme.peach, ink: Theme.navy, full: false))
                    }
                }
                Spacer(minLength: 0)
            }
            periodSwitch
            Divider().overlay(Color.white.opacity(0.15))
            HStack(alignment: .top, spacing: 8) {
                heroStat("طلب کل", d.totals.receivable) { openParties("debtor") }
                heroStat("بدهی به تامین‌کننده", d.totals.payable) { openParties("creditor") }
                heroStat("سود فروش \(Fmt.monthName(period))", d.totals.monthProfit) {
                    model.tab = .invoices
                    model.paths[.invoices] = []
                }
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

    private func heroStat(_ title: String, _ value: Double, _ action: @escaping () -> Void) -> some View {
        RowButton(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).ff(.caption2).foregroundStyle(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.8)
                Text(Fmt.compact(value)).ff(.headline, .bold).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }

    private func openParties(_ filter: String) {
        model.tab = .more
        model.paths[.more] = [.parties(filter)]
    }

    // MARK: jobs

    @ViewBuilder
    private func jobsSection(_ d: Dashboard) -> some View {
        let jobs = Jobs.from(d)
        let shown = showAll ? jobs : Array(jobs.prefix(Self.jobsShown))
        SectionTitle(title: "کارهای امروز", count: jobs.count)
        if jobs.isEmpty {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.green)
                    Text("کار فوری‌ای ندارید: نه طلب معوقی، نه چک یا پرداختی که سررسیدش نزدیک باشد.")
                        .ff(.subheadline)
                        .foregroundStyle(Theme.muted)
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
        case .cheque: return Theme.blue
        case .purchase: return Theme.accent
        }
    }

    private func jobCard(_ job: Job) -> some View {
        let color = jobColor(job)
        return Card(spacing: 10) {
            RowButton {
                model.open(.party(job.partyId))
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
                        Text(job.detail).ff(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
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

    // MARK: other cards

    private func chartCard(_ d: Dashboard) -> some View {
        let six = Array(d.chart.suffix(6))
        return Card(spacing: 12) {
            HStack {
                Text("دریافت و پرداخت").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Button("۶ ماه اخیر") { model.open(.payments) }.ff(.footnote, .semibold)
            }
            if six.contains(where: { $0.inAmount > 0 || $0.out > 0 }) {
                MonthBars(points: six)
            } else {
                Text("در این ۶ ماه دریافت یا پرداختی ثبت نشده.").ff(.subheadline).foregroundStyle(Theme.muted)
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
}
