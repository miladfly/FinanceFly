import SwiftUI

struct InvoiceEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let seed: InvoiceSeed

    @State private var ready = false
    @State private var kind = "sale"
    @State private var party: Int?
    @State private var date = Jalali.todayIso
    @State private var due: String?
    @State private var dueTouched = false
    @State private var number = ""
    @State private var receiver: Int?
    @State private var items: [ItemDraft] = [ItemDraft()]
    @State private var discount: Double = 0
    @State private var tax: Double = 0
    @State private var notes = ""
    @State private var payNow: Double = 0
    @State private var payMethod = "transfer"
    @State private var busy = false
    @State private var error: String?
    @State private var loadingItems = false

    private var editingId: Int? { seed.editing?.id }
    private var isQuote: Bool { kind == "quote" }
    private var isPurchase: Bool { kind == "purchase" }
    private var isSale: Bool { kind == "sale" || isQuote }

    private var title: String {
        if isQuote { return editingId == nil ? "پیش‌فاکتور جدید" : "ویرایش پیش‌فاکتور" }
        if editingId != nil { return "ویرایش فاکتور" }
        return "فاکتور جدید"
    }

    private var totals: InvoiceTotals { InvoiceTotals(items: items, discount: discount, taxPercent: tax) }

    var body: some View {
        FormSheet(title: title, saveTitle: isQuote ? "ذخیره پیش‌فاکتور" : "ذخیره فاکتور", busy: busy, canSave: !loadingItems, error: error,
                  onSave: { Task { await save() } }) {
            if editingId == nil && !isQuote {
                Segmented(options: [("sale", "فروش"), ("purchase", "خرید"), ("service", "خدمات")], selection: $kind)
            }
            partyAndDates
            itemsSection
            totalsSection
            if editingId == nil && !isQuote { paySection }
            TextBox(label: "توضیحات", text: $notes, lines: 2)
        }
        .onAppear(perform: fill)
        .onChange(of: party) { _, _ in autoDue() }
        .onChange(of: date) { _, _ in autoDue() }
    }

    @ViewBuilder private var partyAndDates: some View {
        PartyRow(label: isPurchase ? "تامین‌کننده" : "مشتری", partyId: $party,
                 filter: { isPurchase ? $0.isSupplier : $0.isCustomer },
                 newKind: isPurchase ? "supplier" : "customer")
        DateRow(label: "تاریخ", iso: $date)
        OptionalDateRow(label: isQuote ? "اعتبار تا" : isPurchase ? "سررسید پرداخت (اعتباری)" : "مهلت پرداخت", iso: dueBinding)
        TextBox(label: isQuote ? "شماره پیش‌فاکتور (خالی = خودکار)" : "شماره فاکتور (خالی = خودکار)", text: $number, keyboard: .asciiCapable)
        if !isPurchase && !isQuote {
            MenuRow(label: "پول به حساب چه کسی واریز می‌شود؟", options: model.partners.map { ($0.id, $0.name) }, selection: receiverBinding)
        }
    }

    private var dueBinding: Binding<String?> {
        Binding(get: { due }, set: { due = $0; dueTouched = true })
    }

    private var receiverBinding: Binding<Int> {
        Binding(get: { receiver ?? model.selfPartner?.id ?? 0 }, set: { receiver = $0 })
    }

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("اقلام").ff(.headline, .bold).foregroundStyle(Theme.ink)
            if loadingItems { ProgressView().frame(maxWidth: .infinity) }
            ForEach($items) { $item in
                ItemCard(item: $item, showCost: isSale, priceLabel: isPurchase ? "قیمت خرید واحد" : "قیمت واحد",
                         canDelete: items.count > 1) { remove(item.id) }
            }
            Button {
                items.append(ItemDraft())
            } label: {
                Label("افزودن ردیف", systemImage: "plus")
            }
            .buttonStyle(SoftButtonStyle(full: true))
        }
    }

    private func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    private var totalsSection: some View {
        let t = totals
        return Card(spacing: 10) {
            Text(isQuote ? "جمع پیش‌فاکتور" : "جمع فاکتور").ff(.headline, .bold).foregroundStyle(Theme.ink)
            InfoRow(title: "جمع اقلام", value: Fmt.money(t.subtotal))
            AmountBox(label: "تخفیف", value: $discount, words: false)
            NumberBox(label: "مالیات / ارزش افزوده", value: $tax, suffix: "٪")
            if t.tax > 0 { InfoRow(title: "مبلغ مالیات", value: Fmt.money(t.tax)) }
            Divider()
            HStack {
                Text("مبلغ قابل پرداخت").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Money(value: t.total, style: .title3)
            }
            if isSale && t.cost > 0 {
                InfoRow(title: isQuote ? "سود پیش‌بینی‌شده" : "سود این فاکتور", value: Fmt.money(t.profit))
            }
        }
    }

    private var paySection: some View {
        Card(spacing: 10) {
            Text(isPurchase ? "پرداخت همزمان" : "دریافت همزمان").ff(.headline, .bold).foregroundStyle(Theme.ink)
            Text("اگر بخشی یا همه مبلغ همین الان \(isPurchase ? "پرداخت" : "دریافت") شده وارد کنید؛ وگرنه \(isPurchase ? "اعتباری (بدهی شما)" : "نسیه (طلب شما)") ثبت می‌شود.")
                .ff(.caption)
                .foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                Button("کل مبلغ") { payNow = totals.total }.buttonStyle(SoftButtonStyle())
                Button("هیچ") { payNow = 0 }.buttonStyle(SoftButtonStyle(color: Theme.muted))
            }
            AmountBox(label: "مبلغ", value: $payNow)
            if payNow > 0 {
                MenuRow(label: "روش", options: Labels.methods.filter { $0.0 != "cheque" }, selection: $payMethod)
            }
        }
    }

    private func autoDue() {
        guard ready, !dueTouched, !isQuote, let days = model.party(party)?.creditDays, days > 0 else { return }
        due = Jalali.addDays(date, Int(days))
    }

    private func fill() {
        guard !ready else { return }
        kind = seed.kind
        party = seed.partyId
        receiver = model.selfPartner?.id
        if let inv = seed.editing {
            kind = inv.isQuote ? "quote" : inv.kind
            party = inv.partyId
            date = inv.date
            due = inv.dueDate
            dueTouched = true
            number = inv.number ?? ""
            receiver = inv.receiverPartnerId ?? receiver
            discount = inv.discount ?? 0
            tax = inv.taxPercent ?? 0
            notes = inv.notes ?? ""
            if let rows = inv.items { apply(rows) } else { loadItems(inv) }
        } else {
            if isQuote { due = Jalali.addDays(Jalali.todayIso, 7) }
        }
        ready = true
        autoDue()
    }

    private func apply(_ rows: [LineItem]) {
        items = rows.map { ItemDraft(description: $0.description, quantity: $0.quantity, unitPrice: $0.unitPrice, unitCost: $0.unitCost ?? 0) }
        if items.isEmpty { items = [ItemDraft()] }
    }

    private func loadItems(_ inv: Invoice) {
        loadingItems = true
        Task {
            defer { loadingItems = false }
            do {
                let detail: Invoice = try await model.get(inv.isQuote ? "/quotes/\(inv.id)" : "/invoices/\(inv.id)")
                apply(detail.items ?? [])
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func save() async {
        hideKeyboard()
        error = nil
        guard let party else { error = "طرف حساب را انتخاب کنید"; return }
        let rows = items.filter { !$0.description.trimmingCharacters(in: .whitespaces).isEmpty || $0.unitPrice != 0 }
        guard !rows.isEmpty else { error = "حداقل یک ردیف وارد کنید"; return }
        guard rows.allSatisfy({ !$0.description.trimmingCharacters(in: .whitespaces).isEmpty }) else { error = "شرح همه ردیف‌ها را وارد کنید"; return }
        guard rows.allSatisfy({ $0.quantity > 0 }) else { error = "تعداد باید بیشتر از صفر باشد"; return }
        busy = true
        defer { busy = false }
        let lines: [[String: Any]] = rows.map { ["description": $0.description, "quantity": $0.quantity, "unit_price": $0.unitPrice, "unit_cost": $0.unitCost] }
        var body: [String: Any?] = ["party_id": party, "date": date, "due_date": due, "number": number,
                                    "discount": discount, "tax_percent": tax, "notes": notes, "items": lines]
        if !isQuote {
            body["kind"] = kind
            body["receiver_partner_id"] = isPurchase ? nil : receiver
            if editingId == nil {
                body["pay_now"] = payNow
                body["pay_method"] = payMethod
            }
        }
        let base = isQuote ? "/quotes" : "/invoices"
        do {
            if let id = editingId {
                try await model.send("PUT", "\(base)/\(id)", body)
                model.changed("ذخیره شد")
                dismiss()
            } else {
                let r = try await model.send("POST", base, body)
                model.changed(isQuote ? "پیش‌فاکتور ذخیره شد" : "فاکتور ذخیره شد")
                dismiss()
                if let id = r.id { model.open(isQuote ? .quote(id) : .invoice(id)) }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One line of an invoice.
struct ItemCard: View {
    @Binding var item: ItemDraft
    let showCost: Bool
    let priceLabel: String
    let canDelete: Bool
    let onDelete: () -> Void

    var body: some View {
        Card(spacing: 8) {
            TextBox(label: "شرح کالا / خدمات", text: $item.description, placeholder: "مثلاً سوییچ سیسکو ۲۴ پورت")
            HStack(alignment: .top, spacing: 8) {
                NumberBox(label: "تعداد", value: $item.quantity).frame(width: 96)
                AmountBox(label: priceLabel, value: $item.unitPrice, words: false)
            }
            if showCost {
                AmountBox(label: "قیمت خرید (برای سود)", value: $item.unitCost, words: false)
            }
            HStack {
                Text("جمع ردیف").ff(.caption).foregroundStyle(Theme.muted)
                Text(Fmt.money(item.lineTotal)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                if canDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash").font(.footnote).foregroundStyle(Theme.red)
                    }
                    .accessibilityLabel("حذف ردیف")
                }
            }
        }
    }
}
