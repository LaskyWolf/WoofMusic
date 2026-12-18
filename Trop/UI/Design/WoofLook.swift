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

/// An empty page's title under the pup and a sticker that goes with the page. It's the label of a `ContentUnavailableView`.
struct PupLabel: View {
    enum Page {
        case downloads, search, notifications, error
    }

    let title: String
    let page: Page
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private static let size = CGSize(width: 230, height: 172)
    /// Landscape has little height.
    private static let landscapeScale: CGFloat = 0.6

    var body: some View {
        let scale: CGFloat = verticalSizeClass == .compact ? Self.landscapeScale : 1
        VStack(spacing: DesignTokens.rowSpacing) {
            Canvas { context, _ in
                context.scaleBy(x: scale, y: scale)
                draw(in: context)
            }
            .frame(width: Self.size.width * scale, height: Self.size.height * scale)
            .stickerShadow()
            .accessibilityHidden(true)
            Text(title.localized)
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
        }
    }

    private func draw(in context: GraphicsContext) {
        switch page {
        case .downloads: drawFace(isSad: false, beside: .download, in: context)
        case .search: drawFace(isSad: false, beside: .search, in: context)
        case .error: drawFace(isSad: true, beside: .unplugged, in: context)
        case .notifications: drawAsleep(in: context)
        }
    }

    private func drawFace(isSad: Bool, beside art: StickerArt, in context: GraphicsContext) {
        var pup = context
        pup.translateBy(x: 97, y: 114)
        pup.scaleBy(x: 2.63, y: 2.63)
        pup.drawSticker(edge: PupBrush.pupEdge) { brush in
            brush.drawFrontCollar()
            brush.drawFrontFace(isSad: isSad)
        }

        var sticker = context
        sticker.translateBy(x: 172, y: 114)
        sticker.rotate(by: .degrees(9))
        sticker.scaleBy(x: 0.83, y: 0.83)
        sticker.translateBy(x: -50, y: -50)
        sticker.drawSticker(art)
    }

    /// The bell hangs from the collar, where the tag usually is.
    private func drawAsleep(in context: GraphicsContext) {
        var pup = context
        pup.translateBy(x: -2, y: -8)
        pup.scaleBy(x: 1.86, y: 1.86)
        pup.drawSticker(edge: PupBrush.pupEdge) { $0.drawAsleep(hasTag: false) }
        pup.translateBy(x: 75, y: 62)
        pup.scaleBy(x: 0.21, y: 0.21)
        pup.drawSticker(.bell)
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
