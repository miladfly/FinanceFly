import SwiftUI

struct ChequesScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var data = Loader<[Payment]>()
    @State private var tab = "pending"

    var body: some View {
        Screen(refresh: { await load() }) {
            Loaded(loader: data, retry: load) { list in content(list) }
        }
        .pageTitle("چک‌ها")
        .task(id: model.version) { await load() }
    }

    private func load() async {
        await data.load { try await model.get("/payments?method=cheque") }
    }

    @ViewBuilder
    private func content(_ list: [Payment]) -> some View {
        let pending = list.filter { $0.chequeStatus == "pending" }
        let rows = list.filter { tab == "all" || $0.chequeStatus == tab }
            .sorted { ($0.chequeDueDate ?? $0.date) < ($1.chequeDueDate ?? $1.date) }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "دریافتی در جریان", value: pending.filter { $0.isIn }.reduce(0) { $0 + $1.amount }, color: Theme.green)
            StatTile(title: "پرداختی در جریان", value: pending.filter { !$0.isIn }.reduce(0) { $0 + $1.amount }, color: Theme.red)
        }
        Segmented(options: [("pending", "در جریان"), ("cleared", "وصول"), ("bounced", "برگشتی"), ("all", "همه")], selection: $tab)
        if rows.isEmpty {
            EmptyState(icon: "doc.text", title: "چکی در این بخش نیست", message: "هنگام ثبت دریافت یا پرداخت، روش «چک» را انتخاب کنید.")
        }
        ForEach(rows) { p in card(p) }
    }

    private func card(_ p: Payment) -> some View {
        Card(spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: p.isIn ? "arrow.down" : "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(p.isIn ? Theme.green : Theme.red)
                    .frame(width: 34, height: 34)
                    .background((p.isIn ? Theme.green : Theme.red).opacity(0.12), in: Circle())
                RowButton {
                    model.open(.party(p.partyId))
                } content: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.partyName ?? "—").ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                        Text(numberAndBank(p)).ff(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.money(p.amount)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    Badge(Labels.chequeStatus(p.chequeStatus))
                }
            }
            HStack {
                Text("سررسید \(p.chequeDueDate.map { Fmt.date($0) } ?? "—")").ff(.caption, .semibold).foregroundStyle(Theme.ink)
                if p.chequeStatus == "pending", let due = p.chequeDueDate { countdown(due) }
                Spacer()
            }
            HStack(spacing: 8) {
                if p.chequeStatus != "cleared" {
                    Button("وصول شد") { Task { await setStatus(p, "cleared") } }.buttonStyle(SoftButtonStyle(color: Theme.green, full: true))
                }
                if p.chequeStatus != "bounced" {
                    Button("برگشت خورد") { Task { await setStatus(p, "bounced") } }.buttonStyle(SoftButtonStyle(color: Theme.red, full: true))
                }
                if p.chequeStatus != "pending" {
                    Button("در جریان") { Task { await setStatus(p, "pending") } }.buttonStyle(SoftButtonStyle(color: Theme.muted, full: true))
                }
            }
        }
    }

    private func numberAndBank(_ p: Payment) -> String {
        let number = (p.chequeNumber ?? "").isEmpty ? "بدون شماره" : "چک \(Fmt.ltr(p.chequeNumber ?? ""))"
        return [number, p.chequeBank ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func countdown(_ due: String) -> some View {
        let days = Jalali.daysBetween(Jalali.todayIso, due)
        let text = days < 0 ? "\(Fmt.fa(-days)) روز گذشته" : days == 0 ? "امروز" : "\(Fmt.fa(days)) روز مانده"
        return Text(text).ff(.caption).foregroundStyle(days < 0 ? Theme.red : Theme.muted)
    }

    private func setStatus(_ p: Payment, _ status: String) async {
        do {
            try await model.send("PATCH", "/payments/\(p.id)/cheque", ["status": status])
            model.changed("وضعیت چک به‌روز شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }
}
