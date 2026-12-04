//
//  LetterboxBounds.swift
//  Trop
//

import Foundation

/// Finds the picture inside black bars (letterboxing on video thumbnails) in an RGBA buffer.
enum LetterboxBounds {
    /// A row or column counts as a bar when this share of its pixels is black.
    static let blackShare = 0.9
    /// Average brightness (0...1) below which a pixel counts as black.
    static let blackLevel = 0.08

    /// The pixel ranges left after trimming bars from every edge, or nil when nothing is left.
    /// `rgba` holds `width × height` pixels of 4 bytes, rows top to bottom.
    static func content(rgba: [UInt8], width: Int, height: Int) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        func isBlack(_ x: Int, _ y: Int) -> Bool {
            let o = (y * width + x) * 4
            return (Double(rgba[o]) + Double(rgba[o + 1]) + Double(rgba[o + 2])) / (3 * 255) < blackLevel
        }
        func isBar(_ pixels: some Sequence<(Int, Int)>, count: Int) -> Bool {
            Double(pixels.filter { isBlack($0.0, $0.1) }.count) / Double(count) >= blackShare
        }
        func column(_ x: Int) -> Bool { isBar((0..<height).lazy.map { (x, $0) }, count: height) }
        func row(_ y: Int) -> Bool { isBar((0..<width).lazy.map { ($0, y) }, count: width) }

        guard let x = trimmed(count: width, isBar: column),
              let y = trimmed(count: height, isBar: row) else { return nil }
        return (x, y)
    }

    /// The indices of `0..<count` left after dropping bars from both ends, or nil when
    /// fewer than two are left.
    private static func trimmed(count: Int, isBar: (Int) -> Bool) -> ClosedRange<Int>? {
        var low = 0, high = count - 1
        while low < count && isBar(low) { low += 1 }
        while high > low && isBar(high) { high -= 1 }
        return high > low ? low...high : nil
    }
}
