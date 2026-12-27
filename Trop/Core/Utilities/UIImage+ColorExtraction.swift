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
        let fallback = [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]
        guard let rawData = tinyPixels(), let palette = CoverPalette.pick(rgba: rawData) else { return fallback }
        return [palette.primary, palette.secondary].map { Color(red: $0.r, green: $0.g, blue: $0.b) }
    }

    /// The image as 8 by 8 RGBA pixels.
    func tinyPixels() -> [UInt8]? {
        guard let cgImage = self.cgImage else { return nil }

        let side = 8
        var rawData = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &rawData,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        return rawData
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
