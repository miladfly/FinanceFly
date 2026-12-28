import SwiftUI

private struct PartnersData: Decodable {
    var partners: [Partner] = []
    var settlements: [Settlement] = []
}

struct PartnersScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<PartnersData>()
    @State private var removingPartner: Partner?
    @State private var removingSettlement: Settlement?

    var body: some View {
        Screen(refresh: { await load() }) {
            HStack(spacing: 8) {
                Button { model.sheet = .settlement(SettlementSeed()) } label: { Label("ثبت تسویه", systemImage: "arrow.left.arrow.right") }
                    .buttonStyle(FilledButtonStyle())
                Button { model.sheet = .partner(nil) } label: { Label("شریک جدید", systemImage: "person.badge.plus") }
                    .buttonStyle(SoftButtonStyle(full: true))
            }
            Text("وقتی شرکتی پول قرارداد را به حساب یکی از شما واریز می‌کند، سهم هر شریک طبق درصد قرارداد حساب می‌شود. اگر کسی بیشتر از سهمش پول گرفته باشد، باید مابه‌التفاوت را به بقیه بدهد. بعد از جابه‌جایی پول، «ثبت تسویه» بزنید.")
                .ff(.caption)
                .foregroundStyle(Theme.muted)
                .padding(12)
                .background(Theme.peach.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Loaded(loader: data, retry: load) { d in content(d) }
        }
        .pageTitle("شرکا و تسهیم")
        .task(id: model.version) { await load() }
        .confirmationDialog("شریک حذف شود؟", isPresented: Binding(get: { removingPartner != nil }, set: { if !$0 { removingPartner = nil } }),
                            titleVisibility: .visible, presenting: removingPartner) { p in
            Button("حذف", role: .destructive) { Task { await delete("/partners/\(p.id)") } }
            Button("انصراف", role: .cancel) {}
        } message: { p in Text("«\(p.name)» حذف شود؟") }
        .confirmationDialog("این تسویه حذف شود؟", isPresented: Binding(get: { removingSettlement != nil }, set: { if !$0 { removingSettlement = nil } }),
                            titleVisibility: .visible, presenting: removingSettlement) { s in
            Button("حذف", role: .destructive) { Task { await delete("/settlements/\(s.id)") } }
            Button("انصراف", role: .cancel) {}
        } message: { s in Text("\(s.fromName ?? "") ← \(s.toName ?? "") · \(Fmt.money(s.amount))") }
    }

    private func load() async {
        await data.load {
            let partners: [Partner] = try await model.get("/partners")
            let settlements: [Settlement] = try await model.get("/settlements")
            return PartnersData(partners: partners, settlements: settlements)
        }
    }

    private func delete(_ path: String) async {
        do {
            try await model.send("DELETE", path)
            model.changed("حذف شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    @ViewBuilder
    private func content(_ d: PartnersData) -> some View {
        let me = d.partners.first { $0.isMe }
        ForEach(d.partners) { p in card(p, me: me) }
        history(d.settlements)
    }

    private func card(_ p: Partner, me: Partner?) -> some View {
        let net = p.net ?? 0
        return Card(spacing: 9) {
            HStack(spacing: 11) {
                Initial(name: p.name, color: Color(web: p.color) ?? Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(p.name).ff(.headline, .bold).foregroundStyle(Theme.ink)
                        if p.isMe { Badge(Label2(text: "خودم", tone: .blue)) }
                    }
                    Text("\(Fmt.fa(p.contracts ?? 0)) قرارداد فعال" + ((p.phone ?? "").isEmpty ? "" : " · \(Fmt.ltr(Fmt.fa(p.phone ?? "")))"))
                        .ff(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Menu {
                    Button { model.sheet = .partner(p) } label: { Label("ویرایش", systemImage: "pencil") }
                    if !p.isMe {
                        Button(role: .destructive) { removingPartner = p } label: { Label("حذف", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel("گزینه‌ها")
            }
            InfoRow(title: "سهم از دریافتی‌ها", value: Fmt.money(p.entitled ?? 0))
            InfoRow(title: "واریز شده به حسابش", value: Fmt.money(p.held ?? 0))
            InfoRow(title: "تسویه پرداختی", value: Fmt.money(p.settledOut ?? 0))
            InfoRow(title: "تسویه دریافتی", value: Fmt.money(p.settledIn ?? 0))
            HStack {
                Text(net > 0 ? "باید به بقیه بدهد" : net < 0 ? "از بقیه طلب دارد" : "حسابش صاف است ✓")
                    .ff(.subheadline, .bold)
                Spacer()
                if net != 0 { Text(Fmt.money(abs(net))).ff(.headline, .bold) }
            }
            .foregroundStyle(net > 0 ? Theme.red : net < 0 ? Theme.green : Theme.muted)
            .padding(11)
            .background((net > 0 ? Theme.red : net < 0 ? Theme.green : Theme.muted).opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if !p.isMe, net != 0, let me {
                Button(net > 0 ? "ثبت دریافت سهم از \(p.name)" : "ثبت پرداخت سهم به \(p.name)") { settle(p, me) }
                    .buttonStyle(SoftButtonStyle(full: true))
            }
        }
    }

    private func settle(_ p: Partner, _ me: Partner) {
        let net = p.net ?? 0
        let seed: SettlementSeed
        if net > 0 {
            let cap = min(net, max(-(me.net ?? 0), 0))
            seed = SettlementSeed(from: p.id, to: me.id, amount: cap > 0 ? cap : net)
        } else {
            seed = SettlementSeed(from: me.id, to: p.id, amount: -net)
        }
        model.sheet = .settlement(seed)
    }

    private func history(_ list: [Settlement]) -> some View {
        Card(spacing: 10) {
            Text("تاریخچه تسویه‌ها").ff(.headline, .bold).foregroundStyle(Theme.ink)
            if list.isEmpty { Text("هنوز تسویه‌ای ثبت نشده").ff(.subheadline).foregroundStyle(Theme.muted) }
            ForEach(list) { s in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(s.fromName ?? "—") به \(s.toName ?? "—")").ff(.subheadline, .semibold).foregroundStyle(Theme.ink)
                        Text(Fmt.date(s.date) + ((s.notes ?? "").isEmpty ? "" : " · \(s.notes ?? "")")).ff(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(Fmt.money(s.amount)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    Button { removingSettlement = s } label: { Image(systemName: "trash").font(.footnote).foregroundStyle(Theme.red).frame(width: 30, height: 30) }
                        .accessibilityLabel("حذف تسویه")
                }
            }
        }
    }
}

struct PartnerEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let partner: Partner?

    static let palette = ["#3b4a78", "#2f6fb5", "#b96a35", "#7a3e6d", "#0f7a78", "#4f6b3a", "#9a6a00", "#5b6478"]

    @State private var ready = false
    @State private var name = ""
    @State private var phone = ""
    @State private var card = ""
    @State private var color = palette[0]
    @State private var notes = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        FormSheet(title: partner == nil ? "شریک جدید" : "ویرایش شریک", busy: busy, error: error, onSave: { Task { await save() } }) {
            TextBox(label: "نام", text: $name)
            TextBox(label: "تلفن", text: $phone, keyboard: .phonePad)
            TextBox(label: "شماره کارت / شبا", text: $card, keyboard: .numbersAndPunctuation)
            FieldBox(label: "رنگ") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 10)], spacing: 10) {
                    ForEach(Self.palette, id: \.self) { c in
                        Button {
                            Haptics.tap()
                            color = c
                        } label: {
                            Circle()
                                .fill(Color(web: c) ?? .gray)
                                .frame(width: 32, height: 32)
                                .overlay {
                                    if color.lowercased() == c { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white) }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(c)
                    }
                }
            }
            TextBox(label: "یادداشت", text: $notes, lines: 2)
        }
        .onAppear(perform: fill)
    }

    private func fill() {
        guard !ready else { return }
        ready = true
        guard let p = partner else {
            color = Self.palette.randomElement() ?? Self.palette[0]
            return
        }
        name = p.name
        phone = p.phone ?? ""
        card = p.cardNumber ?? ""
        color = p.color ?? Self.palette[0]
        notes = p.notes ?? ""
    }

    private func save() async {
        hideKeyboard()
        error = nil
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { error = "نام را وارد کنید"; return }
        busy = true
        defer { busy = false }
        let body: [String: Any?] = ["name": trimmed, "phone": phone, "card_number": card, "color": color, "notes": notes]
        do {
            if let p = partner {
                try await model.send("PUT", "/partners/\(p.id)", body)
            } else {
                try await model.send("POST", "/partners", body)
            }
            model.changed("ذخیره شد")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SettlementEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let seed: SettlementSeed

    @State private var ready = false
    @State private var from = 0
    @State private var to = 0
    @State private var amount: Double = 0
    @State private var date = Jalali.todayIso
    @State private var notes = ""
    @State private var busy = false
    @State private var error: String?

    private var options: [(Int, String)] { model.partners.map { ($0.id, $0.name) } }

    var body: some View {
        FormSheet(title: "ثبت تسویه بین شرکا", saveTitle: "ثبت", busy: busy, error: error, onSave: { Task { await save() } }) {
            Text("وقتی یکی از شرکا سهم دیگری را به او پرداخت می‌کند.").ff(.caption).foregroundStyle(Theme.muted)
            MenuRow(label: "پرداخت‌کننده", options: options, selection: $from)
            MenuRow(label: "دریافت‌کننده", options: options, selection: $to)
            AmountBox(label: "مبلغ", value: $amount)
            DateRow(label: "تاریخ", iso: $date)
            TextBox(label: "توضیحات", text: $notes)
        }
        .onAppear(perform: fill)
    }

    private func fill() {
        guard !ready else { return }
        ready = true
        from = seed.from ?? 0
        to = seed.to ?? 0
        amount = seed.amount ?? 0
    }

    private func save() async {
        hideKeyboard()
        error = nil
        guard from != 0, to != 0, from != to else { error = "پرداخت‌کننده و دریافت‌کننده را مشخص کنید"; return }
        guard amount > 0 else { error = "مبلغ باید بیشتر از صفر باشد"; return }
        busy = true
        defer { busy = false }
        let body: [String: Any?] = ["from_partner_id": from, "to_partner_id": to, "amount": amount, "date": date, "notes": notes]
        do {
            try await model.send("POST", "/settlements", body)
            model.changed("تسویه ثبت شد")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
