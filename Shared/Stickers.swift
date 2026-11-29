//
//  Stickers.swift
//  Compiled into both targets: the app (Trop) and the widget extension (WoofWidgets).
//

import SwiftUI

/// A cut-out drawing in a box of 100 by 100, painted from its first part to its last.
struct StickerArt {
    struct Part {
        let path: Path
        let color: Color
        /// Nil fills the path. Otherwise it's a line this thick.
        var width: CGFloat?
    }

    fileprivate static let edge: CGFloat = 16
    let parts: [Part]

    static let heart = StickerArt(parts: [
        fill("M50 90C50 90 8 64 8 36C8 20 19 11 31 11C40 11 47 16 50 24C53 16 60 11 69 11C81 11 92 20 92 36C92 64 50 90 50 90Z", 0xff4f79),
        line("M84 40Q80 58 60 74", 0xd9264f, 6),
        line("M21 38Q20 26 32 23", 0xffc2d1, 7),
    ])

    static let clock = StickerArt(parts: [
        line("M27 81L20 90M73 81L80 90", 0xd18b00, 15),
        dot(50, 48, 44, 0xffbe0b),
        dot(50, 48, 29, 0xfffaf0),
        dot(50, 26, 2.75, 0xe0a100),
        dot(50, 70, 2.75, 0xe0a100),
        dot(28, 48, 2.75, 0xe0a100),
        dot(72, 48, 2.75, 0xe0a100),
        line("M50 34L50 48L61 55", 0x33260a, 8.5),
        line("M14 40Q19 22 36 15", 0xffe98f, 6),
    ])

    /// In its own colours, or all in one.
    fileprivate func draw(with brush: PupBrush, color: Color? = nil) {
        for part in parts {
            if let width = part.width {
                brush.line(part.path, color ?? part.color, width: width)
            } else {
                brush.fill(part.path, color ?? part.color)
            }
        }
    }

    static func fill(_ commands: String, _ color: UInt32) -> Part {
        Part(path: PupShape.path(commands), color: Color(hex: color))
    }

    static func line(_ commands: String, _ color: UInt32, _ width: CGFloat) -> Part {
        Part(path: PupShape.path(commands), color: Color(hex: color), width: width)
    }

    static func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: UInt32) -> Part {
        let box = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        return Part(path: Path(ellipseIn: box), color: Color(hex: color))
    }

    static func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat, _ color: UInt32) -> Part {
        let box = CGRect(x: x, y: y, width: width, height: height)
        return Part(path: Path(roundedRect: box, cornerRadius: radius), color: Color(hex: color))
    }
}

extension GraphicsContext {
    /// Draws everything twice: first white and `edge` / 2 bigger all round, then in its own colours.
    func drawSticker(edge: CGFloat, _ draw: (PupBrush) -> Void) {
        draw(PupBrush(context: self, isEdge: true, edge: edge))
        draw(PupBrush(context: self))
    }

    func drawSticker(_ art: StickerArt) {
        drawSticker(edge: StickerArt.edge) { art.draw(with: $0) }
    }
}

extension View {
    /// The thin shadow keeps the white edge visible on a white page. The soft one lifts the sticker off it.
    func stickerShadow(isOn: Bool = true) -> some View {
        compositingGroup()
            .shadow(color: .black.opacity(isOn ? 0.27 : 0), radius: 1, y: 1)
            .shadow(color: .black.opacity(isOn ? 0.2 : 0), radius: 4, y: 3)
    }
}

/// A sticker that fills whatever square it gets.
struct Sticker: View {
    let art: StickerArt
    /// Only its shape in grey, like an empty place in a sticker album.
    var isMissing = false

    /// Room round the 100 by 100 drawing for its white edge. A Canvas cuts off what's outside it.
    private static let margin: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / (100 + Self.margin * 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: Self.margin, y: Self.margin)
            if isMissing {
                art.draw(with: PupBrush(context: context), color: Color(.systemGray4))
            } else {
                context.drawSticker(art)
            }
        }
        .stickerShadow(isOn: !isMissing)
    }
}
