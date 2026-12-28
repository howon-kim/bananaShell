import AppKit
import CoreText
import SwiftUI

/// The Banana apps' interface type, from banana-design's `brand/app-typography.md`
/// (reference: BananaCal's `BananaTypography.swift`). bananaShell's interface is
/// English, so it uses BananaSans: Plus Jakarta Sans Latin with SUITE's other
/// glyphs, so Korean folder and tab names still draw. macOS sizes are fixed.
/// Self-contained so standalone checks can compile it.
enum BananaTypeface {
    /// The weights that have their own file; there is no synthesized bold.
    enum Weight: Int {
        case regular = 450, medium = 500, w550 = 550, semibold = 600, w650 = 650, bold = 700

        var postScriptName: String {
            switch self {
            case .regular, .w550, .w650: return "BananaSans-\(rawValue)"
            case .medium: return "BananaSans-Medium"
            case .semibold: return "BananaSans-SemiBold"
            case .bold: return "BananaSans-Bold"
            }
        }
    }

    private static let files = ["BananaSans-450", "BananaSans-550", "BananaSans-650",
                                "BananaSans-Medium", "BananaSans-SemiBold", "BananaSans-Bold"]

    private static let register: Void = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        for name in files {
            if let url = bundle.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    private static var cache: [String: NSFont] = [:]
    private static let lock = NSLock()

    /// BananaSans at one weight, or the system font at a matching weight if its file is missing.
    static func nsFont(size: CGFloat, weight: Weight = .bold) -> NSFont {
        _ = register
        let key = "\(size)-\(weight.rawValue)"
        lock.lock(); defer { lock.unlock() }
        if let font = cache[key] { return font }
        let font = NSFont(name: weight.postScriptName, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: NSFont.Weight(rawValue: CGFloat(weight.rawValue - 400) / 500))
        cache[key] = font
        return font
    }

    static func font(size: CGFloat, weight: Weight = .bold) -> Font { Font(nsFont(size: size, weight: weight)) }
}

/// Text by what it is for. Values are the English column of banana-design's role table.
/// Except kerning: bananaShell keeps the font's own spacing, as the table's reads too tight here.
enum BananaTextRole {
    case largeTitle, pageTitle, sectionTitle, cardTitle, headline, body, subtitle, secondary, caption, badge, micro

    struct Style {
        let size: CGFloat
        let weight: BananaTypeface.Weight
        /// In points, at `size`.
        let kerning: CGFloat
    }

    var style: Style {
        switch self {
        case .largeTitle: return Style(size: 30, weight: .bold, kerning: 0)
        case .pageTitle: return Style(size: 26, weight: .w650, kerning: 0)
        case .sectionTitle: return Style(size: 20, weight: .w650, kerning: 0)
        case .cardTitle: return Style(size: 16, weight: .w650, kerning: 0)
        case .headline: return Style(size: 15, weight: .semibold, kerning: 0)
        case .body: return Style(size: 14, weight: .medium, kerning: 0)
        case .subtitle: return Style(size: 13.5, weight: .regular, kerning: 0)
        case .secondary: return Style(size: 13, weight: .regular, kerning: 0)
        case .caption: return Style(size: 12, weight: .medium, kerning: 0)
        case .badge: return Style(size: 11, weight: .semibold, kerning: 0)
        case .micro: return Style(size: 10, weight: .w550, kerning: 0)
        }
    }

    /// Kerning scales with the size: kerning × new size ÷ role size.
    func kerning(size: CGFloat? = nil) -> CGFloat {
        style.kerning * (size ?? style.size) / style.size
    }
}

extension Font {
    static func bananaRole(_ role: BananaTextRole, size: CGFloat? = nil) -> Font {
        BananaTypeface.font(size: size ?? role.style.size, weight: role.style.weight)
    }
}

extension Text {
    /// The same as the view modifier, kept as Text so it can still be joined and styled.
    func bananaTypography(_ role: BananaTextRole, size: CGFloat? = nil) -> Text {
        font(.bananaRole(role, size: size)).kerning(role.kerning(size: size))
    }
}

extension View {
    /// The role's font and kerning together. A narrower place changes only the size.
    func bananaTypography(_ role: BananaTextRole, size: CGFloat? = nil) -> some View {
        font(.bananaRole(role, size: size)).kerning(role.kerning(size: size))
    }
}
