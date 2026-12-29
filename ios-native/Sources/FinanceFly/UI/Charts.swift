import SwiftUI

/// Collection ring: how much of the month is in.
struct Ring: View {
    let progress: Double?
    var size: CGFloat = 108

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.13), lineWidth: 11)
            if let progress, progress > 0 {
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(Theme.peach, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .environment(\.layoutDirection, .leftToRight)
            }
            VStack(spacing: 0) {
                Text(progress.map { "\(Fmt.fa(Int(($0 * 100).rounded())))٪" } ?? "—")
                    .ff(.title2, .bold)
                    .foregroundStyle(.white)
                Text("وصول شده").ff(.caption2).foregroundStyle(.white.opacity(0.65))
            }
        }
        .frame(width: size, height: size)
        .padding(6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.map { "\(Int(($0 * 100).rounded())) درصد وصول شده" } ?? "سررسیدی نیست")
    }
}

/// Two amounts per month (received and paid unless named otherwise). Tap a month for its numbers.
struct MonthBars: View {
    let points: [ChartPoint]
    var inLabel = "دریافتی"
    /// nil shows the first amount only
    var outLabel: String? = "پرداختی"
    @State private var picked: String?

    private var top: Double { max(points.map { max($0.inAmount, $0.out) }.max() ?? 0, 1) }
    private var current: ChartPoint? { points.first { $0.key == picked } ?? points.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let current {
                HStack(spacing: 14) {
                    Text(Fmt.period(current.key)).ff(.subheadline, .bold).foregroundStyle(Theme.ink)
                    Spacer()
                    legend(inLabel, Theme.seriesIn, current.inAmount)
                    if let outLabel { legend(outLabel, Theme.seriesOut, current.out) }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(points, id: \.key) { p in column(p) }
            }
            .frame(height: 140)
        }
    }

    private func legend(_ name: String, _ color: Color, _ value: Double) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).ff(.caption2).foregroundStyle(Theme.muted)
                Text(Fmt.compact(value)).ff(.caption, .bold).foregroundStyle(Theme.ink)
            }
        }
    }

    private func column(_ p: ChartPoint) -> some View {
        let on = p.key == current?.key
        return Button {
            Haptics.tap()
            picked = p.key
        } label: {
            VStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 2) {
                    bar(p.inAmount, Theme.seriesIn)
                    if outLabel != nil { bar(p.out, Theme.seriesOut) }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                Text(Jalali.months[p.jm - 1])
                    .ff(.caption2, on ? .bold : .regular)
                    .foregroundStyle(on ? Theme.ink : Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(on ? Theme.surface2 : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Jalali.months[p.jm - 1]): \(inLabel) \(Fmt.money(p.inAmount))" + (outLabel.map { "، \($0) \(Fmt.money(p.out))" } ?? ""))
    }

    private func bar(_ value: Double, _ color: Color) -> some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 4)
                    .fill(color)
                    .frame(height: value > 0 ? max(3, g.size.height * value / top) : 2)
                    .opacity(value > 0 ? 1 : 0.25)
            }
        }
        .frame(maxWidth: 14)
    }
}

/// Thin bar with one segment per partner.
struct ShareBar: View {
    let parts: [(Color, Double)]

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    Capsule().fill(parts[i].0).frame(width: max(4, (g.size.width - CGFloat(parts.count - 1) * 2) * parts[i].1 / 100))
                }
            }
        }
        .frame(height: 7)
    }
}
