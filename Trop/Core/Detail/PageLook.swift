import Foundation

extension CoverPalette.RGB {
    static let white = Self(r: 1, g: 1, b: 1)
    static let black = Self(r: 0, g: 0, b: 0)

    func mixed(with other: Self, by amount: Double) -> Self {
        Self(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    /// WCAG relative luminance: 0 for black, 1 for white.
    var relativeLuminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast: 1 for the same colour, 21 for black on white.
    func contrast(with other: Self) -> Double {
        let (a, b) = (relativeLuminance, other.relativeLuminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The first mix towards `end`, in steps of 2%, that passes `test`; `end` when none does.
    fileprivate func moved(towards end: Self, until test: (Self) -> Bool) -> Self {
        for step in 0..<50 {
            let color = mixed(with: end, by: Double(step) / 50)
            if test(color) { return color }
        }
        return end
    }
}

/// What a cover's page is painted from.
struct CoverTones: Equatable {
    /// The colour that covers most of the picture.
    let main: CoverPalette.RGB
    /// The colour that stands out most from `main`, or on the whole cover when it has only one.
    let accent: CoverPalette.RGB
    /// The relative luminance of the brightest pixel.
    let brightest: Double

    /// The blue and purple of the picture a playlist without a cover shows.
    static let noCover = CoverTones(rgba: [175, 82, 222, 255, 175, 82, 222, 255, 0, 122, 255, 255])

    /// `rgba` is a tiny thumbnail of the cover. Nil when every pixel is see-through.
    init?(rgba: [UInt8]) {
        guard let mostVibrant = CoverPalette.pick(rgba: rgba)?.primary else { return nil }
        let pixels = stride(from: 0, to: rgba.count - 3, by: 4).compactMap { offset -> CoverPalette.RGB? in
            guard rgba[offset + 3] > 204 else { return nil }
            return .init(r: Double(rgba[offset]) / 255, g: Double(rgba[offset + 1]) / 255, b: Double(rgba[offset + 2]) / 255)
        }
        // The pixel with the most lookalikes, averaged with them.
        let groups = pixels.map { pixel in pixels.filter { $0.distance(to: pixel) < 0.35 } }
        guard let group = groups.max(by: { $0.count < $1.count }) else { return nil }
        let count = Double(group.count)
        let main = CoverPalette.RGB(
            r: group.reduce(0) { $0 + $1.r } / count,
            g: group.reduce(0) { $0 + $1.g } / count,
            b: group.reduce(0) { $0 + $1.b } / count
        )
        self.main = main
        accent = pixels.filter { $0.distance(to: main) > 0.4 && $0.saturation > 0.25 }
            .max { $0.vibrancy < $1.vibrancy } ?? mostVibrant
        brightest = pixels.map(\.relativeLuminance).max() ?? 1
    }
}

/// The colours of a page, made from its cover.
/// Text stays readable on every cover: at least 5.5:1 on `ground`.
struct PageLook: Equatable {
    let ground: CoverPalette.RGB
    let ink: CoverPalette.RGB
    let softInk: CoverPalette.RGB
    let accent: CoverPalette.RGB
    let onAccent: CoverPalette.RGB
    /// How the blurred cover behind the header is toned down, so the text on it stays readable:
    /// its brightness in the dark theme, and its opacity.
    let backdropBrightness: Double
    let backdropOpacity: Double

    init(_ tones: CoverTones, dark: Bool) {
        typealias RGB = CoverPalette.RGB
        let far: RGB = dark ? .white : .black
        var base = tones.main
        // A black cover would give a plain black page, so its other colour shows through.
        if base.relativeLuminance < 0.02 { base = base.mixed(with: tones.accent, by: 0.2) }
        let ground = dark
            ? base.moved(towards: .black) { $0.relativeLuminance <= 0.05 }
            : base.moved(towards: .white) { $0.relativeLuminance >= 0.75 }
        let ink = tones.accent.mixed(with: far, by: 0.6)
            .moved(towards: far) { $0.contrast(with: ground) >= 8 }
        let accent = tones.accent.moved(towards: far) { $0.contrast(with: ground) >= 3 }

        self.ground = ground
        self.ink = ink
        // From the ground up, so it's the softest one that is still readable.
        softInk = ground.moved(towards: ink) { $0.contrast(with: ground) >= 5.5 }
        self.accent = accent
        onAccent = ground.contrast(with: accent) >= 4.5 ? ground
            : RGB.white.contrast(with: accent) >= RGB.black.contrast(with: accent) ? .white : .black
        // Luminance follows about the 2.2 power of brightness.
        backdropBrightness = dark ? min(1, pow(0.07 / max(tones.brightest, 0.001), 1 / 2.2)) : 1
        backdropOpacity = dark ? 0.7 : 0.15
    }
}
