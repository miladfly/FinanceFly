import Foundation

enum Fmt {
    private static let persianDigits: [Character] = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]

    /// Latin digits to Persian digits.
    static func fa(_ s: String) -> String {
        String(s.map { ch -> Character in
            if let v = ch.wholeNumberValue, ch.isASCII { return persianDigits[v] }
            return ch
        })
    }

    static func fa(_ n: Int) -> String { fa(String(n)) }

    /// Persian / Arabic digits to Latin, then keep digits, dot and minus.
    static func parseNumber(_ s: String) -> Double {
        var out = ""
        for ch in s {
            if let i = persianDigits.firstIndex(of: ch) { out.append(String(i)); continue }
            if let v = ch.wholeNumberValue { out.append(String(v)); continue }
            if ch == "." || ch == "-" || ch == "٫" { out.append(ch == "٫" ? "." : ch) }
        }
        return Double(out) ?? 0
    }

    private static func grouped(_ n: Int) -> String {
        let digits = String(n.magnitude)
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + out
    }

    /// What was typed into an amount field, with thousands separators.
    static func grouped(_ typed: String) -> String { typed.isEmpty ? "" : money(parseNumber(typed)) }

    /// ۱۱۰,۰۰۰,۰۰۰
    static func money(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        return fa(grouped(Int(v.rounded())))
    }

    /// «۶۸ میلیون», «۷.۵ میلیون», «۱.۲ میلیارد»
    static func compact(_ v: Double) -> String {
        let a = abs(v)
        func one(_ x: Double) -> String {
            var s = String(format: "%.1f", x)
            if s.hasSuffix(".0") { s.removeLast(2) }
            return fa(s)
        }
        if a >= 1e9 { return one(v / 1e9) + " میلیارد" }
        if a >= 1e6 { return one(v / 1e6) + " میلیون" }
        if a >= 1e3 { return fa(String(format: "%.0f", v / 1e3)) + " هزار" }
        return fa(Int(v.rounded()))
    }

    /// amount in words, e.g. «۱۲ میلیون و ۵۰۰ هزار»
    static func words(_ v: Double) -> String {
        var n = Int(abs(v).rounded())
        if n == 0 { return "" }
        var parts: [String] = []
        for (unit, word) in [(1_000_000_000, "میلیارد"), (1_000_000, "میلیون"), (1_000, "هزار")] where n >= unit {
            parts.append(fa(grouped(n / unit)) + " " + word)
            n %= unit
        }
        if n > 0 { parts.append(fa(grouped(n))) }
        return parts.joined(separator: " و ")
    }

    /// SwiftUI lays out a `Text` made only of interpolated values left to right. A right-to-left
    /// mark at the start keeps the Persian reading order; pass the result as a plain `String`.
    static func rtl(_ s: String) -> String { "\u{200F}" + s }

    private static let digitGroups = try? NSRegularExpression(pattern: "(?:[A-Za-z]{2} ?)?[0-9۰-۹]+(?:[ \\-–][0-9۰-۹]+)+")

    /// Isolates card, account and phone numbers written in groups ("6037-9975-…") inside free text,
    /// which would otherwise be drawn with the groups in reverse order in a Persian line.
    static func isolateNumbers(_ s: String) -> String {
        guard let re = digitGroups else { return s }
        var out = s
        for match in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let range = Range(match.range, in: out) else { continue }
            let found = String(out[range])
            let digits = found.filter { $0.isNumber }.count
            let groups = found.split(whereSeparator: { " -–".contains($0) }).count
            let phone = (found.hasPrefix("0") || found.hasPrefix("۰")) && digits >= 7
            if groups >= 3 || digits >= 9 || phone { out.replaceSubrange(range, with: ltr(found)) }
        }
        return out
    }

    /// Keep numbers, codes and phone numbers in their left-to-right order inside Persian text.
    static func ltr(_ s: String) -> String { "\u{2066}" + s + "\u{2069}" }

    /// 57.142857 -> «۵۷.۱۴»
    static func percent(_ v: Double) -> String {
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return fa(s)
    }

    /// quantity: no trailing zeros
    static func quantity(_ v: Double) -> String { percent(v) }

    /// ۱۴۰۵/۰۹/۰۱
    static func date(_ iso: String?) -> String {
        guard let iso, let j = Jalali.jdate(iso) else { return "—" }
        return fa(String(format: "%04d/%02d/%02d", j.y, j.m, j.d))
    }

    /// ۱ آذر ۱۴۰۵
    static func longDate(_ iso: String?) -> String {
        guard let iso, let j = Jalali.jdate(iso) else { return "—" }
        return "\(fa(j.d)) \(Jalali.months[j.m - 1]) \(fa(j.y))"
    }

    /// «دوشنبه ۷ دی»
    static func dayAndMonth(_ iso: String) -> String {
        guard let n = Jalali.dayNumber(iso: iso) else { return "" }
        let j = Jalali.date(fromDayNumber: n)
        return "\(Jalali.weekdayNames[Jalali.weekdayIndex(dayNumber: n)])، \(fa(j.d)) \(Jalali.months[j.m - 1]) \(fa(j.y))"
    }

    /// «دی ۱۴۰۵»
    static func period(_ key: String) -> String {
        guard let k = Jalali.split(periodKey: key) else { return key }
        return "\(Jalali.months[k.m - 1]) \(fa(k.y))"
    }

    static func monthName(_ key: String) -> String {
        guard let k = Jalali.split(periodKey: key) else { return key }
        return Jalali.months[k.m - 1]
    }

    /// The months a contract bill pays for: «آبان», or «مهر تا آذر» for longer periods.
    static func workMonths(_ key: String, interval: Int = 1, year: Int? = nil) -> String {
        guard let k = Jalali.split(periodKey: key) else { return key }
        func name(_ y: Int, _ m: Int) -> String {
            y == year ? Jalali.months[m - 1] : "\(Jalali.months[m - 1]) \(fa(y))"
        }
        if interval <= 1 { return name(k.y, k.m) }
        let last = Jalali.addMonths(k.y, k.m, interval - 1)
        return "\(name(k.y, k.m)) تا \(name(last.y, last.m))"
    }
}
