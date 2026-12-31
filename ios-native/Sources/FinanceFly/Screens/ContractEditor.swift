import SwiftUI

struct ContractEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let contract: Contract?
    var partyId: Int? = nil

    @State private var ready = false
    @State private var party: Int?
    @State private var title = "پشتیبانی شبکه و سرور"
    @State private var amount: Double = 0
    @State private var interval = 1
    @State private var billingDay = 1
    @State private var start = Jalali.todayIso
    @State private var end: String?
    @State private var receiver: Int?
    @State private var active = true
    @State private var notes = ""
    @State private var shares: [ShareDraft] = []
    @State private var applyToOpen = false
    @State private var busy = false
    @State private var error: String?
    @State private var duplicate: Contract?

    var body: some View {
        FormSheet(title: contract == nil ? "قرارداد جدید" : "ویرایش قرارداد", saveTitle: "ذخیره قرارداد", busy: busy, error: error, onSave: { Task { await save(check: true) } }) {
            PartyRow(label: "شرکت (کارفرما)", partyId: $party, filter: { $0.isCustomer })
            TextBox(label: "عنوان قرارداد", text: $title)
            AmountBox(label: "مبلغ هر دوره", value: $amount)
            MenuRow(label: "دوره پرداخت", options: Labels.intervals, selection: $interval)
            MenuRow(label: "روز سررسید در ماه", options: (1...31).map { ($0, "روز \(Fmt.fa($0))") }, selection: $billingDay)
            DateRow(label: "تاریخ شروع", iso: $start)
            OptionalDateRow(label: "تاریخ پایان", iso: $end, emptyText: "نامحدود")
            preview
            MenuRow(label: "پول به حساب چه کسی واریز می‌شود؟", options: partnerOptions, selection: receiverBinding)
            Segmented(options: [(true, "فعال"), (false, "متوقف")], selection: $active)
            sharesSection
            if contract != nil {
                ToggleRow(title: "اعمال سهم‌ها روی صورتحساب‌های قبلی", subtitle: "سهم‌ها و دریافت‌کننده جدید روی صورتحساب‌های صادرشده هم اعمال شود", isOn: $applyToOpen)
            }
            TextBox(label: "یادداشت", text: $notes, lines: 2)
        }
        .onAppear(perform: fill)
        .alert("این قرارداد قبلاً ثبت شده", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }), presenting: duplicate) { _ in
            Button("قرارداد دوم را بساز", role: .destructive) { Task { await save(check: false) } }
            Button("انصراف", role: .cancel) {}
        } message: { d in
            Text("\(d.partyName ?? "") همین حالا قرارداد «\(d.title)» با مبلغ \(Fmt.money(d.amount)) از \(Fmt.date(d.startDate)) دارد. قرارداد دوم یعنی هر ماه دو صورتحساب.")
        }
    }

    private var partnerOptions: [(Int, String)] { model.partners.map { ($0.id, $0.name) } }

    private var receiverBinding: Binding<Int> {
        Binding(get: { receiver ?? model.selfPartner?.id ?? 0 }, set: { receiver = $0 })
    }

    private func fill() {
        guard !ready else { return }
        ready = true
        party = partyId
        if let c = contract {
            party = c.partyId
            title = c.title
            amount = c.amount
            interval = c.intervalMonths
            billingDay = c.billingDay
            start = c.startDate
            end = c.endDate
            receiver = c.receiverPartnerId
            active = c.active.on
            notes = c.notes ?? ""
            shares = c.shares.map { ShareDraft(partnerId: $0.pid, percent: $0.percent.value) }
        } else if let me = model.selfPartner {
            receiver = me.id
            shares = [ShareDraft(partnerId: me.id, percent: 100)]
        }
    }

    @ViewBuilder private var preview: some View {
        if let first = ContractBill(start: start, billingDay: billingDay, interval: interval) {
            let ended = end.map { first.from >= $0 } ?? false
            let due = ContractBill.dueCount(start: start, billingDay: billingDay, interval: interval, end: end, today: Jalali.todayIso)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.accent)
                if ended {
                    Text("با این تاریخ پایان، صورتحسابی صادر نمی‌شود.").ff(.footnote)
                } else {
                    Text("اولین سررسید \(Fmt.date(first.date)) است، بابت کارکرد \(Fmt.workMonths(first.periodKey, interval: interval))." +
                         (contract == nil && due > 0 ? " تا امروز \(Fmt.fa(due)) صورتحساب صادر می‌شود." : ""))
                        .ff(.footnote)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    // MARK: partner shares

    private var sum: Double { Shares.sum(shares) }

    private var sharesSection: some View {
        Card(spacing: 10) {
            HStack {
                Label("تقسیم سهم بین شرکا", systemImage: "person.2.fill").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                Spacer()
            }
            HStack(spacing: 14) {
                Button("تقسیم مساوی") { Shares.equalize(&shares) }
                if shares.count < model.partners.count {
                    Button("+ افزودن شریک", action: addShare)
                }
            }
            .ff(.footnote, .semibold)
            ForEach(shares) { share in shareRow(share) }
            ShareBar(parts: shares.map { (Color(web: model.partner($0.partnerId)?.color), min($0.percent, 100)) })
            let ok = abs(sum - 100) <= 0.01
            Text("جمع: \(Fmt.percent(sum))٪ \(ok ? "✓" : "— باید ۱۰۰ باشد")")
                .ff(.footnote, .bold)
                .foregroundStyle(ok ? Theme.green : Theme.red)
            if model.partners.count < 2 {
                Text("برای افزودن شرکا به بخش «شرکا و تسویه» بروید.").ff(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private func addShare() {
        let used = Set(shares.map(\.partnerId))
        if let next = model.partners.first(where: { !used.contains($0.id) }) {
            shares.append(ShareDraft(partnerId: next.id, percent: 0))
        }
    }

    private func shareRow(_ share: ShareDraft) -> some View {
        let i = shares.firstIndex { $0.id == share.id } ?? 0
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(Color(web: model.partner(share.partnerId)?.color)).frame(width: 10, height: 10)
                ChoiceMenu(title: "شریک", choices: model.partners.map { p in
                    Choice(title: p.name, checked: p.id == share.partnerId) { if shares.indices.contains(i) { shares[i].partnerId = p.id } }
                }) {
                    HStack(spacing: 4) {
                        Text(model.partner(share.partnerId)?.name ?? "انتخاب شریک").ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                if shares.count > 1 {
                    Button {
                        shares.removeAll { $0.id == share.id }
                    } label: {
                        Image(systemName: "trash").font(.footnote).foregroundStyle(Theme.red)
                    }
                    .accessibilityLabel("حذف شریک")
                }
            }
            HStack(spacing: 8) {
                ShareFields(percent: share.percent, total: amount,
                            onPercent: { Shares.setPercent(&shares, at: i, $0) },
                            onAmount: { Shares.setAmount(&shares, at: i, $0, total: amount) })
            }
        }
        .padding(10)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func save(check: Bool) async {
        hideKeyboard()
        error = nil
        guard let party else { error = "شرکت را انتخاب کنید"; return }
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { error = "عنوان قرارداد الزامی است"; return }
        guard amount > 0 else { error = "مبلغ قرارداد را وارد کنید"; return }
        guard abs(sum - 100) <= 0.01 else { error = "جمع درصدها باید ۱۰۰ باشد (الان \(Fmt.percent(sum)))"; return }
        busy = true
        defer { busy = false }
        if check && contract == nil {
            // the same contract twice means two invoices every month: ask before saving a second one
            if let list: [Contract] = try? await model.get("/contracts"),
               let same = list.first(where: { $0.active.on && $0.partyId == party && $0.title.trimmingCharacters(in: .whitespaces) == title.trimmingCharacters(in: .whitespaces) && $0.amount == amount }) {
                duplicate = same
                return
            }
        }
        let body: [String: Any?] = [
            "party_id": party, "title": title, "amount": amount, "interval_months": interval, "billing_day": billingDay,
            "start_date": start, "end_date": end, "receiver_partner_id": receiver, "active": active, "notes": notes,
            "shares": shares.map { ["partner_id": $0.partnerId, "percent": $0.percent] as [String: Any] },
            "apply_to_open": applyToOpen,
        ]
        do {
            if let c = contract {
                try await model.send("PUT", "/contracts/\(c.id)", body)
            } else {
                try await model.send("POST", "/contracts", body)
            }
            model.changed("قرارداد ذخیره شد")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Percent and amount of one share; typing either one updates the other.
struct ShareFields: View {
    let percent: Double
    let total: Double
    let onPercent: (Double) -> Void
    let onAmount: (Double) -> Void
    @State private var percentText = ""
    @State private var amountText = ""
    @State private var focus: Field?

    private enum Field { case percent, amount }

    var body: some View {
        HStack(spacing: 8) {
            box {
                InputField(placeholder: "۰", text: $percentText, style: .subheadline, keyboard: .decimalPad,
                           onFocus: { setFocus(.percent, $0) })
                Text("٪").foregroundStyle(Theme.muted)
            }
            .frame(width: 100)
            box {
                InputField(placeholder: total > 0 ? "مبلغ سهم" : "اول مبلغ قرارداد", text: $amountText, style: .subheadline,
                           keyboard: .numberPad, onFocus: { setFocus(.amount, $0) })
                    .disabled(total <= 0)
            }
        }
        .onAppear(perform: sync)
        .onChange(of: percent) { _, _ in sync() }
        .onChange(of: total) { _, _ in sync() }
        .onChange(of: focus) { _, _ in sync() }
        .onChange(of: percentText) { _, v in
            if focus == .percent { onPercent(min(Fmt.parseNumber(v), 100)) }
        }
        .onChange(of: amountText) { _, v in
            guard focus == .amount else { return }
            let n = Fmt.parseNumber(v)
            let formatted = v.isEmpty ? "" : Fmt.money(n)
            if formatted != v { amountText = formatted }
            onAmount(n)
        }
    }

    private func setFocus(_ field: Field, _ on: Bool) {
        if on { focus = field } else if focus == field { focus = nil }
    }

    /// Fields that are not being typed in follow the values.
    private func sync() {
        if focus != .percent { percentText = Fmt.percent(percent) }
        if focus != .amount { amountText = total > 0 ? Fmt.money((total * percent / 100).rounded()) : "" }
    }

    private func box<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing: 4) { content() }
            .ff(.subheadline, .semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
    }
}
