import AppKit
import CoreText
import SwiftUI

/// The bundled SUITE Variable font. Self-contained so standalone checks can compile it.
enum SuiteFont {
    /// Points on the font's `wght` axis (300–900).
    enum Weight: CGFloat {
        case regular = 400, medium = 500, semibold = 600, bold = 700
    }

    private static let register: Void = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        if let url = bundle.url(forResource: "SUITE-Variable", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    private static let weightAxis = 0x7767_6874 // 'wght'
    private static let family = "SUITE Variable"
    private static var cache: [String: NSFont] = [:]
    private static let lock = NSLock()

    /// SUITE at one weight, or the system font at a matching weight if the file is missing.
    static func nsFont(size: CGFloat, weight: Weight = .bold) -> NSFont {
        _ = register
        let key = "\(size)-\(weight.rawValue)"
        lock.lock(); defer { lock.unlock() }
        if let font = cache[key] { return font }
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontFamilyNameAttribute: family,
            kCTFontVariationAttribute: [weightAxis: weight.rawValue],
        ] as CFDictionary)
        let candidate = CTFontCreateWithFontDescriptor(descriptor, size, nil) as NSFont
        let font = candidate.familyName == family ? candidate
            : NSFont.systemFont(ofSize: size, weight: NSFont.Weight(rawValue: (weight.rawValue - 400) / 500))
        cache[key] = font
        return font
    }

    static func font(size: CGFloat, weight: Weight = .bold) -> Font { Font(nsFont(size: size, weight: weight)) }
}
