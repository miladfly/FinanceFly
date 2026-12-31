import SwiftUI

/// A Jalali month calendar, Saturday first.
struct JalaliPickerSheet: View {
    let title: String
    let selected: String?
    var allowClear = false
    let onPick: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year: Int
    @State private var month: Int

    init(title: String, selected: String?, allowClear: Bool = false, onPick: @escaping (String?) -> Void) {
        self.title = title
        self.selected = selected
        self.allowClear = allowClear
        self.onPick = onPick
        let j = selected.flatMap { Jalali.jdate($0) } ?? Jalali.today
        _year = State(initialValue: j.y)
        _month = State(initialValue: j.m)
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(spacing: 14) {
            Text(title).ff(.headline, .bold).padding(.top, 16)
            header
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Jalali.weekdayLetters[i]).ff(.caption, .bold).foregroundStyle(i == 6 ? Theme.red : Theme.muted)
                }
            }
            grid
            HStack(spacing: 10) {
                Button("امروز") { pick(Jalali.todayIso) }.buttonStyle(SoftButtonStyle(full: true))
                if allowClear {
                    Button("بدون تاریخ") { pick(nil) }.buttonStyle(SoftButtonStyle(color: Theme.muted, full: true))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .background(Theme.bg)
        .presentationDetents([.height(500)])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 10) {
            navButton("chevron.backward", "ماه قبل") { step(-1) }
            Spacer()
            ChoiceMenu(title: "ماه", choices: (1...12).map { m in Choice(title: Jalali.months[m - 1], checked: m == month) { month = m } }) {
                Text(Jalali.months[month - 1]).ff(.title3, .bold).foregroundStyle(Theme.ink)
            }
            ChoiceMenu(title: "سال", choices: yearRange.map { y in Choice(title: Fmt.fa(y), checked: y == year) { year = y } }) {
                Text(Fmt.fa(year)).ff(.title3, .bold).foregroundStyle(Theme.accent)
            }
            Spacer()
            navButton("chevron.forward", "ماه بعد") { step(1) }
        }
    }

    private var yearRange: [Int] {
        let now = Jalali.today.y
        return Array((now - 8)...(now + 6))
    }

    private func navButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .background(Theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.border))
        }
        .accessibilityLabel(label)
    }

    private func step(_ n: Int) {
        let r = Jalali.addMonths(year, month, n)
        year = r.y
        month = r.m
    }

    private var cells: [Int] {
        let first = Jalali.weekdayIndex(dayNumber: Jalali.dayNumber(JDate(y: year, m: month, d: 1)))
        let len = Jalali.monthLength(year, month)
        return Array(repeating: 0, count: first) + Array(1...len)
    }

    private var grid: some View {
        let list = cells
        let today = Jalali.todayIso
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(list.indices, id: \.self) { i in
                if list[i] == 0 {
                    Color.clear.frame(height: 38)
                } else {
                    dayCell(list[i], today: today)
                }
            }
        }
    }

    private func dayCell(_ d: Int, today: String) -> some View {
        let iso = Jalali.iso(JDate(y: year, m: month, d: d))
        let on = iso == selected
        return Button {
            pick(iso)
        } label: {
            Text(Fmt.fa(d))
                .ff(.body, on ? .bold : .regular)
                .frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(on ? Theme.onFill : Theme.ink)
                .background {
                    if on {
                        Circle().fill(Theme.fill)
                    } else if iso == today {
                        Circle().strokeBorder(Theme.peachStrong, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func pick(_ iso: String?) {
        Haptics.tap()
        onPick(iso)
        dismiss()
    }
}

struct DateRow: View {
    let label: String
    @Binding var iso: String
    @State private var open = false

    var body: some View {
        SelectRow(label: label, value: Fmt.longDate(iso), icon: "calendar") { open = true }
            .sheet(isPresented: $open) {
                JalaliPickerSheet(title: label, selected: iso) { if let v = $0 { iso = v } }
            }
    }
}

struct OptionalDateRow: View {
    let label: String
    @Binding var iso: String?
    var emptyText = "ندارد"
    @State private var open = false

    var body: some View {
        SelectRow(label: label, value: iso.map { Fmt.longDate($0) }, placeholder: emptyText, icon: "calendar") { open = true }
            .sheet(isPresented: $open) {
                JalaliPickerSheet(title: label, selected: iso, allowClear: true) { iso = $0 }
            }
    }
}
