//
//  ShareCardLayers.swift
//  Trop
//

import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - Backgrounds

struct ShareCardBackgroundView: View {
    let kind: ShareCardBackground
    let colors: [Color]
    let phase: Double

    var body: some View {
        ZStack {
            switch kind {
            case .glow: glow
            case .equalizer: equalizer
            case .paws: paws
            case .halftone: halftone
            case .confetti: confetti
            }
            // Darker toward the bottom, so the lines and the footer stand out on light covers.
            LinearGradient(colors: [.clear, .black.opacity(0.25)], startPoint: .center, endPoint: .bottom)
        }
    }

    /// Two glows circling in opposite directions and breathing twice per loop.
    private var glow: some View {
        let angle = phase * 2 * .pi
        let breath = 40 * sin(2 * angle)
        return ZStack {
            colors[0]
            RadialGradient(
                colors: [colors[1], .clear],
                center: UnitPoint(x: 0.3 + 0.18 * cos(angle), y: 0.25 + 0.12 * sin(angle)),
                startRadius: 0, endRadius: 340 + breath
            )
            RadialGradient(
                colors: [colors[2].opacity(0.85), .clear],
                center: UnitPoint(x: 0.75 - 0.18 * cos(angle), y: 0.72 - 0.12 * sin(angle)),
                startRadius: 0, endRadius: 300 - breath
            )
        }
    }

    /// Equalizer bars along the bottom. Each bar bounces a whole number of
    /// times per loop, so the loop has no seam.
    private var equalizer: some View {
        ZStack {
            LinearGradient(colors: [colors[0], colors[1]], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                let count = 18
                let gap: CGFloat = 6
                let width = (size.width - gap * CGFloat(count + 1)) / CGFloat(count)
                for index in 0..<count {
                    let bounces = Double(1 + index % 3)
                    let wave = sin((phase * bounces + Self.noise(index, 4)) * 2 * .pi)
                    let height = size.height * (0.18 + 0.16 * (wave + 1) + 0.12 * Self.noise(index, 5))
                    let x = gap + CGFloat(index) * (width + gap)
                    let rect = CGRect(x: x, y: size.height - height, width: width, height: height + width / 2)
                    let shading = GraphicsContext.Shading.linearGradient(
                        Gradient(colors: [colors[2], colors[2].opacity(0.25)]),
                        startPoint: CGPoint(x: x, y: rect.minY), endPoint: CGPoint(x: x, y: size.height)
                    )
                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: shading)
                }
            }
        }
    }

    /// Paw prints drifting up two rows and right one cell per loop: the
    /// rows' alternating offsets line up again, so the loop has no seam.
    /// Paw stickers in rows, alternate rows shifted half a cell and tilted the other way, drifting down one row per loop.
    private var paws: some View {
        ZStack {
            colors[1]
            Canvas { context, size in
                let cell: CGFloat = 84
                let paw: CGFloat = 40
                context.drawLayer { layer in
                    // The sticker shadow, once for the whole pattern.
                    layer.addFilter(.shadow(color: .black.opacity(0.27), radius: 1, y: 1))
                    layer.addFilter(.shadow(color: .black.opacity(0.2), radius: 4, y: 3))
                    var row = 0
                    var y = -cell + CGFloat(phase) * cell
                    while y < size.height + cell {
                        var x: CGFloat = row.isMultiple(of: 2) ? 0 : cell / 2
                        while x < size.width + cell {
                            var sticker = layer
                            sticker.translateBy(x: x, y: y)
                            sticker.rotate(by: .degrees(row.isMultiple(of: 2) ? -18 : 18))
                            sticker.scaleBy(x: paw / 100, y: paw / 100)
                            sticker.translateBy(x: -50, y: -50)
                            sticker.drawSticker(.paw, color: colors[2])
                            x += cell
                        }
                        y += cell
                        row += 1
                    }
                }
            }
        }
    }

    private var halftone: some View {
        ZStack {
            LinearGradient(colors: [colors[2], colors[1]], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                let step: CGFloat = 12
                var y: CGFloat = 0
                while y < size.height + step {
                    var x: CGFloat = 0
                    // Dots grow toward the bottom, like a comic print.
                    let radius = 0.8 + 3.4 * y / size.height
                    while x < size.width + step {
                        let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(colors[0].opacity(0.55)))
                        x += step
                    }
                    y += step
                }
            }
        }
    }

    /// Pieces fall one or two card heights per loop, so the loop has no seam.
    private var confetti: some View {
        let palette = [colors[1], colors[2], Color.white]
        return ZStack {
            colors[0]
            Canvas { context, size in
                for index in 0..<46 {
                    let laps = Double(1 + index % 2)
                    let fall = (Self.noise(index, 2) + phase * laps).truncatingRemainder(dividingBy: 1)
                    let x = Self.noise(index, 1) * size.width
                    let y = fall * (size.height + 40) - 20
                    var piece = context
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .degrees(Self.noise(index, 3) * 360 + phase * 360 * laps))
                    let rect = CGRect(x: -4, y: -7, width: 8, height: 14)
                    piece.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(palette[index % palette.count]))
                }
            }
        }
    }

    /// A repeatable 0..<1 value for a confetti piece.
    static func noise(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43_758.5453
        return value - value.rounded(.down)
    }
}

// MARK: - Frames

struct ShareCardFrameView: View {
    let content: ShareCardContent
    let kind: ShareCardFrame
    let colors: [Color]
    let phase: Double

    private static let ink = ShareCard.ink

    var body: some View {
        switch kind {
        case .polaroid: polaroid
        case .ticket: ticket
        case .cassette: cassette
        case .vinyl: vinyl
        case .cd: cd
        }
    }

    @ViewBuilder
    private var coverImage: some View {
        if let cover = content.cover {
            Image(uiImage: cover)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(colors: [colors[1], colors[0]], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    private func titles(titleSize: CGFloat, alignment: HorizontalAlignment, color: Color, lineLimit: Int = 2) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(content.title)
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
            Text(content.artist)
                .font(.system(size: titleSize * 0.76, weight: .semibold, design: .rounded))
                .opacity(0.65)
        }
        .lineLimit(lineLimit)
        .minimumScaleFactor(0.7)
        .foregroundStyle(color)
    }

    /// The cover as a taped photo with the title written under it.
    private var polaroid: some View {
        let side: CGFloat = 184
        return VStack(spacing: 10) {
            coverImage
                .frame(width: side, height: side)
                .clipped()
            titles(titleSize: 17, alignment: .center, color: Self.ink, lineLimit: 1)
                .frame(width: side)
        }
        .padding([.horizontal, .top], 11)
        .padding(.bottom, 14)
        .background(Color.white)
        .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
        .overlay(alignment: .top) {
            // Translucent tape holding the photo on.
            Rectangle()
                .fill(Color.white.opacity(0.55))
                .frame(width: 92, height: 26)
                .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
                .rotationEffect(.degrees(3))
                .offset(y: -13)
        }
        .rotationEffect(.degrees(-5))
    }

    /// A concert ticket with punched notches on both sides.
    private var ticket: some View {
        HStack(spacing: 14) {
            coverImage
                .frame(width: 110, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                Text("ADMIT ONE · WOOF")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(Self.ink.opacity(0.55))
                titles(titleSize: 19, alignment: .leading, color: Self.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 22)
        .frame(width: 304)
        .background(Color(red: 1, green: 0.97, blue: 0.9))
        .mask {
            GeometryReader { proxy in
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                    ForEach([0, proxy.size.width], id: \.self) { x in
                        Circle()
                            .frame(width: 26, height: 26)
                            .position(x: x, y: proxy.size.height / 2)
                            .blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
        .rotationEffect(.degrees(2))
    }

    /// A tape: the cover is its label, with the title on a paper strip, and two reels turning in the window.
    private var cassette: some View {
        let label = CGSize(width: 268, height: 128)
        return ZStack(alignment: .topLeading) {
            Canvas { context, size in Self.drawCassetteShell(in: context, size: size) }
            coverImage
                .frame(width: label.width, height: label.height)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .offset(x: 22, y: 16)
            cassetteStrip
                .frame(width: label.width, height: 34)
                .offset(x: 22, y: 16)
            tapeWindow
                .frame(width: 176, height: 52)
                .offset(x: 68, y: 70)
        }
        .frame(width: 312, height: 198)
        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
    }

    /// The paper strip across the top of the label: title, artist and the side.
    private var cassetteStrip: some View {
        HStack(spacing: 8) {
            Text(content.title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .frame(maxWidth: 150, alignment: .leading)
            Text(content.artist)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .opacity(0.6)
                .frame(maxWidth: 80, alignment: .leading)
            Spacer(minLength: 0)
            Text("A")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
        }
        .lineLimit(1)
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 12)
        .background(ShareCard.paper, in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8, style: .continuous))
    }

    /// Tape wound on two reels, more on the left, the reels turning twice per loop.
    private var tapeWindow: some View {
        let turn = Angle.radians(phase * 4 * .pi)
        return Canvas { context, size in
            let (width, height) = (size.width, size.height)
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: height / 2),
                         with: .color(Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.88)))
            let tape = Color(red: 0.27, green: 0.19, blue: 0.14)
            context.fill(Path(CGRect(x: 58, y: 15, width: width - 116, height: 22)), with: .color(tape))
            let left = CGPoint(x: 28, y: height / 2)
            let right = CGPoint(x: width - 28, y: height / 2)
            context.fill(Self.circle(left, radius: 24), with: .color(tape))
            context.fill(Self.circle(right, radius: 20), with: .color(tape))
            for middle in [left, right] {
                var reel = context
                reel.translateBy(x: middle.x, y: middle.y)
                reel.scaleBy(x: 0.7, y: 0.7)
                reel.rotate(by: turn)
                reel.stroke(Self.circle(.zero, radius: 22.5), with: .color(.white.opacity(0.85)),
                            style: StrokeStyle(lineWidth: 7, dash: [5, 5]))
                reel.fill(Self.circle(.zero, radius: 7), with: .color(.white.opacity(0.9)))
            }
        }
    }

    /// The dark shell: a screw in each corner and the trapezoid notch with two holes at the bottom.
    private static func drawCassetteShell(in context: GraphicsContext, size: CGSize) {
        let (width, height) = (size.width, size.height)
        context.fill(
            Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 14, style: .continuous),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.2, green: 0.2, blue: 0.23), Color(red: 0.13, green: 0.13, blue: 0.15)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: height)
            )
        )
        for screw in [CGPoint(x: 12, y: 12), CGPoint(x: width - 12, y: 12),
                      CGPoint(x: 12, y: height - 12), CGPoint(x: width - 12, y: height - 12)] {
            context.fill(circle(screw, radius: 4), with: .color(Color(red: 0.07, green: 0.07, blue: 0.08)))
            context.fill(circle(screw, radius: 3), with: .color(Color(red: 0.47, green: 0.47, blue: 0.5)))
        }
        let left: CGFloat = 56
        let (right, top) = (width - 56, height - 36)
        var notch = Path()
        notch.addLines([CGPoint(x: left + 18, y: top), CGPoint(x: right - 18, y: top),
                        CGPoint(x: right, y: height), CGPoint(x: left, y: height)])
        notch.closeSubpath()
        context.fill(notch, with: .color(Color(red: 0.11, green: 0.11, blue: 0.13)))
        for share in [0.3, 0.7] {
            let hole = CGPoint(x: left + (right - left) * share, y: top + 20)
            context.fill(circle(hole, radius: 4), with: .color(Color(white: 0.05)))
        }
    }

    private static func circle(_ center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The record half out of its sleeve, turning once per loop.
    private var vinyl: some View {
        let side: CGFloat = 200
        return VStack(spacing: 14) {
            ZStack(alignment: .leading) {
                record(side: side)
                    .rotationEffect(.degrees(phase * 360))
                    .offset(x: 70)
                coverImage
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 10, x: 4, y: 6)
            }
            .frame(width: side + 70, alignment: .leading)
            titles(titleSize: 18, alignment: .center, color: .white, lineLimit: 1)
                .shadow(color: .black.opacity(0.35), radius: 3)
                .frame(width: 280)
        }
    }

    /// The cover printed on a CD, turning once per loop.
    private var cd: some View {
        let side: CGFloat = 250
        return VStack(spacing: 16) {
            ZStack {
                coverImage
                    .frame(width: side, height: side)
                // Rainbow sheen of the disc surface.
                Circle()
                    .fill(AngularGradient(colors: [.clear, .cyan.opacity(0.25), .clear, .pink.opacity(0.22), .clear, .yellow.opacity(0.2), .clear], center: .center))
                    .blendMode(.screen)
                // The clear plastic ring round the hole.
                Circle()
                    .fill(.white.opacity(0.35))
                    .frame(width: side * 0.3, height: side * 0.3)
                Circle()
                    .stroke(.white.opacity(0.5), lineWidth: 1)
                    .frame(width: side * 0.3, height: side * 0.3)
                Circle()
                    .frame(width: side * 0.12, height: side * 0.12)
                    .blendMode(.destinationOut)
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .compositingGroup()
            .overlay { Circle().stroke(.white.opacity(0.35), lineWidth: 1) }
            .rotationEffect(.degrees(phase * 360))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
            titles(titleSize: 18, alignment: .center, color: .white, lineLimit: 1)
                .shadow(color: .black.opacity(0.35), radius: 3)
                .frame(width: 280)
        }
    }

    private func record(side: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.07))
            ForEach(0..<9, id: \.self) { ring in
                Circle()
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                    .padding(CGFloat(10 + ring * 7))
            }
            // Light catching the grooves.
            Circle()
                .fill(AngularGradient(colors: [.clear, .white.opacity(0.12), .clear, .clear, .white.opacity(0.08), .clear], center: .center))
            Circle()
                .fill(colors[1])
                .frame(width: side * 0.34, height: side * 0.34)
            Circle()
                .fill(Color.black)
                .frame(width: 8, height: 8)
        }
        .frame(width: side, height: side)
    }
}

// MARK: - Lines

struct ShareCardLinesView: View {
    let lines: [String]
    let kind: ShareCardText
    let colors: [Color]

    private static let ink = ShareCard.ink

    var body: some View {
        // ponytail: fixed sizes for 1–2 vs 3–4 lines; very long lines shrink via minimumScaleFactor.
        let fontSize: CGFloat = lines.count <= 2 ? 21 : 17
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                row(line, index: index, fontSize: fontSize)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
    }

    @ViewBuilder
    private func row(_ line: String, index: Int, fontSize: CGFloat) -> some View {
        let isEven = index.isMultiple(of: 2)
        switch kind {
        case .paper:
            Text(line)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .foregroundStyle(Self.ink)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(ShareCard.paper, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 0, y: 2)
                .rotationEffect(.degrees(isEven ? -1.5 : 1.5))
                .padding(.leading, isEven ? 0 : 18)
        case .marker:
            Text(line)
                .font(.custom("MarkerFelt-Wide", size: fontSize + 3))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .background(alignment: .bottom) {
                    // A highlighter stroke behind the lower half of the words.
                    Rectangle()
                        .fill(colors[1].opacity(0.85))
                        .frame(height: fontSize * 0.55)
                        .offset(y: -2)
                }
                .shadow(color: colors[0].opacity(0.9), radius: 0, x: 2, y: 2)
        case .typewriter:
            Text(line)
                .font(.custom("AmericanTypewriter-Semibold", size: fontSize - 2))
                .foregroundStyle(Self.ink)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.96, green: 0.94, blue: 0.89))
                .overlay(alignment: .leading) {
                    Rectangle().fill(colors[1]).frame(width: 4)
                }
        case .chat:
            chatBubble(line, isEven: isEven, fontSize: fontSize)
        }
    }

    /// The lines answer each other, like messages.
    private func chatBubble(_ line: String, isEven: Bool, fontSize: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 18, bottomLeadingRadius: isEven ? 4 : 18,
            bottomTrailingRadius: isEven ? 18 : 4, topTrailingRadius: 18, style: .continuous
        )
        return Text(line)
            .font(.system(size: fontSize - 1, weight: .semibold, design: .rounded))
            .foregroundStyle(Self.ink)
            .lineLimit(3)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(isEven ? Color.white : colors[2].mix(with: .white, by: 0.6), in: shape)
            .frame(maxWidth: .infinity, alignment: isEven ? .leading : .trailing)
    }
}
