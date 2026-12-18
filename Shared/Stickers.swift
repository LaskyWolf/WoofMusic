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

    /// A ribbon bookmark: saved to the library.
    static let bookmark = StickerArt(parts: [
        fill("M29 9L71 9Q80 9 80 18L80 89Q80 93 76 91L50 72L24 91Q20 93 20 89L20 18Q20 9 29 9Z", 0xffb020),
        line("M73 22L73 79", 0xe08600, 6),
        line("M30 20L30 46", 0xffe7a3, 7),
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

    static let trophy = StickerArt(parts: [
        line("M26 24L12 24Q11 46 30 49M74 24L88 24Q89 46 70 49", 0xe08a00, 9),
        bar(43, 56, 14, 22, radius: 3, 0xe08a00),
        bar(29, 76, 42, 15, radius: 6, 0x7a4b1d),
        fill("M24 9L76 9L76 36Q76 64 50 64Q24 64 24 36Z", 0xffb61c),
        star(50, 34, 14, 0xfff3cf),
        line("M33 18L33 36", 0xffe08a, 6),
    ])

    static let download = StickerArt(parts: [
        line("M15 66L15 74Q15 85 26 85L74 85Q85 85 85 74L85 66", 0x5b34c9, 20),
        line("M27 86L73 86", 0x8f6cf0, 5),
        bar(35, 8, 30, 40, radius: 9, 0xa884ff),
        fill("M24 39L76 39L50 62Z", 0xa884ff),
        line("M24 39L76 39L50 62Z", 0xa884ff, 14),
        line("M43 18L43 34", 0xdfd1ff, 6.5),
    ])

    /// Four toes and a pad: the share card's Paws look and its footer. Usually drawn in one colour.
    static let paw = StickerArt(parts: [
        dot(22, 41, 11, 0x45bfb3),
        dot(39, 22, 12, 0x45bfb3),
        dot(61, 22, 12, 0x45bfb3),
        dot(78, 41, 11, 0x45bfb3),
        fill("M50 50C66 50 80 66 80 78C80 90 70 94 62 92C56 91 54 88 50 88C46 88 44 91 38 92C30 94 20 90 20 78C20 66 34 50 50 50Z", 0x45bfb3),
    ])

    static let pin = StickerArt(parts: [
        line("M50 58L50 90", 0x8a93a5, 6),
        fill("M33 12L67 12Q71 12 70 16L66 24L66 42Q79 48 78 60L22 60Q21 48 34 42L34 24L30 16Q29 12 33 12Z", 0xe0453a),
        line("M43 22L43 43", 0xff958b, 5),
    ])

    static let bell = StickerArt(parts: [
        dot(50, 85, 13, 0xb9570a),
        line("M50 13L50 17", 0xffb02e, 14),
        fill("M50 14C28 14 22 30 22 45C22 58 17 62 13 68L87 68C83 62 78 58 78 45C78 30 72 14 50 14Z", 0xffb02e),
        line("M15 73L85 73", 0xe8841a, 16),
        line("M36 31Q32 38 32 48", 0xffe2a8, 7),
    ])

    static let search = StickerArt(parts: [
        line("M63 63L84 84", 0xe0453a, 15),
        dot(42, 42, 32, 0x2f7bff),
        dot(42, 42, 22, 0xd7ecff),
        line("M30 40Q31 30 40 28", 0xffffff, 5),
    ])

    /// A plug pulled out of its socket.
    static let unplugged = StickerArt(parts: [
        line("M6 86Q10 68 24 64M94 14Q88 30 76 36", 0x5a6272, 7),
        turned(bar(8, 34, 27, 32, radius: 8, 0xe0453a), by: -38),
        turned(bar(34, 40, 13, 6, radius: 2, 0x8a93a5), by: -38),
        turned(bar(34, 54, 13, 6, radius: 2, 0x8a93a5), by: -38),
        turned(bar(65, 34, 27, 32, radius: 8, 0xff7a6e), by: -38),
        turned(bar(62, 40, 8, 6, radius: 2, 0x5d120d), by: -38),
        turned(bar(62, 54, 8, 6, radius: 2, 0x5d120d), by: -38),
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

    /// Five points, with the first at the top.
    static func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: UInt32) -> Part {
        var path = Path()
        for index in 0..<10 {
            let angle = CGFloat.pi * (CGFloat(index) / 5 - 0.5)
            let reach = index.isMultiple(of: 2) ? radius : radius * 0.45
            let point = CGPoint(x: x + reach * cos(angle), y: y + reach * sin(angle))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return Part(path: path, color: Color(hex: color))
    }

    /// Turns a part to the right around the middle of the box.
    static func turned(_ part: Part, by degrees: Double) -> Part {
        let turn = CGAffineTransform(translationX: 50, y: 50).rotated(by: degrees * .pi / 180).translatedBy(x: -50, y: -50)
        return Part(path: part.path.applying(turn), color: part.color, width: part.width)
    }
}

extension GraphicsContext {
    /// Draws everything twice: first white and `edge` / 2 bigger all round, then in its own colours.
    func drawSticker(edge: CGFloat, _ draw: (PupBrush) -> Void) {
        draw(PupBrush(context: self, isEdge: true, edge: edge))
        draw(PupBrush(context: self))
    }

    /// The sticker all in `color`, with its white edge.
    func drawSticker(_ art: StickerArt, color: Color) {
        drawSticker(edge: StickerArt.edge) { art.draw(with: $0, color: color) }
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
    var missingColor = Color(.systemGray4)

    /// Room round the 100 by 100 drawing for its white edge. A Canvas cuts off what's outside it.
    private static let margin: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / (100 + Self.margin * 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: Self.margin, y: Self.margin)
            if isMissing {
                art.draw(with: PupBrush(context: context), color: missingColor)
            } else {
                context.drawSticker(art)
            }
        }
        .stickerShadow(isOn: !isMissing)
    }
}

/// A button's sticker, such as Like or Save: its empty place until it's chosen, then it springs in.
struct VoteSticker: View {
    let art: StickerArt
    let isOn: Bool
    /// Stronger than an album's empty place, so it still reads as a button.
    var emptyColor = Color(.systemGray3)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return isOn ? .spring(duration: 0.45, bounce: 0.55) : .easeOut(duration: 0.2)
    }

    var body: some View {
        ZStack {
            Sticker(art: art, isMissing: true, missingColor: emptyColor)
            Sticker(art: art)
                .scaleEffect(isOn || reduceMotion ? 1 : 0.3)
                .rotationEffect(.degrees(isOn || reduceMotion ? 0 : -20))
                .opacity(isOn ? 1 : 0)
        }
        .animation(animation, value: isOn)
        .accessibilityHidden(true)
    }
}
