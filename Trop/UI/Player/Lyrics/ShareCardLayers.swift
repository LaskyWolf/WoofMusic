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
    private var paws: some View {
        let ink = Color.white.opacity(0.3)
        return ZStack {
            colors[1]
            Canvas { context, size in
                let cell: CGFloat = 64
                var row = 0
                var y = -cell - CGFloat(phase) * cell * 2
                while y < size.height + cell {
                    var x = -cell + CGFloat(phase) * cell + (row.isMultiple(of: 2) ? 0 : cell / 2)
                    while x < size.width + cell {
                        Self.drawPaw(in: &context, at: CGPoint(x: x, y: y), size: 22, tilt: row.isMultiple(of: 2) ? -0.3 : 0.3, color: ink)
                        x += cell
                    }
                    y += cell
                    row += 1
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

    static func drawPaw(in context: inout GraphicsContext, at center: CGPoint, size: CGFloat, tilt: Double, color: Color) {
        var paw = context
        paw.translateBy(x: center.x, y: center.y)
        paw.rotate(by: .radians(tilt))
        let pad = CGRect(x: -size * 0.32, y: -size * 0.05, width: size * 0.64, height: size * 0.5)
        paw.fill(Path(ellipseIn: pad), with: .color(color))
        let toes: [CGPoint] = [
            CGPoint(x: -size * 0.36, y: -size * 0.2), CGPoint(x: -size * 0.13, y: -size * 0.38),
            CGPoint(x: size * 0.13, y: -size * 0.38), CGPoint(x: size * 0.36, y: -size * 0.2)
        ]
        let toe = size * 0.2
        for point in toes {
            paw.fill(Path(ellipseIn: CGRect(x: point.x - toe / 2, y: point.y - toe / 2, width: toe, height: toe * 1.15)), with: .color(color))
        }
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

    /// A tape with the title on its label and reels that turn.
    private var cassette: some View {
        let turn = Angle.degrees(phase * 720)
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                coverImage
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("SIDE A")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Self.ink.opacity(0.55))
                    titles(titleSize: 16, alignment: .leading, color: Self.ink, lineLimit: 1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(colors[2].mix(with: .white, by: 0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack(spacing: 44) {
                ForEach(0..<2, id: \.self) { _ in
                    Circle()
                        .strokeBorder(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 7, dash: [5, 5]))
                        .frame(width: 52, height: 52)
                        .overlay(Circle().fill(Color.white.opacity(0.9)).frame(width: 14, height: 14))
                        .rotationEffect(turn)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 30)
            .background(Color.black.opacity(0.35), in: Capsule())
        }
        .padding(14)
        .frame(width: 300)
        .background(Color(red: 0.13, green: 0.13, blue: 0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
        .rotationEffect(.degrees(-2))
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
