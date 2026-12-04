//
//  UIImage+ColorExtraction.swift
//  Trop
//
//  Created by 686udjie on 13/07/2026.
//

import UIKit
import SwiftUI

extension Color {
    /// This colour, darkened only as far as `maxLuminance` needs. White text
    /// reaches 4.5:1 on 0.18; this colour reaches 3:1 on white at 0.3.
    func darkened(toLuminance maxLuminance: Double) -> Color {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return self }
        func linear(_ channel: CGFloat) -> Double {
            let value = Double(channel)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        guard luminance > maxLuminance else { return self }
        // Mixing with black scales each channel, and luminance follows about the 2.2 power of that.
        return mix(with: .black, by: 1 - pow(maxLuminance / luminance, 1 / 2.2))
    }
}

extension UIImage {
    /// Extracts a list of dominant vibrant colors from the image.
    /// Returns a fallback set if extraction fails.
    func extractDominantColors() -> [Color] {
        guard let cgImage = self.cgImage else {
            return [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]
        }

        let width = 8
        let height = 8
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let bitsPerComponent = 8

        var rawData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        guard let context = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))

        struct RGBA {
            let r: Double
            let g: Double
            let b: Double
            let a: Double

            var luminance: Double {
                0.299 * r + 0.587 * g + 0.114 * b
            }

            var saturation: Double {
                let maxVal = max(r, g, b)
                let minVal = min(r, g, b)
                return maxVal == 0 ? 0 : (maxVal - minVal) / maxVal
            }
        }

        var pixels: [RGBA] = []
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * bytesPerRow) + (x * bytesPerPixel)
                let r = Double(rawData[offset]) / 255
                let g = Double(rawData[offset + 1]) / 255
                let b = Double(rawData[offset + 2]) / 255
                let a = Double(rawData[offset + 3]) / 255
                if a > 0.8 {
                    pixels.append(RGBA(r: r, g: g, b: b, a: a))
                }
            }
        }

        guard !pixels.isEmpty else {
            return [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]
        }

        // Sort by saturation and luminance
        let sortedByVibrancy = pixels.sorted { p1, p2 in
            let score1 = p1.saturation * 0.8 + (1 - abs(p1.luminance - 0.5)) * 0.2
            let score2 = p2.saturation * 0.8 + (1 - abs(p2.luminance - 0.5)) * 0.2
            return score1 > score2
        }

        let primary = sortedByVibrancy.first ?? RGBA(r: 0.5, g: 0.5, b: 0.5, a: 1)

        var secondary = primary
        for pixel in sortedByVibrancy {
            let distance = abs(pixel.r - primary.r) + abs(pixel.g - primary.g) + abs(pixel.b - primary.b)
            if distance > 0.4 {
                secondary = pixel
                break
            }
        }

        if secondary.r == primary.r && secondary.g == primary.g && secondary.b == primary.b {
            secondary = RGBA(r: max(0, primary.r - 0.2), g: max(0, primary.g - 0.2), b: max(0, primary.b - 0.2), a: 1)
        }

        return [
            Color(red: primary.r, green: primary.g, blue: primary.b),
            Color(red: secondary.r, green: secondary.g, blue: secondary.b)
        ]
    }

    func centerCroppedSquare() -> UIImage {
        guard let cgImage = self.cgImage else { return self }
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        guard size.width > 0, size.height > 0 else { return self }

        let contentRect = trimmedContentRect(of: cgImage, size: size)
        let side = min(contentRect.width, contentRect.height)
        let square = CGRect(
            x: contentRect.origin.x + (contentRect.width - side) / 2,
            y: contentRect.origin.y + (contentRect.height - side) / 2,
            width: side,
            height: side
        )

        guard let cropped = cgImage.cropping(to: square) else { return self }
        return UIImage(cgImage: cropped, scale: self.scale, orientation: self.imageOrientation)
    }

    /// Scans the image at reduced resolution to find the bounding box of non-black content,
    /// removing uniform (black) borders
    private func trimmedContentRect(of cgImage: CGImage, size: CGSize) -> CGRect {
        let maxDim = 160
        let scale = min(1, CGFloat(maxDim) / max(size.width, size.height))
        let w = max(1, Int(size.width * scale))
        let h = max(1, Int(size.height * scale))

        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * w
        var raw = [UInt8](repeating: 0, count: w * h * bytesPerPixel)
        guard let ctx = CGContext(
            data: &raw,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return CGRect(origin: .zero, size: size) }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        guard let content = LetterboxBounds.content(rgba: raw, width: w, height: h) else {
            return CGRect(origin: .zero, size: size)
        }
        return CGRect(
            x: CGFloat(content.x.lowerBound) / scale,
            y: CGFloat(content.y.lowerBound) / scale,
            width: CGFloat(content.x.count) / scale,
            height: CGFloat(content.y.count) / scale
        )
    }
}
