import CoreText
import SwiftUI
import UIKit

/// App font. Any .ttf/.otf placed in Resources/Fonts (e.g. IRANSans FaNum) is registered at launch
/// and used for all text; without files the system font is used.
enum AppFont {
    private(set) static var family: String?

    static func register() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        var families: [String] = []
        for url in files where ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] {
                for d in descriptors {
                    if let name = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String { families.append(name) }
                }
            }
        }
        // Prefer IRANSans if several fonts are present.
        family = families.first { $0 == "IRANSans" }
            // the shortest name is the main family when some weights are packaged as families of their own
            ?? families.filter { $0.lowercased().contains("iransans") }.min { $0.count < $1.count }
            ?? families.first
        guard family != nil else { return }

        // UIKit parts (navigation bar of the "More" sheet, bar buttons).
        let nav = UINavigationBarAppearance()
        nav.configureWithDefaultBackground()
        nav.titleTextAttributes = [.font: uiFont(size: 17, bold: true)]
        nav.largeTitleTextAttributes = [.font: uiFont(size: 32, bold: true)]
        let button = UIBarButtonItemAppearance()
        button.normal.titleTextAttributes = [.font: uiFont(size: 17, bold: false)]
        nav.buttonAppearance = button
        nav.doneButtonAppearance = button
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    static func uiFont(size: CGFloat, bold: Bool) -> UIFont {
        guard let family else { return .systemFont(ofSize: size, weight: bold ? .semibold : .regular) }
        var descriptor = UIFontDescriptor(fontAttributes: [.family: family])
        if bold, let b = descriptor.withSymbolicTraits(.traitBold) { descriptor = b }
        return UIFont(descriptor: descriptor, size: size)
    }

    static func font(_ style: Font.TextStyle, size: CGFloat? = nil, weight: Font.Weight = .regular) -> Font {
        guard let family else {
            if let size { return .system(size: size, weight: weight) }
            return .system(style, weight: weight)
        }
        let points = size ?? UIFont.preferredFont(forTextStyle: style.uiKit).pointSize
        return .custom(family, size: points, relativeTo: style).weight(weight)
    }
}

private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        default: return .body
        }
    }
}
