import SwiftUI

/// Record money received from a customer or paid to a supplier.
struct PaymentEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let seed: PaymentSeed

    @State private var ready = false
    @State private var direction = "in"
    @State private var party: Int?
    @State private var invoiceId: Int?
    @State private var amount: Double = 0
    @State private var date = Jalali.todayIso
    @State private var method = "transfer"
    @State private var partner: Int?
    @State private var reference = ""
    @State private var chequeNumber = ""
    @State private var chequeBank = ""
    @State private var chequeDue: String?
    @State private var chequeStatus = "pending"
    @State private var notes = ""
    @State private var rows: [Invoice] = []
    /// the party whose invoices are in `rows`; until they arrive nothing is known about its debts
    @State private var loadedParty: Int?
    @State private var settleOn = false
    @State private var customAmounts: [Int: Double] = [:]
    @State private var excluded: Set<Int> = []
    @State private var busy = false
    @State private var error: String?
    @State private var choosingInvoice = false

    private var editing: Payment? { seed.editing }
    private var isIn: Bool { direction == "in" }
    private var open: [Invoice] { PaymentRules.open(rows, direction: direction, keep: invoiceId) }
    private var selected: Invoice? { open.first { $0.id == invoiceId } }
    private var owedAll: Double { open.reduce(0) { $0 + $1.owed } }
    private var holder: Int { partner ?? model.selfPartner?.id ?? 0 }
    private var plan: [PlanLine] {
        guard editing == nil, party != nil, loadedParty == party else { return [] }
        return PaymentRules.plan(open: open, selected: invoiceId, amount: amount)
    }
    /// the invoice whose partner shares apply: the first one this amount pays, else the chosen or oldest open one
    private var shareInvoice: Invoice? { plan.first?.invoice ?? selected ?? open.first { $0.owed > 0 } }
    private var proposals: [Proposal] {
        guard editing == nil, isIn else { return [] }
        return PaymentRules.proposals(shares: shareInvoice?.savedShares ?? [], holder: holder, amount: amount)
    }

    private var title: String { editing != nil ? "ویرایش تراکنش" : isIn ? "ثبت دریافتی" : "ثبت پرداختی" }

    var body: some View {
        FormSheet(title: title, busy: busy, error: error, onSave: { Task { await save() } }) {
            if editing == nil {
                Segmented(options: [("in", "دریافت از مشتری"), ("out", "پرداخت")], selection: directionBinding)
            }
            PartyRow(label: isIn ? "از طرف" : "به", partyId: partyBinding,
                     filter: { isIn ? $0.isCustomer : $0.isSupplier }, newKind: isIn ? "customer" : "supplier")
            if party != nil { invoiceRow }
            AmountBox(label: "مبلغ", value: $amount)
            quickAmounts
            planPreview
            DateRow(label: "تاریخ", iso: $date)
            MenuRow(label: "روش", options: Labels.methods, selection: $method)
            MenuRow(label: isIn ? "به حساب چه کسی واریز شد؟" : "چه کسی پرداخت کرد؟",
                    options: model.partners.map { ($0.id, $0.name) }, selection: partnerBinding)
            TextBox(label: "شماره پیگیری / مرجع", text: $reference, keyboard: .asciiCapable)
            if method == "cheque" { chequeFields }
            if !proposals.isEmpty { settlementSection }
            TextBox(label: "توضیحات", text: $notes, lines: 2)
        }
        .task {
            fill()
            await loadInvoices()
        }
        .onChange(of: party) { _, _ in Task { await loadInvoices() } }
        .onChange(of: [amount, Double(holder), Double(shareInvoice?.id ?? 0)]) { _, _ in
            customAmounts = [:]
            excluded = []
        }
        .sheet(isPresented: $choosingInvoice) {
            PickerSheet(title: "بابت فاکتور", items: invoiceItems, selected: invoiceId ?? 0) { choose($0) }
        }
    }

    // MARK: fields

    private var directionBinding: Binding<String> {
        Binding(get: { direction }, set: { direction = $0; party = nil; invoiceId = nil; rows = [] })
    }

    private var partyBinding: Binding<Int?> {
        Binding(get: { party }, set: { if $0 != party { party = $0; invoiceId = nil; rows = [] } })
    }

    private var partnerBinding: Binding<Int> {
        Binding(get: { holder }, set: { partner = $0 })
    }

    private func invoiceLabel(_ i: Invoice) -> String {
        if let key = i.periodKey { return "کارکرد \(Fmt.period(key)) — \(i.contractTitle ?? Labels.kind(i.kind))" }
        return "\(Labels.kind(i.kind)) \(i.number ?? "") — \(Fmt.date(i.date))"
    }

    private var invoiceItems: [PickerItem] {
        [PickerItem(id: 0, title: "بدون فاکتور مشخص", subtitle: "به قدیمی‌ترین بدهی‌ها می‌خورد")]
            + open.map { PickerItem(id: $0.id, title: invoiceLabel($0), subtitle: "مانده \(Fmt.money($0.owed))") }
    }

    private var invoiceRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            SelectRow(label: "بابت فاکتور", value: selected.map { invoiceLabel($0) }, placeholder: "قدیمی‌ترین بدهی‌ها") {
                choosingInvoice = true
            }
            Text("اگر خالی بماند، به قدیمی‌ترین بدهی‌ها می‌خورد. ماه‌های یک قرارداد همیشه به ترتیب، از قدیمی‌ترین، تسویه می‌شوند.")
                .ff(.caption)
                .foregroundStyle(Theme.muted)
        }
    }

    private func choose(_ id: Int) {
        invoiceId = id == 0 ? nil : id
        guard let inv = rows.first(where: { $0.id == id }) else { return }
        if amount == 0 { amount = inv.owed }
        if let r = inv.receiverPartnerId { partner = r }
    }

    @ViewBuilder private var quickAmounts: some View {
        if selected != nil || owedAll > 0 {
            HStack(spacing: 8) {
                if let s = selected, s.owed > 0 {
                    Button("مانده همین: \(Fmt.money(s.owed))") { amount = s.owed }.buttonStyle(SoftButtonStyle())
                }
                if owedAll > 0 && owedAll != selected?.owed {
                    Button("کل بدهی: \(Fmt.money(owedAll))") { amount = owedAll }.buttonStyle(SoftButtonStyle())
                }
            }
        }
    }

    @ViewBuilder private var planPreview: some View {
        let lines = plan
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("این مبلغ بابت:").ff(.caption, .bold).foregroundStyle(Theme.muted)
                ForEach(lines.indices, id: \.self) { i in
                    InfoRow(title: planName(lines[i]), value: Fmt.money(lines[i].amount))
                }
            }
            .padding(12)
            .background(Theme.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    private func planName(_ line: PlanLine) -> String {
        guard let inv = line.invoice else { return "علی‌الحساب (اضافه)" }
        if let key = inv.periodKey { return Fmt.period(key) }
        return "\(Labels.kind(inv.kind)) \(inv.number ?? "")"
    }

    private var chequeFields: some View {
        Card(spacing: 10) {
            Text("اطلاعات چک").ff(.headline, .bold).foregroundStyle(Theme.ink)
            TextBox(label: "شماره چک", text: $chequeNumber, keyboard: .asciiCapable)
            TextBox(label: "بانک", text: $chequeBank)
            OptionalDateRow(label: "تاریخ سررسید چک", iso: $chequeDue)
            MenuRow(label: "وضعیت", options: [("pending", "در انتظار وصول"), ("cleared", "وصول شد"), ("bounced", "برگشتی")], selection: $chequeStatus)
        }
    }

    private func partnerName(_ id: Int) -> String { model.partner(id)?.name ?? "—" }

    private func settlementLabel(_ p: Proposal) -> String {
        let me = model.selfPartner?.id
        if p.to == me { return "\(partnerName(p.from)) سهم شما را پرداخت کرد" }
        if p.from == me { return "پرداخت سهم \(partnerName(p.to))" }
        return "\(partnerName(p.from)) سهم \(partnerName(p.to)) را پرداخت کرد"
    }

    private var settlementSection: some View {
        Card(spacing: 10) {
            ToggleRow(title: "تسویه سهم شرکا همزمان ثبت شود",
                      subtitle: settleOn ? nil : "پول به حساب \(partnerName(holder)) واریز شده؛ سهم بقیه طبق درصد قرارداد همین الان تسویه‌شده ثبت می‌شود.",
                      isOn: $settleOn)
            if settleOn {
                ForEach(proposals) { p in proposalRow(p) }
                if selected == nil, let inv = shareInvoice {
                    Text("درصدها از قدیمی‌ترین صورتحساب باز این شرکت (\(Fmt.ltr(inv.number ?? ""))) گرفته شده است.")
                        .ff(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func proposalRow(_ p: Proposal) -> some View {
        let on = !excluded.contains(p.to)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if on { excluded.insert(p.to) } else { excluded.remove(p.to) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.muted)
                    Text(settlementLabel(p)).ff(.subheadline, .semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Spacer()
                    Text("\(Fmt.percent(p.percent))٪").ff(.caption).foregroundStyle(Theme.muted)
                }
            }
            .buttonStyle(.plain)
            if on {
                AmountBox(label: "مبلغ تسویه", value: amountBinding(p), words: false)
            }
        }
    }

    private func amountBinding(_ p: Proposal) -> Binding<Double> {
        Binding(get: { customAmounts[p.to] ?? p.amount }, set: { customAmounts[p.to] = $0 })
    }

    // MARK: data

    private func fill() {
        guard !ready else { return }
        ready = true
        direction = seed.direction
        party = seed.partyId
        invoiceId = seed.invoiceId
        amount = seed.amount ?? 0
        partner = seed.partnerId ?? model.selfPartner?.id
        if let p = editing {
            direction = p.direction
            party = p.partyId
            invoiceId = p.invoiceId
            amount = p.amount
            date = p.date
            method = p.method ?? "transfer"
            partner = p.partnerId
            reference = p.reference ?? ""
            chequeNumber = p.chequeNumber ?? ""
            chequeBank = p.chequeBank ?? ""
            chequeDue = p.chequeDueDate
            chequeStatus = p.chequeStatus ?? "pending"
            notes = p.notes ?? ""
        }
    }

    private func loadInvoices() async {
        loadedParty = nil
        guard let wanted = party else { rows = []; return }
        do {
            let list: [Invoice] = try await model.get("/invoices?party_id=\(wanted)")
            guard wanted == party else { return } // another party was picked meanwhile
            rows = list
            loadedParty = wanted
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        hideKeyboard()
        error = nil
        guard let party else { error = "طرف حساب را انتخاب کنید"; return }
        guard amount > 0 else { error = "مبلغ باید بیشتر از صفر باشد"; return }
        busy = true
        defer { busy = false }
        let cheque = method == "cheque"
        var body: [String: Any?] = [
            "direction": direction, "party_id": party, "invoice_id": invoiceId, "amount": amount, "date": date, "method": method,
            "reference": reference, "partner_id": holder, "notes": notes,
            "cheque_number": cheque ? chequeNumber : "", "cheque_bank": cheque ? chequeBank : "",
            "cheque_due_date": cheque ? chequeDue : nil, "cheque_status": cheque ? chequeStatus : "pending",
        ]
        var settlements: [[String: Any]] = []
        if settleOn {
            for p in proposals where !excluded.contains(p.to) {
                let value = customAmounts[p.to] ?? p.amount
                if value > 0 { settlements.append(["from_partner_id": p.from, "to_partner_id": p.to, "amount": value]) }
            }
        }
        do {
            if let p = editing {
                try await model.send("PUT", "/payments/\(p.id)", body)
            } else {
                if !settlements.isEmpty { body["settlements"] = settlements }
                try await model.send("POST", "/payments", body)
            }
            model.changed(isIn ? (settlements.isEmpty ? "دریافتی ثبت شد" : "دریافتی و تسویه شرکا ثبت شد") : "پرداختی ثبت شد")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
