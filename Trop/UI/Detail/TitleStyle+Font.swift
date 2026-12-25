//
//  TitleStyle+Font.swift
//  Trop
//

import CoreText
import SwiftUI

@MainActor
extension TitleStyle {
    private static let weightAxis = 0x7767_6874 // "wght"
    private static let measuredSize: CGFloat = 22
    /// How much wider the app's own bold font is, by style.
    private static var ratios: [TitleStyle: CGFloat] = [:]

    func uiFont(size: CGFloat) -> UIFont {
        let files = font.files
        if let name = files[TitleFont.anyWeight] {
            let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
            return UIFont(descriptor: UIFontDescriptor(fontAttributes: [.name: name, variation: [Self.weightAxis: weight]]), size: size)
        }
        let name = files.min { abs($0.key - weight) < abs($1.key - weight) }?.value ?? ""
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }

    /// Whether the font has every letter of `text`. Emoji and symbols come from the system in any font.
    func canWrite(_ text: String) -> Bool {
        var letters = Array(String(String.UnicodeScalarView(text.unicodeScalars.filter(\.properties.isAlphabetic))).utf16)
        guard !letters.isEmpty else { return true }
        var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        return CTFontGetGlyphsForCharacters(uiFont(size: Self.measuredSize), &letters, &glyphs, letters.count)
    }

    /// Sized so its letters are about as wide as the app's own bold ones at `size`, and up to `maxGrowth` times as large.
    private func fitted(_ size: CGFloat, maxGrowth: CGFloat) -> CGFloat {
        let ratio = Self.ratios[self] ?? {
            let width = { (font: UIFont) in ("Hamburgefonstiv" as NSString).size(withAttributes: [.font: font]).width }
            let found = width(.systemFont(ofSize: Self.measuredSize, weight: .bold)) / max(width(uiFont(size: Self.measuredSize)), 1)
            Self.ratios[self] = found
            return found
        }()
        return size * min(max(ratio, 0.6), maxGrowth)
    }

    /// The font for `text`, or nil when it lacks one of its letters. It grows with the text size like `style`.
    func font(
        for text: String, size: CGFloat, relativeTo style: UIFont.TextStyle, at typeSize: DynamicTypeSize, maxGrowth: CGFloat = 1.5
    ) -> Font? {
        guard canWrite(text) else { return nil }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let scaled = UIFontMetrics(forTextStyle: style).scaledValue(for: fitted(size, maxGrowth: maxGrowth), compatibleWith: traits)
        return Font(uiFont(size: scaled))
    }

    /// The font for a song's lyrics: nil when one line has a letter it lacks, so that no line differs from the others.
    func font(
        for lines: [LyricLine], size: CGFloat, relativeTo style: UIFont.TextStyle, at typeSize: DynamicTypeSize, maxGrowth: CGFloat
    ) -> Font? {
        font(for: Self.text(of: lines), size: size, relativeTo: style, at: typeSize, maxGrowth: maxGrowth)
    }

    /// The same at one size, whatever the text size.
    func font(for lines: [LyricLine], size: CGFloat) -> Font? {
        canWrite(Self.text(of: lines)) ? Font(uiFont(size: fitted(size, maxGrowth: 1.5))) : nil
    }

    private static func text(of lines: [LyricLine]) -> String { lines.map(\.text).joined() }
}
