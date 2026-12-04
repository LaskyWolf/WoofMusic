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

        var minX = 0, maxX = width - 1, minY = 0, maxY = height - 1
        while minX < width && column(minX) { minX += 1 }
        while maxX > minX && column(maxX) { maxX -= 1 }
        while minY < height && row(minY) { minY += 1 }
        while maxY > minY && row(maxY) { maxY -= 1 }
        guard maxX > minX, maxY > minY else { return nil }
        return (minX...maxX, minY...maxY)
    }
}
