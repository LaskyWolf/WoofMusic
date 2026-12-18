import Foundation

/// Picks the two colours a player background is painted with from a tiny
/// RGBA thumbnail of the cover.
enum CoverPalette {
    struct RGB: Equatable {
        let r: Double
        let g: Double
        let b: Double

        var luminance: Double { 0.299 * r + 0.587 * g + 0.114 * b }

        var saturation: Double {
            let maxVal = max(r, g, b)
            return maxVal == 0 ? 0 : (maxVal - min(r, g, b)) / maxVal
        }

        /// Saturated colours near mid-grey brightness come first.
        var vibrancy: Double { saturation * 0.8 + (1 - abs(luminance - 0.5)) * 0.2 }

        func distance(to other: RGB) -> Double {
            abs(r - other.r) + abs(g - other.g) + abs(b - other.b)
        }
    }

    /// The most vibrant opaque pixel, and the most vibrant one that differs
    /// from it clearly; a darker copy of the first when none does. Nil when
    /// every pixel is see-through.
    static func pick(rgba: [UInt8]) -> (primary: RGB, secondary: RGB)? {
        let pixels = stride(from: 0, to: rgba.count - 3, by: 4).compactMap { offset -> RGB? in
            // Skip see-through pixels: their premultiplied colour is too dark.
            guard Double(rgba[offset + 3]) / 255 > 0.8 else { return nil }
            return RGB(r: Double(rgba[offset]) / 255, g: Double(rgba[offset + 1]) / 255, b: Double(rgba[offset + 2]) / 255)
        }
        let sorted = pixels.sorted { $0.vibrancy > $1.vibrancy }
        guard let primary = sorted.first else { return nil }
        let secondary = sorted.first { $0.distance(to: primary) > 0.4 }
            ?? RGB(r: max(0, primary.r - 0.2), g: max(0, primary.g - 0.2), b: max(0, primary.b - 0.2))
        return (primary, secondary)
    }
}
