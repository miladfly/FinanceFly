import UIKit

private let pageSize = CGSize(width: 595.2, height: 841.8) // A4 in points
private let margin: CGFloat = 30

private enum Ink {
    static let text = UIColor(red: 0.12, green: 0.15, blue: 0.25, alpha: 1)
    static let muted = UIColor(red: 0.40, green: 0.43, blue: 0.53, alpha: 1)
    static let line = UIColor(red: 0.87, green: 0.89, blue: 0.93, alpha: 1)
    static let soft = UIColor(red: 0.96, green: 0.96, blue: 0.98, alpha: 1)
    static let navy = UIColor(red: 0.176, green: 0.212, blue: 0.322, alpha: 1)
    static let peach = UIColor(red: 0.961, green: 0.765, blue: 0.627, alpha: 1)
    static let green = UIColor(red: 0.067, green: 0.502, blue: 0.310, alpha: 1)
    static let red = UIColor(red: 0.753, green: 0.204, blue: 0.114, alpha: 1)
}

/// Lays text out from right to left, page by page. The same code measures (no context) and draws.
private final class Canvas {
    private let context: UIGraphicsPDFRendererContext?
    private let scale: CGFloat
    private let paginate: Bool
    /// width and height of a page in layout units
    let width: CGFloat
    let height: CGFloat
    var y: CGFloat = 0
    private(set) var pages = 1

    init(context: UIGraphicsPDFRendererContext?, scale: CGFloat, paginate: Bool) {
        self.context = context
        self.scale = scale
        self.paginate = paginate
        width = (pageSize.width - margin * 2) / scale
        height = (pageSize.height - margin * 2) / scale
        startPage()
    }

    private func startPage() {
        guard let context else { return }
        context.beginPage()
        context.cgContext.translateBy(x: margin, y: margin)
        context.cgContext.scaleBy(x: scale, y: scale)
    }

    func newPage() {
        pages += 1
        y = 0
        startPage()
    }

    /// Start a new page if `h` more points do not fit on this one.
    @discardableResult
    func ensure(_ h: CGFloat) -> Bool {
        guard paginate, y > 0, y + h > height else { return false }
        newPage()
        return true
    }

    // MARK: drawing

    private func attributes(_ font: UIFont, _ color: UIColor, _ align: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .rightToLeft
        style.alignment = align
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = 1
        return [.font: font, .foregroundColor: color, .paragraphStyle: style]
    }

    func textHeight(_ s: String, width w: CGFloat, font: UIFont) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        let box = (Fmt.isolateNumbers(s) as NSString).boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                               attributes: attributes(font, Ink.text, .right), context: nil)
        return ceil(box.height)
    }

    /// Draws `s` in a box whose right edge is `right`; returns the height used.
    @discardableResult
    func text(_ s: String, right: CGFloat, top: CGFloat, width w: CGFloat, font: UIFont, color: UIColor = Ink.text,
              align: NSTextAlignment = .right) -> CGFloat {
        let h = textHeight(s, width: w, font: font)
        if context != nil && h > 0 {
            (Fmt.isolateNumbers(s) as NSString).draw(with: CGRect(x: right - w, y: top, width: w, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                 attributes: attributes(font, color, align), context: nil)
        }
        return h
    }

    func fill(_ rect: CGRect, color: UIColor, radius: CGFloat = 0) {
        guard context != nil else { return }
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
    }

    func stroke(_ rect: CGRect, color: UIColor, radius: CGFloat = 0, width: CGFloat = 0.8, dash: Bool = false) {
        guard context != nil else { return }
        color.setStroke()
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        path.lineWidth = width
        if dash { path.setLineDash([3, 3], count: 2, phase: 0) }
        path.stroke()
    }

    func rule(at top: CGFloat, color: UIColor = Ink.line, width w: CGFloat = 0.8) {
        fill(CGRect(x: 0, y: top, width: width, height: w), color: color)
    }

    func image(_ image: UIImage, in rect: CGRect) {
        guard context != nil else { return }
        let k = min(rect.width / image.size.width, rect.height / image.size.height)
        let size = CGSize(width: image.size.width * k, height: image.size.height * k)
        image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
    }

    /// A tilted stamp such as «پرداخت شد».
    func stamp(_ s: String, color: UIColor, at center: CGPoint, font: UIFont) {
        guard let cg = context?.cgContext else { return }
        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.rotate(by: -.pi / 14)
        let w: CGFloat = 130
        let h = textHeight(s, width: w, font: font)
        let box = CGRect(x: -w / 2 - 6, y: -h / 2 - 5, width: w + 12, height: h + 10)
        stroke(box, color: color.withAlphaComponent(0.55), radius: 8, width: 2.2)
        text(s, right: w / 2, top: -h / 2, width: w, font: font, color: color.withAlphaComponent(0.55), align: .center)
        cg.restoreGState()
    }
}

private func font(_ size: CGFloat, bold: Bool = false) -> UIFont { AppFont.uiFont(size: size, bold: bold) }

/// Makes a one-page A4 file when the content is a little too long (down to 70%), else several pages.
private func renderPDF(name: String, _ layout: (Canvas) -> Void) -> ExportFile? {
    let probe = Canvas(context: nil, scale: 1, paginate: false)
    layout(probe)
    var scale: CGFloat = 1
    var paginate = false
    if probe.y > probe.height {
        if probe.y * 0.7 <= probe.height {
            scale = probe.height / probe.y * 0.995
        } else {
            paginate = true
        }
    }
    let format = UIGraphicsPDFRendererFormat()
    format.documentInfo = [kCGPDFContextTitle as String: name]
    let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)
    let data = renderer.pdfData { context in
        layout(Canvas(context: context, scale: scale, paginate: paginate))
    }
    return ExportFile.write(data, name: name + ".pdf")
}

private func logoImage(_ settings: Settings) -> UIImage? {
    guard let url = settings.logo, let comma = url.firstIndex(of: ","),
          let data = Data(base64Encoded: String(url[url.index(after: comma)...])) else { return nil }
    return UIImage(data: data)
}

/// Business name, tagline and logo on the right; the document title on the left.
private func header(_ c: Canvas, settings: Settings, title: String, english: String) {
    let name = settings.businessName ?? "FinanceFly"
    let tile = CGRect(x: c.width - 54, y: c.y, width: 54, height: 54)
    if let logo = logoImage(settings) {
        c.image(logo, in: tile)
    } else {
        c.fill(tile, color: Ink.navy, radius: 12)
        c.text(String(name.prefix(1)), right: tile.maxX, top: tile.minY + 11, width: tile.width, font: font(22, bold: true), color: Ink.peach, align: .center)
    }
    var y = c.y + 3
    y += c.text(name, right: c.width - 64, top: y, width: c.width * 0.55, font: font(15, bold: true))
    if let t = settings.tagline, !t.isEmpty { y += c.text(t, right: c.width - 64, top: y + 1, width: c.width * 0.55, font: font(8.5), color: Ink.muted) + 1 }
    if let w = settings.website, !w.isEmpty { y += c.text(Fmt.ltr(w), right: c.width - 64, top: y + 1, width: c.width * 0.55, font: font(8.5), color: Ink.muted) + 1 }
    var ty = c.y + 6
    ty += c.text(title, right: c.width * 0.35, top: ty, width: c.width * 0.35, font: font(19, bold: true), color: Ink.navy, align: .left)
    c.text(english, right: c.width * 0.35, top: ty + 1, width: c.width * 0.35, font: font(8), color: Ink.muted, align: .left)
    c.y = max(c.y + 58, y + 6)
    c.rule(at: c.y, color: Ink.navy, width: 1.6)
    c.y += 12
}

/// A row of small labelled boxes, right to left.
private func boxes(_ c: Canvas, _ items: [(label: String, value: String, sub: String, accent: Bool)]) {
    let gap: CGFloat = 7
    let w = (c.width - gap * CGFloat(items.count - 1)) / CGFloat(items.count)
    var h: CGFloat = 0
    for item in items {
        let inner = w - 18
        var total: CGFloat = 8 + c.textHeight(item.label, width: inner, font: font(8)) + 2
        total += c.textHeight(item.value, width: inner, font: font(11.5, bold: true))
        if !item.sub.isEmpty { total += c.textHeight(item.sub, width: inner, font: font(8)) + 1 }
        h = max(h, total + 8)
    }
    for (i, item) in items.enumerated() {
        let right = c.width - CGFloat(i) * (w + gap)
        let rect = CGRect(x: right - w, y: c.y, width: w, height: h)
        c.fill(rect, color: item.accent ? Ink.navy : Ink.soft, radius: 9)
        var y = c.y + 8
        y += c.text(item.label, right: right - 9, top: y, width: w - 18, font: font(8), color: item.accent ? Ink.peach : Ink.muted) + 2
        y += c.text(item.value, right: right - 9, top: y, width: w - 18, font: font(11.5, bold: true), color: item.accent ? .white : Ink.text)
        if !item.sub.isEmpty { c.text(item.sub, right: right - 9, top: y + 1, width: w - 18, font: font(8), color: item.accent ? UIColor(white: 1, alpha: 0.7) : Ink.muted) }
    }
    c.y += h + 11
}

/// Seller and buyer, side by side (the first one on the right).
private func partyBoxes(_ c: Canvas, _ list: [(title: String, name: String, lines: [(String, String)])]) {
    let gap: CGFloat = 9
    let w = (c.width - gap) / 2
    let inner = w - 22
    var h: CGFloat = 0
    for p in list {
        var total: CGFloat = 9 + c.textHeight(p.title, width: inner, font: font(8)) + 3 + c.textHeight(p.name, width: inner, font: font(11.5, bold: true)) + 3
        for line in p.lines { total += c.textHeight("\(line.0): \(line.1)", width: inner, font: font(8.5)) + 2 }
        h = max(h, total + 8)
    }
    c.ensure(h)
    for (i, p) in list.enumerated() {
        let right = c.width - CGFloat(i) * (w + gap)
        c.stroke(CGRect(x: right - w, y: c.y, width: w, height: h), color: Ink.line, radius: 9)
        var y = c.y + 9
        y += c.text(p.title, right: right - 11, top: y, width: inner, font: font(8), color: Ink.muted) + 3
        y += c.text(p.name, right: right - 11, top: y, width: inner, font: font(11.5, bold: true)) + 3
        for line in p.lines { y += c.text("\(line.0): \(line.1)", right: right - 11, top: y, width: inner, font: font(8.5), color: Ink.muted) + 2 }
    }
    c.y += h + 11
}

private struct Column {
    var title: String
    /// 0 = takes the rest of the width
    var width: CGFloat
    var align: NSTextAlignment
}

/// A table drawn right to left; the header is repeated on every new page.
private func table(_ c: Canvas, columns: [Column], rows: [[String]], boldLast: Bool = false) {
    let fixed = columns.reduce(0) { $0 + $1.width }
    let widths = columns.map { $0.width == 0 ? c.width - fixed : $0.width }
    func row(_ cells: [String], font f: (Int) -> UIFont, color: UIColor, background: UIColor?) {
        var h: CGFloat = 0
        for (i, cell) in cells.enumerated() { h = max(h, c.textHeight(cell, width: widths[i] - 10, font: f(i))) }
        h += 11
        if let background { c.fill(CGRect(x: 0, y: c.y, width: c.width, height: h), color: background, radius: 6) }
        var right = c.width
        for (i, cell) in cells.enumerated() {
            c.text(cell, right: right - 5, top: c.y + 5.5, width: widths[i] - 10, font: f(i), color: color, align: columns[i].align)
            right -= widths[i]
        }
        c.y += h
    }
    func head() {
        row(columns.map { $0.title }, font: { _ in font(8.5, bold: true) }, color: .white, background: Ink.navy)
    }
    c.ensure(46)
    head()
    for (n, cells) in rows.enumerated() {
        var h: CGFloat = 0
        for (i, cell) in cells.enumerated() { h = max(h, c.textHeight(cell, width: widths[i] - 10, font: font(9))) }
        if c.ensure(h + 12) { head() }
        row(cells, font: { boldLast && $0 == cells.count - 1 ? font(9, bold: true) : font(9) }, color: Ink.text,
            background: n % 2 == 1 ? Ink.soft : nil)
        c.rule(at: c.y)
    }
    c.y += 11
}

private struct InfoBox {
    var title: String
    var lines: [String]
}

/// Information boxes on the right and the totals on the left.
private func summary(_ c: Canvas, info: [InfoBox], totals: [(String, String)], grand: (String, String), words: String) {
    let gap: CGFloat = 10
    let totalsWidth = c.width * 0.42
    let infoWidth = c.width - totalsWidth - gap
    func infoHeight(_ box: InfoBox) -> CGFloat {
        var h: CGFloat = 7 + c.textHeight(box.title, width: infoWidth - 18, font: font(8, bold: true)) + 3
        for line in box.lines { h += c.textHeight(line, width: infoWidth - 18, font: font(8.5)) + 2 }
        return h + 6
    }
    let leftHeight = info.reduce(0) { $0 + infoHeight($1) + 6 }
    let wordsHeight = c.textHeight(words, width: totalsWidth - 16, font: font(8.5))
    let rightHeight = CGFloat(totals.count) * 19 + 30 + wordsHeight + 10
    c.ensure(max(leftHeight, rightHeight))
    let top = c.y

    var y = top
    for box in info {
        let h = infoHeight(box)
        c.fill(CGRect(x: c.width - infoWidth, y: y, width: infoWidth, height: h), color: Ink.soft, radius: 8)
        var line = y + 7
        line += c.text(box.title, right: c.width - 9, top: line, width: infoWidth - 18, font: font(8, bold: true), color: Ink.navy) + 3
        for s in box.lines { line += c.text(s, right: c.width - 9, top: line, width: infoWidth - 18, font: font(8.5), color: Ink.text) + 2 }
        y += h + 6
    }

    var ty = top
    for row in totals {
        c.text(row.0, right: totalsWidth - 8, top: ty + 4, width: totalsWidth - 16, font: font(9), color: Ink.muted)
        c.text(row.1, right: totalsWidth - 8, top: ty + 4, width: totalsWidth - 16, font: font(9.5, bold: true), align: .left)
        ty += 19
        c.fill(CGRect(x: 0, y: ty - 1, width: totalsWidth, height: 0.8), color: Ink.line)
    }
    ty += 4
    c.fill(CGRect(x: 0, y: ty, width: totalsWidth, height: 26), color: Ink.navy, radius: 8)
    c.text(grand.0, right: totalsWidth - 9, top: ty + 7, width: totalsWidth - 18, font: font(9.5, bold: true), color: Ink.peach)
    c.text(grand.1, right: totalsWidth - 9, top: ty + 6, width: totalsWidth - 18, font: font(11.5, bold: true), color: .white, align: .left)
    ty += 31
    ty += c.text(words, right: totalsWidth - 8, top: ty, width: totalsWidth - 16, font: font(8.5), color: Ink.muted) + 4

    c.y = max(y, ty) + 6
}

enum InvoicePDF {
    static func render(_ inv: Invoice, settings: Settings, currency: String) -> ExportFile? {
        let isQuote = inv.isQuote
        let isPurchase = inv.isPurchase
        let items = inv.items ?? []
        let subtotal = inv.subtotal ?? inv.total
        let discount = inv.discount ?? 0
        let tax = inv.total - (subtotal - discount)
        let paid = inv.paid ?? 0
        let paidFull = !isQuote && !inv.isCancelled && inv.total > 0 && paid >= inv.total
        let title = isQuote ? "پیش‌فاکتور" : Labels.title(inv.kind)
        let english = isQuote ? "PROFORMA INVOICE" : Labels.englishTitle(inv.kind)
        let name = "invoice-\((inv.number ?? "\(inv.id)").replacingOccurrences(of: "/", with: "-"))"

        let party = inv.party
        var theirs: [(String, String)] = []
        if let v = party?.contactPerson, !v.isEmpty { theirs.append(("رابط", v)) }
        if let v = party?.nationalId, !v.isEmpty { theirs.append(("شناسه / کد اقتصادی", Fmt.ltr(Fmt.fa(v)))) }
        if let v = party?.phone, !v.isEmpty { theirs.append(("تلفن", Fmt.ltr(Fmt.fa(v)))) }
        if let v = party?.email, !v.isEmpty { theirs.append(("ایمیل", Fmt.ltr(v))) }
        if let v = party?.address, !v.isEmpty { theirs.append(("آدرس", v)) }
        var mine: [(String, String)] = []
        if let v = settings.economicCode, !v.isEmpty { mine.append(("شناسه / کد اقتصادی", Fmt.ltr(Fmt.fa(v)))) }
        if let v = settings.phone, !v.isEmpty { mine.append(("تلفن", Fmt.ltr(Fmt.fa(v)))) }
        if let v = settings.email, !v.isEmpty { mine.append(("ایمیل", Fmt.ltr(v))) }
        if let v = settings.address, !v.isEmpty { mine.append(("آدرس", v)) }
        let us = (title: isPurchase ? "خریدار" : "فروشنده", name: settings.businessName ?? "FinanceFly", lines: mine)
        let them = (title: isPurchase ? "فروشنده" : "خریدار", name: party?.name ?? inv.partyName ?? "—", lines: theirs)

        let rows: [[String]] = items.enumerated().map { i, it in
            [Fmt.fa(i + 1), it.description, Fmt.quantity(it.quantity), Fmt.money(it.unitPrice), Fmt.money(it.quantity * it.unitPrice)]
        }

        var info: [InfoBox] = []
        if let bank = settings.bankInfo, !bank.isEmpty { info.append(InfoBox(title: "اطلاعات پرداخت", lines: bank.components(separatedBy: "\n"))) }
        if isQuote {
            var terms = ["این سند پیش‌فاکتور است و فاکتور نهایی پس از تأیید شما صادر می‌شود."]
            if let due = inv.dueDate { terms.append("قیمت‌ها تا تاریخ \(Fmt.date(due)) معتبر است.") }
            info.append(InfoBox(title: "شرایط", lines: terms))
        }
        if let notes = inv.notes, !notes.isEmpty { info.append(InfoBox(title: "توضیحات", lines: notes.components(separatedBy: "\n"))) }
        if paid > 0 && !paidFull {
            info.append(InfoBox(title: "وضعیت پرداخت", lines: ["پرداخت شده: \(Fmt.money(paid)) \(currency)", "مانده: \(Fmt.money(inv.owed)) \(currency)"]))
        }

        var totals: [(String, String)] = [("جمع اقلام", Fmt.money(subtotal))]
        if discount > 0 { totals.append(("تخفیف", "− " + Fmt.money(discount))) }
        if tax > 0 { totals.append(("مالیات و عوارض (\(Fmt.percent(inv.taxPercent ?? 0))٪)", Fmt.money(tax))) }

        return renderPDF(name: name) { c in
            header(c, settings: settings, title: title, english: english)
            let dueLabel = inv.dueDate == nil ? "نوع" : isQuote ? "اعتبار تا" : "مهلت پرداخت"
            let dueValue = inv.dueDate.map { Fmt.date($0) } ?? (inv.kind == "service" ? "خدمات" : "کالا و خدمات")
            boxes(c, [
                (label: "شماره", value: Fmt.ltr(inv.number ?? "—"), sub: "", accent: false),
                (label: "تاریخ صدور", value: Fmt.date(inv.date), sub: Fmt.longDate(inv.date), accent: false),
                (label: dueLabel, value: dueValue, sub: "", accent: false),
                (label: isQuote ? "مبلغ کل" : "مبلغ قابل پرداخت", value: Fmt.money(inv.total), sub: currency, accent: true),
            ])
            partyBoxes(c, isPurchase ? [them, us] : [us, them])
            table(c, columns: [
                Column(title: "ردیف", width: 30, align: .center),
                Column(title: "شرح کالا / خدمات", width: 0, align: .right),
                Column(title: "تعداد", width: 40, align: .center),
                Column(title: "قیمت واحد (\(currency))", width: 90, align: .left),
                Column(title: "مبلغ (\(currency))", width: 100, align: .left),
            ], rows: rows, boldLast: true)
            summary(c, info: info, totals: totals, grand: ("مبلغ کل", "\(Fmt.money(inv.total)) \(currency)"),
                    words: "به حروف: \(Fmt.words(inv.total).isEmpty ? "صفر" : Fmt.words(inv.total)) \(currency)")
            signatures(c, ["مهر و امضای فروشنده", isQuote ? "تأیید و امضای خریدار" : "امضای خریدار"])
            footer(c, settings.invoiceFooter)
            if paidFull { c.stamp("پرداخت شد", color: Ink.green, at: CGPoint(x: c.width * 0.3, y: 96), font: font(17, bold: true)) }
            if inv.isCancelled { c.stamp("لغو شده", color: Ink.red, at: CGPoint(x: c.width * 0.3, y: 96), font: font(17, bold: true)) }
        }
    }
}

private func signatures(_ c: Canvas, _ titles: [String]) {
    let gap: CGFloat = 12
    let w = (c.width - gap) / 2
    c.ensure(78)
    for (i, title) in titles.enumerated() {
        let right = c.width - CGFloat(i) * (w + gap)
        c.stroke(CGRect(x: right - w, y: c.y, width: w, height: 62), color: Ink.line, radius: 9, dash: true)
        c.text(title, right: right - 9, top: c.y + 7, width: w - 18, font: font(8.5), color: Ink.muted)
    }
    c.y += 72
}

private func footer(_ c: Canvas, _ text: String?) {
    var lines: [String] = []
    if let text, !text.isEmpty { lines = text.components(separatedBy: "\n") }
    lines.append("با سپاس از اعتماد شما")
    let h = lines.reduce(0) { $0 + c.textHeight($1, width: c.width, font: font(8.5)) + 2 }
    c.ensure(h + 8)
    c.rule(at: c.y)
    c.y += 6
    for line in lines { c.y += c.text(line, right: c.width, top: c.y, width: c.width, font: font(8.5), color: Ink.muted, align: .center) + 2 }
}

/// The account statement of one company.
enum StatementPDF {
    static func render(_ detail: PartyDetail, settings: Settings, currency: String) -> ExportFile? {
        let party = detail.party
        let balance = party.balance ?? 0
        let rows: [[String]] = detail.entries.map { e in
            var title = e.title
            if e.type == "payment" { title += " · " + Labels.method(e.method) }
            return [e.type == "opening" ? "—" : Fmt.date(e.date), title,
                    e.debit != 0 ? Fmt.money(e.debit) : "", e.credit != 0 ? Fmt.money(e.credit) : "",
                    Fmt.money(abs(e.balance)) + (e.balance > 0 ? " بد" : e.balance < 0 ? " بس" : "")]
        }
        return renderPDF(name: "statement-\(party.id)") { c in
            header(c, settings: settings, title: "صورت‌حساب", english: "ACCOUNT STATEMENT")
            boxes(c, [
                (label: "طرف حساب", value: party.name, sub: Labels.partyKind(party.kind), accent: false),
                (label: "تاریخ گزارش", value: Fmt.date(Jalali.todayIso), sub: Fmt.longDate(Jalali.todayIso), accent: false),
                (label: balance > 0 ? "بدهکار (باید بپردازد)" : balance < 0 ? "بستانکار" : "حساب تسویه است",
                 value: Fmt.money(abs(balance)), sub: currency, accent: true),
            ])
            table(c, columns: [
                Column(title: "تاریخ", width: 66, align: .right),
                Column(title: "شرح", width: 0, align: .right),
                Column(title: "بدهکار", width: 82, align: .left),
                Column(title: "بستانکار", width: 82, align: .left),
                Column(title: "مانده", width: 98, align: .left),
            ], rows: rows)
            c.y += 4
            footer(c, settings.invoiceFooter)
        }
    }
}
