import Foundation

/// Jalali (Persian) calendar, ported from jalaali-js so the app and the server always agree on dates.
/// Days are Julian day numbers; the server's dates are Gregorian "yyyy-MM-dd" strings.
struct JDate: Equatable, Hashable {
    var y: Int
    var m: Int
    var d: Int
}

enum Jalali {
    static let months = ["فروردین", "اردیبهشت", "خرداد", "تیر", "مرداد", "شهریور", "مهر", "آبان", "آذر", "دی", "بهمن", "اسفند"]
    /// Saturday first
    static let weekdayLetters = ["ش", "ی", "د", "س", "چ", "پ", "ج"]
    static let weekdayNames = ["شنبه", "یکشنبه", "دوشنبه", "سه‌شنبه", "چهارشنبه", "پنجشنبه", "جمعه"]

    // MARK: conversions

    private static let breaks = [-61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178]

    private static func jalCal(_ jy: Int) -> (leap: Int, gy: Int, march: Int) {
        let gy = jy + 621
        var leapJ = -14
        var jp = breaks[0]
        var jump = 0
        for i in 1..<breaks.count {
            let jm = breaks[i]
            jump = jm - jp
            if jy < jm { break }
            leapJ += (jump / 33) * 8 + (jump % 33) / 4
            jp = jm
        }
        var n = jy - jp
        leapJ += (n / 33) * 8 + (n % 33 + 3) / 4
        if jump % 33 == 4 && jump - n == 4 { leapJ += 1 }
        let leapG = gy / 4 - ((gy / 100 + 1) * 3) / 4 - 150
        let march = 20 + leapJ - leapG
        if jump - n < 6 { n = n - jump + ((jump + 4) / 33) * 33 }
        var leap = ((n + 1) % 33 - 1) % 4
        if leap == -1 { leap = 4 }
        return (leap, gy, march)
    }

    static func dayNumber(gy: Int, gm: Int, gd: Int) -> Int {
        var d = ((gy + (gm - 8) / 6 + 100100) * 1461) / 4 + (153 * ((gm + 9) % 12) + 2) / 5 + gd - 34840408
        d = d - (((gy + 100100 + (gm - 8) / 6) / 100) * 3) / 4 + 752
        return d
    }

    static func gregorian(fromDayNumber jdn: Int) -> (y: Int, m: Int, d: Int) {
        var j = 4 * jdn + 139361631
        j = j + (((4 * jdn + 183187720) / 146097) * 3) / 4 * 4 - 3908
        let i = (j % 1461) / 4 * 5 + 308
        let gd = (i % 153) / 5 + 1
        let gm = ((i / 153) % 12) + 1
        let gy = j / 1461 - 100100 + (8 - gm) / 6
        return (gy, gm, gd)
    }

    static func dayNumber(_ j: JDate) -> Int {
        let r = jalCal(j.y)
        return dayNumber(gy: r.gy, gm: 3, gd: r.march) + (j.m - 1) * 31 - (j.m / 7) * (j.m - 7) + j.d - 1
    }

    static func date(fromDayNumber jdn: Int) -> JDate {
        let gy = gregorian(fromDayNumber: jdn).y
        var jy = gy - 621
        let r = jalCal(jy)
        let first = dayNumber(gy: gy, gm: 3, gd: r.march)
        var k = jdn - first
        if k >= 0 {
            if k <= 185 { return JDate(y: jy, m: 1 + k / 31, d: k % 31 + 1) }
            k -= 186
        } else {
            jy -= 1
            k += 179
            if r.leap == 1 { k += 1 }
        }
        return JDate(y: jy, m: 7 + k / 30, d: k % 30 + 1)
    }

    static func monthLength(_ y: Int, _ m: Int) -> Int {
        if m <= 6 { return 31 }
        if m <= 11 { return 30 }
        return jalCal(y).leap == 0 ? 30 : 29
    }

    // MARK: ISO strings

    static func dayNumber(iso: String) -> Int? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, p[0] > 1500, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        return dayNumber(gy: p[0], gm: p[1], gd: p[2])
    }

    static func iso(dayNumber jdn: Int) -> String {
        let g = gregorian(fromDayNumber: jdn)
        return String(format: "%04d-%02d-%02d", g.y, g.m, g.d)
    }

    static func jdate(_ iso: String) -> JDate? {
        dayNumber(iso: iso).map { date(fromDayNumber: $0) }
    }

    static func iso(_ j: JDate) -> String { iso(dayNumber: dayNumber(j)) }

    static var todayIso: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tehran") ?? TimeZone(secondsFromGMT: 12600)!
        let c = cal.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    static var today: JDate { jdate(todayIso)! }

    static func addDays(_ iso: String, _ n: Int) -> String {
        guard let d = dayNumber(iso: iso) else { return iso }
        return self.iso(dayNumber: d + n)
    }

    /// b - a in days
    static func daysBetween(_ a: String, _ b: String) -> Int {
        (dayNumber(iso: b) ?? 0) - (dayNumber(iso: a) ?? 0)
    }

    /// 0 = Saturday ... 6 = Friday
    static func weekdayIndex(dayNumber jdn: Int) -> Int { (jdn + 2) % 7 }

    static func addMonths(_ y: Int, _ m: Int, _ n: Int) -> (y: Int, m: Int) {
        let idx = y * 12 + m - 1 + n
        return (idx / 12, idx % 12 + 1)
    }

    // MARK: period keys ("1405-09")

    static func periodKey(_ y: Int, _ m: Int) -> String { String(format: "%04d-%02d", y, m) }

    static func split(periodKey key: String) -> (y: Int, m: Int)? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2, (1...12).contains(p[1]) else { return nil }
        return (p[0], p[1])
    }

    static func shift(periodKey key: String, by n: Int) -> String {
        guard let k = split(periodKey: key) else { return key }
        let r = addMonths(k.y, k.m, n)
        return periodKey(r.y, r.m)
    }
}
