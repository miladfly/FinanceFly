import SwiftUI

struct PaymentsScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<[Payment]>()
    @State private var direction = "all"
    @State private var partner = 0
    @State private var query = ""
    @State private var removing: Payment?
    @State private var export: ExportFile?

    var body: some View {
        Screen(refresh: { await load() }) {
            HStack(spacing: 8) {
                Button { model.sheet = .payment(PaymentSeed(direction: "in")) } label: { Label("ثبت دریافتی", systemImage: "arrow.down") }
                    .buttonStyle(FilledButtonStyle(color: Theme.green, ink: .white))
                Button { model.sheet = .payment(PaymentSeed(direction: "out")) } label: { Label("ثبت پرداختی", systemImage: "arrow.up") }
                    .buttonStyle(SoftButtonStyle(color: Theme.red, full: true))
            }
            Loaded(loader: data, retry: load) { list in content(list) }
        }
        .pageTitle("دریافت و پرداخت")
        .task(id: model.version) { await load() }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
        .confirmationDialog("این تراکنش حذف شود؟", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { p in
            Button("حذف", role: .destructive) { Task { await delete(p) } }
            Button("انصراف", role: .cancel) {}
        } message: { p in
            Text((p.settlementsCount ?? 0) > 0 ? "تسویه شرکای ثبت‌شده همراه آن هم حذف می‌شود." : Fmt.rtl("\(p.partyName ?? "") · \(Fmt.money(p.amount))"))
        }
    }

    private func load() async {
        await data.load { try await model.get("/payments") }
    }

    private func filtered(_ list: [Payment]) -> [Payment] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return list.filter { r in
            if direction != "all" && r.direction != direction { return false }
            if partner != 0 && r.partnerId != partner { return false }
            if q.isEmpty { return true }
            let text = "\(r.partyName ?? "") \(r.reference ?? "") \(r.notes ?? "") \(r.invoiceNumber ?? "")"
            return text.localizedCaseInsensitiveContains(q)
        }
    }

    @ViewBuilder
    private func content(_ list: [Payment]) -> some View {
        let rows = filtered(list)
        Segmented(options: [("all", "همه"), ("in", "دریافتی‌ها"), ("out", "پرداختی‌ها")], selection: $direction)
        stats(rows)
        HStack(spacing: 8) {
            SearchBox(text: $query)
            ChoiceMenu(title: "حساب", choices: [Choice(title: "همه حساب‌ها", checked: partner == 0) { partner = 0 }]
                + model.partners.map { p in Choice(title: "حساب \(p.name)", checked: partner == p.id) { partner = p.id } }) {
                Label(partner == 0 ? "همه" : (model.partner(partner)?.name ?? ""), systemImage: "creditcard")
                    .ff(.footnote, .semibold)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 42)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.border))
            }
        }
        if rows.isEmpty { EmptyState(icon: "wallet.pass", title: "تراکنشی پیدا نشد") }
        ForEach(rows) { p in PaymentRow(payment: p, onEdit: { edit(p) }, onDelete: { removing = p }) }
        if !rows.isEmpty {
            Button { exportCSV(rows) } label: { Label("خروجی اکسل", systemImage: "square.and.arrow.up") }
                .buttonStyle(SoftButtonStyle(full: true))
        }
    }

    private func stats(_ rows: [Payment]) -> some View {
        var totalIn = 0.0, totalOut = 0.0
        for r in rows where !r.bounced {
            if r.isIn { totalIn += r.amount } else { totalOut += r.amount }
        }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "جمع دریافتی", value: totalIn, color: Theme.green)
            StatTile(title: "جمع پرداختی", value: totalOut, color: Theme.red)
        }
    }

    private func edit(_ p: Payment) {
        model.sheet = .payment(PaymentSeed(direction: p.direction, partyId: p.partyId, editing: p))
    }

    private func delete(_ p: Payment) async {
        do {
            try await model.send("DELETE", "/payments/\(p.id)")
            model.changed("حذف شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    private func exportCSV(_ rows: [Payment]) {
        let data = CSV.make(["تاریخ", "نوع", "طرف حساب", "مبلغ", "روش", "حساب", "مرجع"], rows.map { r in
            [Fmt.date(r.date), r.isIn ? "دریافت" : "پرداخت", r.partyName ?? "", String(Int(r.amount)), Labels.method(r.method), r.partnerName ?? "", r.reference ?? ""]
        })
        export = ExportFile.write(data, name: "payments.csv")
    }
}

struct PaymentRow: View {
    @EnvironmentObject private var model: AppModel
    let payment: Payment
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let p = payment
        let color = p.isIn ? Theme.green : Theme.red
        Card(spacing: 7) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: p.isIn ? "arrow.down" : "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.12), in: Circle())
                RowButton {
                    model.open(.party(p.partyId))
                } content: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.partyName ?? "—").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                        Text(details(p)).ff(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 4)
                Text(Fmt.money(p.amount)).ff(.subheadline, .bold).foregroundStyle(p.bounced ? Theme.muted : color)
                    .strikethrough(p.bounced)
                ChoiceMenu(title: p.partyName ?? "تراکنش", choices: [
                    Choice(title: "ویرایش", icon: "pencil", action: onEdit),
                    Choice(title: "حذف", icon: "trash", destructive: true, action: onDelete),
                ]) {
                    Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 30, height: 30)
                }
                .accessibilityLabel("گزینه‌ها")
            }
            details
        }
    }

    /// «۱۴۰۵/۱۰/۰۴ · کارت به کارت · آرمان»
    private func details(_ p: Payment) -> String {
        let method = Labels.method(p.method).components(separatedBy: " / ")[0]
        return Fmt.rtl([Fmt.date(p.date), method, p.partnerName ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
    }

    private var appliedText: String {
        (payment.applied ?? []).map { a in
            if a.invoiceId == nil { return "علی‌الحساب" }
            if let key = a.periodKey { return Fmt.period(key) }
            return a.number ?? ""
        }.joined(separator: "، ")
    }

    @ViewBuilder private var details: some View {
        let applied = appliedText
        HStack(spacing: 6) {
            if payment.method == "cheque" { Badge(Labels.chequeStatus(payment.chequeStatus)) }
            if (payment.settlementsCount ?? 0) > 0 { Badge(Label2(text: "تسویه شد", tone: .violet)) }
            if !applied.isEmpty { Text("بابت \(applied)").ff(.caption).foregroundStyle(Theme.muted).lineLimit(2) }
        }
        if let notes = payment.notes, !notes.isEmpty {
            Text(Fmt.isolateNumbers(notes)).ff(.caption).foregroundStyle(Theme.muted)
        }
    }
}
