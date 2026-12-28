import SwiftUI

struct PartiesScreen: View {
    @EnvironmentObject private var model: AppModel
    let initialFilter: String?
    @State private var filter: String?
    @State private var query = ""
    @State private var export: ExportFile?

    private var current: String { filter ?? initialFilter ?? "all" }

    private static let filters: [(String, String)] = [
        ("all", "همه"), ("customer", "مشتریان"), ("supplier", "تامین‌کنندگان"),
        ("debtor", "بدهکاران"), ("creditor", "بستانکاران"), ("archived", "بایگانی"),
    ]

    private var rows: [Party] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return model.parties.filter { p in
            if current == "archived" { if !p.isArchived { return false } } else if p.isArchived { return false }
            if current == "customer" && p.kind == "supplier" { return false }
            if current == "supplier" && p.kind == "customer" { return false }
            if current == "debtor" && (p.balance ?? 0) <= 0 { return false }
            if current == "creditor" && (p.balance ?? 0) >= 0 { return false }
            if q.isEmpty { return true }
            let text = "\(p.name) \(p.contactPerson ?? "") \(p.phone ?? "")"
            return text.localizedCaseInsensitiveContains(q) || Fmt.fa(text).localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        Screen(refresh: { await model.refreshBasics() }) {
            Button {
                model.sheet = .party(nil, kind: current == "supplier" ? "supplier" : "customer")
            } label: {
                Label("طرف حساب جدید", systemImage: "plus")
            }
            .buttonStyle(FilledButtonStyle())
            filterChips
            SearchBox(text: $query, placeholder: "جستجوی نام، تلفن...")
            if rows.isEmpty { EmptyState(icon: "building.2", title: "موردی پیدا نشد") }
            ForEach(rows) { p in row(p) }
            if !rows.isEmpty {
                Button { exportCSV() } label: { Label("خروجی اکسل", systemImage: "square.and.arrow.up") }
                    .buttonStyle(SoftButtonStyle(full: true))
            }
        }
        .pageTitle("مشتریان و تامین‌کنندگان")
        .task { await model.refreshBasics() }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(Self.filters, id: \.0) { f in
                    let on = current == f.0
                    Button {
                        Haptics.tap()
                        filter = f.0
                    } label: {
                        Text(f.1)
                            .ff(.footnote, on ? .bold : .medium)
                            .foregroundStyle(on ? Theme.onFill : Theme.ink)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(on ? Theme.fill : Theme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? .clear : Theme.border))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ p: Party) -> some View {
        let balance = p.balance ?? 0
        return RowButton {
            model.open(.party(p.id))
        } content: {
            HStack(spacing: 11) {
                Initial(name: p.name, color: p.kind == "supplier" ? Theme.seriesOut : Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).ff(.subheadline, .bold).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Text(Labels.partyKind(p.kind) + ((p.activeContracts ?? 0) > 0 ? " · \(Fmt.fa(p.activeContracts ?? 0)) قرارداد فعال" : ""))
                        .ff(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    if balance != 0 {
                        Text(Fmt.money(abs(balance))).ff(.subheadline, .bold).foregroundStyle(balance > 0 ? Theme.red : Theme.ink)
                        Badge(Label2(text: balance > 0 ? "بدهکار" : "بستانکار", tone: balance > 0 ? .red : .amber))
                    } else {
                        Badge(Label2(text: "تسویه", tone: .green))
                    }
                }
            }
            .padding(13)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
        }
    }

    private func exportCSV() {
        let data = CSV.make(["نام", "نوع", "تلفن", "مانده", "وضعیت"], rows.map { p in
            let b = p.balance ?? 0
            return [p.name, Labels.partyKind(p.kind), p.phone ?? "", String(Int(b)), b > 0 ? "بدهکار" : b < 0 ? "بستانکار" : "تسویه"]
        })
        export = ExportFile.write(data, name: "parties.csv")
    }
}

struct PartyDetailScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let partyId: Int
    @StateObject private var data = Loader<PartyDetail>()
    @State private var confirmDelete = false
    @State private var export: ExportFile?

    var body: some View {
        Screen(refresh: { await load() }) {
            Loaded(loader: data, retry: load) { detail in content(detail) }
        }
        .pageTitle(data.value?.party.name ?? "طرف حساب")
        .task(id: model.version) { await load() }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
    }

    private func load() async {
        await data.load { try await model.get("/parties/\(partyId)") }
    }

    @ViewBuilder
    private func content(_ d: PartyDetail) -> some View {
        let p = d.party
        let isCustomer = p.kind != "supplier"
        let isSupplier = p.kind != "customer"
        hero(p)
        actions(d, isCustomer: isCustomer, isSupplier: isSupplier)
        stats(p, isCustomer: isCustomer, isSupplier: isSupplier)
        if !d.contracts.isEmpty { contracts(d.contracts) }
        ledger(d)
        if let notes = p.notes, !notes.isEmpty {
            Card {
                Text("یادداشت").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                Text(Fmt.isolateNumbers(notes)).ff(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }

    private func hero(_ p: Party) -> some View {
        let balance = p.balance ?? 0
        var meta: [String] = [Labels.partyKind(p.kind)]
        if let c = p.contactPerson, !c.isEmpty { meta.append(c) }
        if let days = p.creditDays, days > 0 { meta.append("مهلت تسویه \(Fmt.fa(Int(days))) روز") }
        return VStack(alignment: .leading, spacing: 10) {
            Text(meta.joined(separator: " · ")).ff(.caption).foregroundStyle(.white.opacity(0.7))
            Text(balance > 0 ? "بدهکار به شما" : balance < 0 ? "شما بدهکارید (بستانکار)" : "حساب تسویه است")
                .ff(.subheadline, .semibold)
                .foregroundStyle(Theme.peach)
            Text(Fmt.money(abs(balance)) + " \(model.currency)").ff(.title, .bold, size: 28).foregroundStyle(.white)
            if let phone = p.phone, !phone.isEmpty, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                Link(destination: url) {
                    Label(Fmt.ltr(Fmt.fa(phone)), systemImage: "phone")
                        .ff(.footnote, .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.white.opacity(0.12), in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func actions(_ d: PartyDetail, isCustomer: Bool, isSupplier: Bool) -> some View {
        let p = d.party
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                if isCustomer {
                    Button("ثبت دریافت") { model.sheet = .payment(PaymentSeed(direction: "in", partyId: p.id)) }
                        .buttonStyle(FilledButtonStyle(color: Theme.green, ink: .white))
                }
                if isSupplier {
                    Button("ثبت پرداخت") { model.sheet = .payment(PaymentSeed(direction: "out", partyId: p.id)) }
                        .buttonStyle(FilledButtonStyle(color: Theme.red, ink: .white))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                if isCustomer {
                    action("فاکتور فروش", "cart") { model.sheet = .invoice(InvoiceSeed(kind: "sale", partyId: p.id)) }
                }
                if isSupplier {
                    action("فاکتور خرید", "shippingbox") { model.sheet = .invoice(InvoiceSeed(kind: "purchase", partyId: p.id)) }
                }
                if isCustomer {
                    action("قرارداد جدید", "doc.badge.plus") { model.sheet = .contract(nil, partyId: p.id) }
                }
                action("صورت‌حساب", "printer") { export = StatementPDF.render(d, settings: model.settings, currency: model.currency) }
                action("ویرایش", "pencil") { model.sheet = .party(p, kind: p.kind) }
                action("حذف", "trash", color: Theme.red) { confirmDelete = true }
            }
            .confirmationDialog("طرف حساب حذف شود؟", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("حذف", role: .destructive) { Task { await delete() } }
                Button("انصراف", role: .cancel) {}
            } message: {
                Text("اگر تراکنشی داشته باشد بایگانی می‌شود؛ در غیر این صورت حذف می‌شود.")
            }
        }
    }

    private func action(_ title: String, _ icon: String, color: Color = Theme.accent, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(title, systemImage: icon).lineLimit(1).minimumScaleFactor(0.75) }
            .buttonStyle(SoftButtonStyle(color: color, full: true))
    }

    @ViewBuilder
    private func stats(_ p: Party, isCustomer: Bool, isSupplier: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            if isCustomer {
                StatTile(title: "جمع فروش و خدمات", value: p.sold ?? 0)
                StatTile(title: "دریافت شده", value: p.received ?? 0, color: Theme.green)
            }
            if isSupplier {
                StatTile(title: "جمع خرید", value: p.bought ?? 0)
                StatTile(title: "پرداخت شده", value: p.paid ?? 0, color: Theme.red)
            }
        }
    }

    private func contracts(_ list: [PartyContract]) -> some View {
        Card(spacing: 10) {
            Text("قراردادها").ff(.headline, .bold).foregroundStyle(Theme.ink)
            ForEach(list) { c in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                        Text("سررسید \(Fmt.fa(c.billingDay ?? 1))ام · از \(Fmt.date(c.startDate))").ff(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(Fmt.money(c.amount)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    Badge(Label2(text: c.active?.on == true ? "فعال" : "متوقف", tone: c.active?.on == true ? .green : .gray))
                }
            }
        }
    }

    private func ledger(_ d: PartyDetail) -> some View {
        let entries = Array(d.entries.reversed())
        return Card(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("گردش حساب").ff(.headline, .bold).foregroundStyle(Theme.ink)
                    Text("بدهکار: باید بپردازد · بستانکار: پرداخته").ff(.caption2).foregroundStyle(Theme.muted)
                }
                Spacer()
                if !entries.isEmpty {
                    Button("اکسل") { exportLedger(d) }.buttonStyle(SoftButtonStyle())
                }
            }
            if entries.isEmpty {
                Text("هنوز گردشی ندارد").ff(.subheadline).foregroundStyle(Theme.muted).padding(.top, 12)
            }
            ForEach(entries.indices, id: \.self) { i in
                Divider().padding(.vertical, 9)
                entryRow(entries[i])
            }
        }
    }

    private func entryRow(_ e: LedgerEntry) -> some View {
        let debit = e.debit
        let credit = e.credit
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                if e.type == "invoice", let id = e.id {
                    Button(e.title) { model.open(.invoice(id)) }.ff(.subheadline, .semibold).multilineTextAlignment(.leading)
                } else {
                    Text(e.title).ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                }
                Text(subtitle(e)).ff(.caption).foregroundStyle(Theme.muted)
                if let status = e.status { Badge(Labels.status(status)) }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                if debit != 0 { Text("+\(Fmt.money(debit))").ff(.subheadline, .bold).foregroundStyle(Theme.red) }
                if credit != 0 { Text("−\(Fmt.money(credit))").ff(.subheadline, .bold).foregroundStyle(Theme.green) }
                Text("مانده \(Fmt.money(abs(e.balance))) \(e.balance > 0 ? "بد" : e.balance < 0 ? "بس" : "")")
                    .ff(.caption2)
                    .foregroundStyle(Theme.muted)
            }
        }
        .opacity(e.bounced == true ? 0.5 : 1)
    }

    private func subtitle(_ e: LedgerEntry) -> String {
        var parts: [String] = []
        if e.type != "opening" { parts.append(Fmt.date(e.date)) }
        if e.type == "payment" {
            parts.append(Labels.method(e.method))
            if let r = e.reference, !r.isEmpty { parts.append(Fmt.ltr(r)) }
        }
        return parts.joined(separator: " · ")
    }

    private func exportLedger(_ d: PartyDetail) {
        let data = CSV.make(["تاریخ", "شرح", "بدهکار", "بستانکار", "مانده"], d.entries.map { e in
            [e.type == "opening" ? "" : Fmt.date(e.date), e.title, String(Int(e.debit)), String(Int(e.credit)), String(Int(e.balance))]
        })
        export = ExportFile.write(data, name: "ledger.csv")
    }

    private func delete() async {
        do {
            let r = try await model.send("DELETE", "/parties/\(partyId)")
            model.changed(r.archived == true ? "بایگانی شد" : "حذف شد")
            dismiss()
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }
}

struct PartyEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let party: Party?
    var kind: String
    var onSaved: ((Int) -> Void)? = nil

    @State private var ready = false
    @State private var kindValue = "customer"
    @State private var name = ""
    @State private var contact = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var nationalId = ""
    @State private var address = ""
    @State private var opening: Double = 0
    @State private var openingSign = 1
    @State private var creditDays: Double = 0
    @State private var notes = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        FormSheet(title: party == nil ? "طرف حساب جدید" : "ویرایش طرف حساب", busy: busy, error: error, onSave: { Task { await save() } }) {
            Segmented(options: [("customer", "مشتری"), ("supplier", "تامین‌کننده"), ("both", "هر دو")], selection: $kindValue)
            TextBox(label: "نام شرکت / شخص", text: $name)
            TextBox(label: "رابط / مسئول", text: $contact)
            TextBox(label: "تلفن", text: $phone, keyboard: .phonePad)
            TextBox(label: "ایمیل", text: $email, keyboard: .emailAddress)
            TextBox(label: "شناسه ملی / کد اقتصادی", text: $nationalId, keyboard: .numbersAndPunctuation)
            TextBox(label: "آدرس", text: $address, lines: 2)
            VStack(alignment: .leading, spacing: 8) {
                AmountBox(label: "مانده از قبل", value: $opening, words: true)
                Segmented(options: [(1, "او به من بدهکار است"), (-1, "من به او بدهکارم")], selection: $openingSign)
            }
            NumberBox(label: "مهلت تسویه (برای فاکتور اعتباری)", value: $creditDays, suffix: "روز")
            TextBox(label: "یادداشت", text: $notes, lines: 3)
        }
        .onAppear(perform: fill)
    }

    private func fill() {
        guard !ready else { return }
        ready = true
        kindValue = party?.kind ?? kind
        guard let p = party else { return }
        name = p.name
        contact = p.contactPerson ?? ""
        phone = p.phone ?? ""
        email = p.email ?? ""
        nationalId = p.nationalId ?? ""
        address = p.address ?? ""
        let value = p.openingBalance ?? 0
        opening = abs(value)
        openingSign = value < 0 ? -1 : 1
        creditDays = p.creditDays ?? 0
        notes = p.notes ?? ""
    }

    private func save() async {
        hideKeyboard()
        error = nil
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { error = "نام را وارد کنید"; return }
        busy = true
        defer { busy = false }
        let body: [String: Any?] = [
            "kind": kindValue, "name": trimmed, "contact_person": contact, "phone": phone, "email": email,
            "national_id": nationalId, "address": address, "opening_balance": opening * Double(openingSign),
            "credit_days": creditDays, "notes": notes,
        ]
        do {
            if let p = party {
                try await model.send("PUT", "/parties/\(p.id)", body)
                model.changed("ذخیره شد")
                await model.refreshBasics()
                onSaved?(p.id)
            } else {
                let r = try await model.send("POST", "/parties", body)
                model.changed("اضافه شد")
                await model.refreshBasics()
                if let id = r.id { onSaved?(id) }
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
