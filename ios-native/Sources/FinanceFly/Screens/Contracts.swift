import SwiftUI

struct ContractsScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<[Contract]>()
    @State private var tab = "active"
    @State private var removing: Contract?
    @State private var plainDelete: Contract?

    var body: some View {
        Screen(refresh: { await load() }) {
            titleRow
            Loaded(loader: data, retry: load) { list in content(list) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .coversStatusBar()
        .task(id: model.version) { await load() }
        .sheet(item: $removing) { c in
            DeleteContractSheet(contract: c).environmentObject(model)
        }
        .confirmationDialog("این قرارداد حذف شود؟", isPresented: Binding(get: { plainDelete != nil }, set: { if !$0 { plainDelete = nil } }),
                            titleVisibility: .visible) {
            Button("حذف قرارداد", role: .destructive) { if let c = plainDelete { Task { await delete(c) } } }
            Button("انصراف", role: .cancel) {}
        }
    }

    private func load() async {
        await data.load { try await model.get("/contracts") }
    }

    private var titleRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("قراردادهای IT").ff(.title2, .bold).foregroundStyle(Theme.ink)
                Text("اول کار انجام می‌شود، بعد صورتحساب").ff(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button {
                model.sheet = .contract(nil, partyId: nil)
            } label: {
                Label("جدید", systemImage: "plus")
            }
            .buttonStyle(FilledButtonStyle(full: false))
        }
    }

    @ViewBuilder
    private func content(_ list: [Contract]) -> some View {
        let active = list.filter { $0.active.on }
        let rows = list.filter { $0.active.on == (tab == "active") }
        stats(list, active: active)
        Segmented(options: [("active", "فعال (\(Fmt.fa(active.count)))"), ("inactive", "متوقف (\(Fmt.fa(list.count - active.count)))")], selection: $tab)
        if rows.isEmpty {
            EmptyState(icon: "doc.text",
                       title: tab == "active" ? "قرارداد فعالی ندارید" : "قرارداد متوقفی نیست",
                       message: "برای هر شرکت مبلغ، روز سررسید و سهم شرکا را تعریف کنید.",
                       actionTitle: tab == "active" ? "ثبت قرارداد" : nil,
                       action: tab == "active" ? { model.sheet = .contract(nil, partyId: nil) } : nil)
        }
        ForEach(rows) { c in card(c) }
    }

    private func stats(_ list: [Contract], active: [Contract]) -> some View {
        let me = model.selfPartner?.id
        var monthly = 0.0, mine = 0.0, outstanding = 0.0
        for c in active {
            monthly += c.monthly
            let percent = c.shares.first { $0.pid == me }?.percent.value ?? 0
            mine += c.monthly * percent / 100
        }
        for c in list { outstanding += c.outstanding }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "درآمد ماهانه کل", value: monthly)
            StatTile(title: "سهم ماهانه خودم", value: mine.rounded(), color: Theme.green)
            StatTile(title: "مانده وصول‌نشده", value: outstanding, color: outstanding > 0 ? Theme.red : Theme.ink)
            VStack(alignment: .leading, spacing: 4) {
                Text("قرارداد فعال").ff(.caption).foregroundStyle(Theme.muted)
                Text(Fmt.fa(active.count)).ff(.headline, .bold).foregroundStyle(Theme.ink)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
        }
    }

    private func card(_ c: Contract) -> some View {
        Card(spacing: 11) {
            cardHeader(c)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Money(value: c.amount, style: .title3)
                Text(Fmt.rtl("/ \(Labels.interval(c.intervalMonths))")).ff(.caption).foregroundStyle(Theme.muted)
            }
            cardMeta(c)
            ShareBar(parts: c.shares.map { (Color(web: $0.color), $0.percent.value) })
            shareLegend(c)
            Divider()
            cardStatus(c)
            cardButtons(c)
        }
        .opacity(c.active.on ? 1 : 0.75)
    }

    private func cardHeader(_ c: Contract) -> some View {
        HStack(alignment: .top) {
            RowButton {
                model.open(.party(c.partyId))
            } content: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.partyName ?? "—").ff(.headline, .bold).foregroundStyle(Theme.ink)
                    Text(c.title).ff(.caption).foregroundStyle(Theme.muted)
                }
            }
            ChoiceMenu(title: c.partyName ?? "قرارداد", choices: [
                Choice(title: "ویرایش", icon: "pencil") { model.sheet = .contract(c, partyId: nil) },
                Choice(title: "حذف یا توقف", icon: "trash", destructive: true) { remove(c) },
            ]) {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .frame(width: 38, height: 34)
                    .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .accessibilityLabel("گزینه‌ها")
        }
    }

    private func cardMeta(_ c: Contract) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            meta("calendar", "سررسید: روز \(Fmt.fa(c.billingDay)) ماهِ بعد از \(c.intervalMonths == 1 ? "کار" : "هر دوره")")
            meta("creditcard", "واریز به: \(c.receiverName ?? "—")")
            meta("clock", "از \(Fmt.date(c.startDate))\(c.endDate != nil ? " تا \(Fmt.date(c.endDate))" : "")")
        }
    }

    private func meta(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.caption).foregroundStyle(Theme.muted).frame(width: 16)
            Text(text).ff(.caption).foregroundStyle(Theme.muted)
        }
    }

    private func shareLegend(_ c: Contract) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(c.shares.indices, id: \.self) { i in
                let s = c.shares[i]
                HStack(spacing: 6) {
                    Circle().fill(Color(web: s.color)).frame(width: 8, height: 8)
                    Text(Fmt.rtl("\(s.name ?? "—") \(Fmt.percent(s.percent.value))٪")).ff(.caption, .semibold).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(Fmt.money(c.amount * s.percent.value / 100)).ff(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func cardStatus(_ c: Contract) -> some View {
        let year = Jalali.today.y
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                if let status = c.currentStatus {
                    Badge(Labels.status(status))
                } else {
                    Badge(Label2(text: "این ماه سررسیدی ندارد", tone: .gray))
                }
                if let next = c.nextDate, let period = c.nextPeriod {
                    Text("سررسید بعدی: \(Fmt.date(next)) · بابت \(Fmt.workMonths(period, interval: c.intervalMonths, year: year))")
                        .ff(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 8)
            if c.outstanding > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Fmt.fa(c.unpaidCount)) دوره باز").ff(.caption2).foregroundStyle(Theme.muted)
                    Money(value: c.outstanding, style: .subheadline, color: Theme.red)
                }
            } else {
                Badge(Label2(text: "بدون بدهی", tone: .green))
            }
        }
    }

    private func cardButtons(_ c: Contract) -> some View {
        HStack(spacing: 8) {
            Button("\(Fmt.fa(c.invoicesCount)) صورتحساب") {
                model.open(.invoiceList(contractId: c.id, partyId: nil, title: c.partyName ?? "صورتحساب‌ها"))
            }
            .buttonStyle(SoftButtonStyle())
            Spacer()
            if c.outstanding > 0 {
                Button("ثبت دریافت") {
                    model.sheet = .payment(PaymentSeed(direction: "in", partyId: c.partyId, partnerId: c.receiverPartnerId))
                }
                .buttonStyle(FilledButtonStyle(color: Theme.peach, ink: Theme.navy, full: false))
            }
        }
    }

    private func remove(_ c: Contract) {
        // stop it, or delete it with its invoices
        if c.invoicesCount > 0 || c.running != nil { removing = c } else { plainDelete = c }
    }

    private func delete(_ c: Contract) async {
        do {
            try await model.send("DELETE", "/contracts/\(c.id)")
            model.changed("انجام شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }
}

/// Stop a contract (its debts stay), or delete one made by mistake together with its invoices.
struct DeleteContractSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let contract: Contract
    @State private var mode = ""
    @State private var withCurrent = false
    @State private var busy = false
    @State private var error: String?

    private var current: String { mode.isEmpty ? (contract.active.on ? "stop" : "purge") : mode }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let error { ErrorBanner(error) }
                    Text("\(contract.title) · \(Fmt.money(contract.amount)) · از \(Fmt.date(contract.startDate))")
                        .ff(.subheadline)
                        .foregroundStyle(Theme.muted)
                    if contract.active.on {
                        choice("stop", "متوقف شود", stopText)
                    }
                    if current == "stop", let running = contract.running {
                        ToggleRow(title: "کارکرد \(Fmt.workMonths(running.periodKey, interval: contract.intervalMonths)) هم حساب شود",
                                  subtitle: "هنوز تمام نشده؛ سررسید \(Fmt.date(running.date))", isOn: $withCurrent)
                    }
                    choice("purge", "کامل حذف شود؛ اشتباهی یا تکراری ساخته شده", purgeText)
                    Button {
                        Task { await go() }
                    } label: {
                        if busy { ProgressView().tint(.white) } else { Text(current == "purge" ? "کامل حذف کن" : "متوقف کن") }
                    }
                    .buttonStyle(FilledButtonStyle(color: Theme.red, ink: .white))
                    .disabled(busy)
                    .padding(.top, 6)
                }
                .padding(16)
            }
            .background(Theme.bg)
            .pageTitle("قرارداد \(contract.partyName ?? "")")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("انصراف") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var stopText: String {
        let kept = contract.invoicesCount > 0 ? "\(Fmt.fa(contract.invoicesCount)) صورتحساب صادرشده و بدهی‌ها می‌مانند. " : ""
        return kept + "برای ماه‌های بعد صورتحسابی صادر نمی‌شود."
    }

    private var purgeText: String {
        var s = contract.invoicesCount > 0 ? "قرارداد و \(Fmt.fa(contract.invoicesCount)) صورتحساب آن پاک می‌شود." : "قرارداد پاک می‌شود."
        if contract.paidTotal > 0 {
            s += " \(Fmt.money(contract.paidTotal)) دریافتی که برایش ثبت شده حذف نمی‌شود و خودکار بابت قدیمی‌ترین بدهی باز \(contract.partyName ?? "") حساب می‌شود."
        }
        return s
    }

    private func choice(_ value: String, _ title: String, _ text: String) -> some View {
        let on = current == value
        return RowButton {
            mode = value
        } content: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.accent : Theme.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).ff(.body, .bold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Text(text).ff(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                }
            }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Theme.accent : Theme.border, lineWidth: on ? 1.5 : 1))
        }
    }

    private func go() async {
        busy = true
        defer { busy = false }
        let query = current == "purge" ? "?purge=1" : (withCurrent && contract.running != nil ? "?with_current=1" : "")
        do {
            let r = try await model.send("DELETE", "/contracts/\(contract.id)\(query)")
            model.changed(current == "purge" ? "قرارداد و \(Fmt.fa(r.invoices ?? 0)) صورتحساب آن حذف شد" : "قرارداد متوقف شد")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
