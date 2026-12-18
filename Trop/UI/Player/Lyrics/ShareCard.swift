//
//  ShareCard.swift
//  Trop
//

import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - Options

/// One choice in a row of the studio's tray.
protocol ShareCardOption: RawRepresentable, CaseIterable, Identifiable, Hashable where RawValue == String {
    var title: String { get }
}

enum ShareCardBackground: String, ShareCardOption {
    case glow, equalizer, paws, halftone, confetti
    var id: Self { self }

    var title: String {
        switch self {
        case .glow: "Cover Glow"
        case .equalizer: "Equalizer"
        case .paws: "Paws"
        case .halftone: "Halftone"
        case .confetti: "Confetti"
        }
    }
}

enum ShareCardFrame: String, ShareCardOption {
    case polaroid, ticket, cassette, vinyl, cd
    var id: Self { self }

    var title: String {
        switch self {
        case .polaroid: "Polaroid"
        case .ticket: "Ticket"
        case .cassette: "Cassette"
        case .vinyl: "Vinyl"
        case .cd: "CD"
        }
    }
}

enum ShareCardText: String, ShareCardOption {
    case paper, marker, typewriter, chat
    var id: Self { self }

    var title: String {
        switch self {
        case .paper: "Paper"
        case .marker: "Marker"
        case .typewriter: "Typewriter"
        case .chat: "Chat"
        }
    }
}

struct ShareCardStyle: Equatable {
    var background = ShareCardBackground.glow
    var frame = ShareCardFrame.polaroid
    var text = ShareCardText.paper
    /// Which of the five palettes mixed from `colorName`.
    var palette = 0
    /// The accent the palettes are mixed from. The studio starts on the app's accent.
    var colorName = SettingsStore.shared.accentName
    var showsTimestamp = true
    var showsCode = false

    var color: Color {
        AccentPreset.all.first { $0.name == colorName }?.color ?? SettingsStore.shared.accentColor
    }
}

/// An earned badge's sticker on the card, placed by the user.
struct ShareCardSticker: Identifiable, Equatable {
    let id = UUID()
    let badge: BadgeKind
    /// Centre, as a fraction of the card's width and height.
    var position: CGPoint
    var scale: CGFloat = 1
    /// Fixed lean, so stickers don't all stand straight.
    let tilt = Double.random(in: -14...14)
}

/// What a card shows, whatever its look.
struct ShareCardContent {
    let lines: [String]
    let title: String
    let artist: String
    let cover: UIImage?
    /// Where the first picked line starts, in seconds; nil for a song card.
    let startTime: TimeInterval?
    let videoId: String?

    /// The song link; with `atLine`, it starts playback at the first picked line.
    func link(atLine: Bool) -> URL? {
        guard let videoId, !LocalSong.isLocal(videoId) else { return nil }
        var address = "https://music.youtube.com/watch?v=\(videoId)"
        if atLine, let startTime, startTime >= 1 { address += "&t=\(Int(startTime))" }
        return URL(string: address)
    }

    static let paletteCount = 5

    /// Three colours mixed from `accent`: its deep, dark, light and pale shades in five combinations.
    static func palette(accent: Color, index: Int) -> [Color] {
        let deep = accent.mix(with: .black, by: 0.7)
        let dark = accent.mix(with: .black, by: 0.4)
        let light = accent.mix(with: .white, by: 0.35)
        let pale = accent.mix(with: .white, by: 0.75)
        switch index % paletteCount {
        case 0: return [deep, accent, light]
        case 1: return [dark, light, pale]
        case 2: return [deep, dark, accent]
        case 3: return [accent, light, pale]
        default: return [deep, accent, pale]
        }
    }
}

// MARK: - Card

/// The 9:16 share card: background, framed cover, picked lines, stickers and
/// a footer with the time and a QR code. `phase` (0..<1) is one loop of the
/// moving parts, so a still card and every video frame come from the same view.
struct ShareCard: View {
    let content: ShareCardContent
    let style: ShareCardStyle
    @Binding var stickers: [ShareCardSticker]
    var phase: Double = 0.3
    var code: UIImage?
    /// Points on screen per card point, while the studio edits the stickers.
    var editScale: CGFloat?

    static let size = CGSize(width: 360, height: 640)
    static let paper = Color(red: 1, green: 0.98, blue: 0.94)
    static let ink = Color(red: 0.11, green: 0.08, blue: 0.13)

    var body: some View {
        let colors = ShareCardContent.palette(accent: style.color, index: style.palette)
        VStack(spacing: 0) {
            ShareCardFrameView(content: content, kind: style.frame, colors: colors, phase: phase)
                .padding(.top, 52)
            Spacer(minLength: 16)
            if !content.lines.isEmpty {
                ShareCardLinesView(lines: content.lines, kind: style.text, colors: colors)
                    .layoutPriority(1)
            }
            Spacer(minLength: 16)
            footer(paw: colors[1])
                .padding(.horizontal, 24)
                .padding(.bottom, 26)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            ShareCardBackgroundView(kind: style.background, colors: colors, phase: phase)
        }
        .overlay { stickerLayer }
        .clipped()
    }

    private var timestamp: String? {
        guard style.showsTimestamp, let start = content.startTime else { return nil }
        return "▶ " + DurationFormat.playbackTime(start)
    }

    private func footer(paw: Color) -> some View {
        HStack(alignment: .bottom) {
            if code == nil { Spacer(minLength: 0) }
            VStack(alignment: code == nil ? .center : .leading, spacing: 6) {
                HStack(spacing: 3) {
                    // 14 pt of paw, plus room on each side for its white edge.
                    Canvas { context, size in
                        context.scaleBy(x: size.width / 120, y: size.height / 120)
                        context.translateBy(x: 10, y: 10)
                        context.drawSticker(.paw, color: paw)
                    }
                    .frame(width: 14 * 1.2, height: 14 * 1.2)
                    .rotationEffect(.degrees(-12))
                    Text("Woof Music")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(Self.ink)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Self.paper.opacity(0.92), in: Capsule())
                if let timestamp {
                    Text(timestamp)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                }
            }
            Spacer(minLength: 0)
            if let code {
                Image(uiImage: code)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .padding(6)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("QR code for the song")
            }
        }
    }

    private var stickerLayer: some View {
        ZStack {
            ForEach($stickers) { $sticker in
                ShareCardStickerView(sticker: $sticker, phase: phase, editScale: editScale) {
                    withAnimation(.spring(duration: 0.3)) { stickers.removeAll { $0.id == sticker.id } }
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// The card as a 1080×1920 image. ImageRenderer can't wait for async
    /// images, so the cover in `content` is already loaded.
    @MainActor
    static func render(
        content: ShareCardContent, style: ShareCardStyle, stickers: [ShareCardSticker], code: UIImage?, phase: Double = 0.3
    ) -> CGImage? {
        let renderer = ImageRenderer(content: ShareCard(
            content: content, style: style, stickers: .constant(stickers), phase: phase, code: code
        ))
        renderer.scale = 1080 / size.width
        return renderer.cgImage
    }

    /// A QR code of `url`, one pixel per module; draw it without interpolation.
    static func qrCode(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - Stickers

private struct ShareCardStickerView: View {
    @Binding var sticker: ShareCardSticker
    let phase: Double
    let editScale: CGFloat?
    let onRemove: () -> Void

    @State private var dragStart: CGPoint?
    @State private var scaleStart: CGFloat?

    var body: some View {
        // A gentle wiggle, twice per loop.
        let wiggle = sin(phase * 4 * .pi + sticker.tilt) * 6
        Sticker(art: sticker.badge.art)
            .frame(width: 60 * sticker.scale, height: 60 * sticker.scale)
            .rotationEffect(.degrees(sticker.tilt + wiggle))
            // Before position: after it, the view is card-sized and the gestures miss.
            .contentShape(Rectangle())
            .onTapGesture(perform: onRemove)
            .gesture(drag.simultaneously(with: pinch), including: editScale == nil ? .none : .all)
            .allowsHitTesting(editScale != nil)
            .position(x: sticker.position.x * ShareCard.size.width, y: sticker.position.y * ShareCard.size.height)
            .accessibilityLabel("\(sticker.badge.name) sticker")
            .accessibilityAction(named: "Remove", onRemove)
    }

    /// Global coordinates, divided by the preview scale: the card is drawn scaled down in the studio.
    private var drag: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { value in
                let scale = editScale ?? 1
                let start = dragStart ?? sticker.position
                dragStart = start
                let x = start.x + value.translation.width / scale / ShareCard.size.width
                let y = start.y + value.translation.height / scale / ShareCard.size.height
                sticker.position = CGPoint(x: min(max(x, 0.05), 0.95), y: min(max(y, 0.05), 0.95))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = scaleStart ?? sticker.scale
                scaleStart = start
                sticker.scale = min(max(start * value.magnification, 0.5), 3)
            }
            .onEnded { _ in scaleStart = nil }
    }
}
