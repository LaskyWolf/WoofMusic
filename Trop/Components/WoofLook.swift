//
//  WoofLook.swift
//  Trop
//

import SwiftUI

/// The website's sticker colours.
struct WoofLook {
    let ground, ink, soft, main, onMain, field, bad: Color

    static let light = WoofLook(
        ground: Color(hex: 0x52d3a2), ink: Color(hex: 0x04261a), soft: Color(hex: 0x0b4130),
        main: Color(hex: 0x04261a), onMain: .white, field: Color(hex: 0xfdfdfb), bad: Color(hex: 0x7a1020)
    )
    static let dark = WoofLook(
        ground: Color(hex: 0x0b3a2a), ink: Color(hex: 0xf3fff9), soft: Color(hex: 0xb9e3d1),
        main: Color(hex: 0xffe23a), onMain: Color(hex: 0x1a1b20), field: Color(hex: 0x14523d), bad: Color(hex: 0xffb3bd)
    )
}

extension Font {
    /// Bricolage Grotesque, the Woof website's heading font. Its file opens on its heaviest weight, which is the one used here.
    private static let bricolageName = "BricolageGrotesque-96ptExtraBold"

    static func bricolage(_ size: CGFloat, relativeTo style: TextStyle) -> Font {
        .custom(bricolageName, size: size, relativeTo: style)
    }

    static func bricolage(fixedSize: CGFloat) -> Font {
        .custom(bricolageName, fixedSize: fixedSize)
    }
}

/// A word on a coloured sticker with a white edge.
struct StickerLabel: View {
    let text: String
    var fill = Color.white
    var ink = Color(hex: 0x1a1b20)
    let size: CGFloat
    let style: Font.TextStyle

    var body: some View {
        Text(text)
            .font(.bricolage(size, relativeTo: style))
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, size * 0.45)
            .padding(.vertical, size * 0.1)
            .background(fill, in: .rect(cornerRadius: size * 0.45, style: .continuous))
            .padding(size * 0.2)
            .background(.white, in: .rect(cornerRadius: size * 0.65, style: .continuous))
            .stickerShadow()
            // It sits on small things, such as covers, so it can only grow a little.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The whole pup from the front, as a sticker.
struct StandingPup: View {
    /// What the drawing covers, with the neck `neck` from its top left corner.
    private static let box = CGSize(width: 54, height: 84)
    /// Its width over its height. To crop it, set both, because it shrinks to fit a short space.
    static let aspect = box.width / box.height
    private static let neck = CGPoint(x: 27, y: 42)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / Self.box.width, size.height / Self.box.height)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: Self.neck.x, y: Self.neck.y)
            context.drawSticker(edge: PupBrush.pupEdge) { brush in
                brush.drawFrontBody()
                brush.drawFrontFace()
            }
        }
        .aspectRatio(Self.box, contentMode: .fit)
        .stickerShadow()
        .accessibilityHidden(true)
    }
}
