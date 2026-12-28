import SwiftUI

/// One invoice or pro-forma invoice.
struct InvoiceDetailScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let invoiceId: Int
    let isQuote: Bool
    @StateObject private var data = Loader<Invoice>()
    @State private var confirmDelete = false
    @State private var confirmConvert = false
    @State private var pdf: ExportFile?
    @State private var busy = false

    var body: some View {
        Screen(refresh: { await load() }) {
            Loaded(loader: data, retry: load) { inv in content(inv) }
        }
        .pageTitle(isQuote ? "پیش‌فاکتور" : "فاکتور")
        .toolbar {
            if let inv = data.value {
                ToolbarItem(placement: .primaryAction) {
                    Button("چاپ") { makePDF(inv) }
                }
            }
        }
        .task(id: model.version) { await load() }
        .sheet(item: $pdf) { file in PDFPreview(url: file.url) }
    }

    private func load() async {
        let path = isQuote ? "/quotes/\(invoiceId)" : "/invoices/\(invoiceId)"
        await data.load { try await model.get(path) }
    }

    private func makePDF(_ inv: Invoice) {
        let file = InvoicePDF.render(inv, settings: model.settings, currency: model.currency)
        pdf = file
    }

    @ViewBuilder
    private func content(_ inv: Invoice) -> some View {
        headerCard(inv)
        actions(inv)
        itemsCard(inv)
        totalsCard(inv)
        if isQuote {
            quoteCard(inv)
        } else {
            paymentsCard(inv)
            profitCard(inv)
        }
        if let notes = inv.notes, !notes.isEmpty {
            Card {
                Text("توضیحات").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                Text(Fmt.isolateNumbers(notes)).ff(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        deleteButton(inv)
    }

    private func headerCard(_ inv: Invoice) -> some View {
        Card(spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Labels.title(inv.kind)).ff(.title3, .bold).foregroundStyle(Theme.ink)
                    Text(Fmt.ltr(inv.number ?? "")).ff(.subheadline, .semibold).foregroundStyle(Theme.accent)
                }
                Spacer()
                Badge(isQuote ? Labels.quoteState(inv.state) : Labels.status(inv.status))
            }
            Divider()
            RowButton {
                model.open(.party(inv.partyId))
            } content: {
                InfoRow(title: inv.isPurchase ? "تامین‌کننده" : "مشتری", value: inv.partyName ?? inv.party?.name ?? "—")
            }
            InfoRow(title: "تاریخ", value: Fmt.longDate(inv.date))
            if let due = inv.dueDate { InfoRow(title: isQuote ? "اعتبار تا" : "سررسید", value: Fmt.longDate(due)) }
            if let key = inv.periodKey { InfoRow(title: "بابت", value: Fmt.period(key)) }
            if let r = inv.receiverName, !inv.isPurchase { InfoRow(title: "واریز به", value: r) }
        }
    }

    private func actions(_ inv: Invoice) -> some View {
        VStack(spacing: 8) {
            if !isQuote && !inv.isCancelled && inv.owed > 0 {
                Button(inv.isPurchase ? "ثبت پرداخت" : "ثبت دریافت") { pay(inv) }
                    .buttonStyle(FilledButtonStyle(color: Theme.peach, ink: Theme.navy))
            }
            HStack(spacing: 8) {
                Button { makePDF(inv) } label: { Label("چاپ و ارسال", systemImage: "printer") }
                    .buttonStyle(SoftButtonStyle(full: true))
                Button { model.sheet = .invoice(InvoiceSeed(kind: inv.kind, editing: inv)) } label: { Label("ویرایش", systemImage: "pencil") }
                    .buttonStyle(SoftButtonStyle(full: true))
            }
            if inv.isCancelled {
                Button("بازگرداندن صورتحساب") { Task { await restore(inv) } }
                    .buttonStyle(FilledButtonStyle())
            }
        }
    }

    private func pay(_ inv: Invoice) {
        model.sheet = .payment(PaymentSeed(direction: inv.isPurchase ? "out" : "in", partyId: inv.partyId, invoiceId: inv.id,
                                           amount: inv.owed, partnerId: inv.receiverPartnerId))
    }

    private func itemsCard(_ inv: Invoice) -> some View {
        let items = inv.items ?? []
        return Card(spacing: 10) {
            Text("اقلام").ff(.headline, .bold).foregroundStyle(Theme.ink)
            ForEach(items.indices, id: \.self) { i in
                let it = items[i]
                VStack(alignment: .leading, spacing: 3) {
                    Text(it.description).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                    HStack {
                        Text(Fmt.rtl("\(Fmt.quantity(it.quantity)) × \(Fmt.money(it.unitPrice))")).ff(.caption).foregroundStyle(Theme.muted)
                        Spacer()
                        Text(Fmt.money(it.quantity * it.unitPrice)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    }
                }
                if i < items.count - 1 { Divider() }
            }
        }
    }

    private func totalsCard(_ inv: Invoice) -> some View {
        let subtotal = inv.subtotal ?? inv.total
        let discount = inv.discount ?? 0
        let tax = inv.total - (subtotal - discount)
        return Card(spacing: 8) {
            InfoRow(title: "جمع اقلام", value: Fmt.money(subtotal))
            if discount > 0 { InfoRow(title: "تخفیف", value: Fmt.money(discount)) }
            if tax > 0 { InfoRow(title: "مالیات \(Fmt.percent(inv.taxPercent ?? 0))٪", value: Fmt.money(tax)) }
            Divider()
            HStack {
                Text("مبلغ قابل پرداخت").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Money(value: inv.total, style: .title3)
            }
            if !isQuote && !inv.isCancelled {
                InfoRow(title: "پرداخت شده", value: Fmt.money(inv.paid ?? 0))
                InfoRow(title: "مانده", value: Fmt.money(inv.owed))
            }
        }
    }

    private func paymentsCard(_ inv: Invoice) -> some View {
        let payments = inv.payments ?? []
        return Card(spacing: 10) {
            Text(inv.isPurchase ? "پرداخت‌ها" : "دریافت‌ها").ff(.headline, .bold).foregroundStyle(Theme.ink)
            if payments.isEmpty {
                Text("هنوز چیزی ثبت نشده.").ff(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(payments.indices, id: \.self) { i in
                let p = payments[i]
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.date(p.date)).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                        Text(Labels.method(p.method)).ff(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(Fmt.money(p.allocated ?? p.amount)).ff(.subheadline, .bold).foregroundStyle(Theme.green)
                }
            }
        }
    }

    @ViewBuilder
    private func profitCard(_ inv: Invoice) -> some View {
        if inv.kind == "sale" {
            let cost = (inv.items ?? []).reduce(0.0) { $0 + $1.quantity * ($1.unitCost ?? 0) }
            if cost > 0 {
                let subtotal = inv.subtotal ?? inv.total
                let tax = inv.total - (subtotal - (inv.discount ?? 0))
                let profit = inv.total - tax - cost
                Card {
                    InfoRow(title: "قیمت خرید اقلام", value: Fmt.money(cost))
                    InfoRow(title: "سود این فاکتور", value: Fmt.money(profit))
                }
            }
        }
        if let shares = inv.shares, !shares.isEmpty, inv.kind == "service" {
            Card(spacing: 8) {
                Text("سهم شرکا").ff(.headline, .bold).foregroundStyle(Theme.ink)
                ForEach(shares.indices, id: \.self) { i in
                    let s = shares[i]
                    InfoRow(title: "\(s.name ?? "—") · \(Fmt.percent(s.percent.value))٪", value: Fmt.money(inv.total * s.percent.value / 100))
                }
            }
        }
    }

    private func quoteCard(_ inv: Invoice) -> some View {
        Card(spacing: 10) {
            if inv.state == "converted" {
                Text("این پیش‌فاکتور به فاکتور فروش تبدیل شده است.").ff(.subheadline).foregroundStyle(Theme.muted)
                if let ref = inv.invoice {
                    Button("دیدن فاکتور \(Fmt.ltr(ref.number ?? ""))") { model.open(.invoice(ref.id)) }
                        .buttonStyle(SoftButtonStyle(full: true))
                }
            } else {
                Text("پاسخ مشتری").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Segmented(options: [("sent", "در انتظار"), ("accepted", "تأیید"), ("rejected", "رد")], selection: statusBinding(inv))
                Button("تبدیل به فاکتور فروش") { confirmConvert = true }
                    .buttonStyle(FilledButtonStyle(color: Theme.green, ink: .white))
                    .disabled(busy)
                    .confirmationDialog("برای این پیش‌فاکتور فاکتور فروش صادر شود؟", isPresented: $confirmConvert, titleVisibility: .visible) {
                        Button("صدور فاکتور") { Task { await convert(inv) } }
                        Button("انصراف", role: .cancel) {}
                    } message: {
                        Text("از این لحظه \(inv.partyName ?? "مشتری") مبلغ \(Fmt.money(inv.total)) بدهکار می‌شود.")
                    }
                let cost = (inv.items ?? []).reduce(0.0) { $0 + $1.quantity * ($1.unitCost ?? 0) }
                if cost > 0 {
                    let tax = inv.total - ((inv.subtotal ?? inv.total) - (inv.discount ?? 0))
                    InfoRow(title: "سود پیش‌بینی‌شده", value: Fmt.money(inv.total - tax - cost))
                }
            }
        }
    }

    private func statusBinding(_ inv: Invoice) -> Binding<String> {
        Binding(get: { inv.state == "draft" || inv.state == "expired" ? "sent" : (inv.state ?? "sent") },
                set: { value in Task { await setStatus(inv, value) } })
    }

    private func setStatus(_ inv: Invoice, _ value: String) async {
        do {
            try await model.send("PATCH", "/quotes/\(inv.id)/status", ["status": value])
            model.changed()
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    private func convert(_ inv: Invoice) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await model.send("POST", "/quotes/\(inv.id)/convert", [:])
            model.changed("فاکتور فروش صادر شد")
            if let id = r.invoiceId { model.open(.invoice(id)) }
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    private func restore(_ inv: Invoice) async {
        do {
            try await model.send("POST", "/invoices/\(inv.id)/restore")
            model.changed("بازگردانده شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    @ViewBuilder
    private func deleteButton(_ inv: Invoice) -> some View {
        if !inv.isCancelled {
            let isContract = inv.contractId != nil
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label(isQuote ? "حذف پیش‌فاکتور" : isContract ? "لغو صورتحساب" : "حذف فاکتور", systemImage: "trash")
            }
            .buttonStyle(SoftButtonStyle(color: Theme.red, full: true))
            .padding(.top, 6)
            .confirmationDialog(deleteQuestion(inv), isPresented: $confirmDelete, titleVisibility: .visible) {
                deleteChoices(inv)
            } message: {
                Text(deleteMessage(inv))
            }
        }
    }

    private func linkedPayments(_ inv: Invoice) -> [Payment] {
        (inv.payments ?? []).filter { $0.invoiceId == inv.id }
    }

    private func deleteQuestion(_ inv: Invoice) -> String {
        if isQuote { return "پیش‌فاکتور \(inv.number ?? "") حذف شود؟" }
        return inv.contractId != nil ? "صورتحساب لغو شود؟" : "فاکتور \(inv.number ?? "") حذف شود؟"
    }

    private func deleteMessage(_ inv: Invoice) -> String {
        if isQuote { return "این کار قابل بازگشت نیست." }
        if inv.contractId != nil { return "دیگر در بدهی مشتری حساب نمی‌شود. بعداً از همین صفحه قابل بازگردانی است." }
        let linked = linkedPayments(inv)
        if linked.isEmpty { return "فاکتور به مبلغ \(Fmt.money(inv.total)) برای همیشه حذف می‌شود." }
        let sum = linked.reduce(0.0) { $0 + $1.amount }
        return "\(Fmt.fa(linked.count)) \(inv.isPurchase ? "پرداخت" : "دریافت") (\(Fmt.money(sum))) برای این فاکتور ثبت شده. اگر فاکتور اشتباه بوده و پولی جابه‌جا نشده، همه را با هم حذف کنید."
    }

    @ViewBuilder
    private func deleteChoices(_ inv: Invoice) -> some View {
        if !isQuote && inv.contractId == nil && !linkedPayments(inv).isEmpty {
            Button("حذف فاکتور و \(inv.isPurchase ? "پرداخت" : "دریافت")ها", role: .destructive) { Task { await delete(inv, withPayments: true) } }
            Button("فقط حذف فاکتور", role: .destructive) { Task { await delete(inv, withPayments: false) } }
        } else {
            Button(inv.contractId != nil && !isQuote ? "لغو کن" : "حذف کن", role: .destructive) { Task { await delete(inv, withPayments: false) } }
        }
        Button("انصراف", role: .cancel) {}
    }

    private func delete(_ inv: Invoice, withPayments: Bool) async {
        do {
            if isQuote {
                try await model.send("DELETE", "/quotes/\(inv.id)")
            } else {
                try await model.send("DELETE", "/invoices/\(inv.id)\(withPayments ? "?with_payments=1" : "")")
            }
            model.changed(!isQuote && inv.contractId != nil ? "صورتحساب لغو شد" : "حذف شد")
            if isQuote || inv.contractId == nil { dismiss() }
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }
}
