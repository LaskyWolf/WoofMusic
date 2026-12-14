//
//  ShareCardStudio.swift
//  Trop
//

import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - Studio

/// The share card editor: a live preview, a tray of looks and stickers, and
/// Share as a photo or a 4-second looping video. The last look is remembered.
struct ShareCardStudio: View {
    let content: ShareCardContent

    @AppStorage("shareCard.background") private var backgroundRaw = ShareCardBackground.glow.rawValue
    @AppStorage("shareCard.frame") private var frameRaw = ShareCardFrame.polaroid.rawValue
    @AppStorage("shareCard.text") private var textRaw = ShareCardText.paper.rawValue
    @AppStorage("shareCard.palette") private var palette = 0
    @AppStorage("shareCard.timestamp") private var showsTimestamp = true
    @AppStorage("shareCard.code") private var showsCode = false
    @AppStorage("shareCard.video") private var exportsVideo = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var stickers: [ShareCardSticker] = []
    @State private var diceTrigger = 0
    @State private var exportProgress: Double?
    @State private var exportFailed = false

    static let stickerChoices = ["🐾", "✨", "🎧", "🌙", "💖", "🔥", "🐶", "🐺", "⭐️", "🎤"]

    private var style: ShareCardStyle {
        ShareCardStyle(
            background: ShareCardBackground(rawValue: backgroundRaw) ?? .glow,
            frame: ShareCardFrame(rawValue: frameRaw) ?? .polaroid,
            text: ShareCardText(rawValue: textRaw) ?? .paper,
            palette: palette,
            showsTimestamp: showsTimestamp,
            showsCode: showsCode
        )
    }

    private var hasTimestamp: Bool { content.startTime != nil }

    private var code: UIImage? {
        guard showsCode, let link = content.link(atLine: showsTimestamp) else { return nil }
        return ShareCard.qrCode(for: link)
    }

    var body: some View {
        let code = code
        // Landscape: the card beside its controls, so it isn't squeezed to a thumbnail.
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 20))
            : AnyLayout(VStackLayout(spacing: 14))
        layout {
            preview(code: code)
            VStack(spacing: 14) {
                tray
                shareRow(code: code)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Shuffle", systemImage: "dice", action: shuffle)
                    .accessibilityHint("Picks a random look. Shaking the iPhone does the same.")
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: diceTrigger)
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in shuffle() }
        .alert("Couldn't make the video", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again, or share the card as a photo.")
        }
    }

    // MARK: Preview

    private func preview(code: UIImage?) -> some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / ShareCard.size.width, proxy.size.height / ShareCard.size.height)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || exportProgress != nil)) { context in
                let phase = reduceMotion ? 0.3 : Self.phase(at: context.date)
                ShareCard(content: content, style: style, stickers: $stickers, phase: phase, code: code, editScale: scale)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: ShareCard.size.width * scale, height: ShareCard.size.height * scale, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
            // A bounce for each shuffle.
            .keyframeAnimator(initialValue: CGFloat(1), trigger: diceTrigger) { content, bounce in
                content.scaleEffect(reduceMotion ? 1 : bounce)
            } keyframes: { _ in
                CubicKeyframe(CGFloat(0.94), duration: 0.08)
                SpringKeyframe(CGFloat(1), duration: 0.35, spring: .bouncy)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Card preview. Drag stickers to move them, pinch to resize, tap to remove.")
    }

    /// One loop of the moving parts lasts as long as the video.
    static func phase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: ShareCardVideo.seconds) / ShareCardVideo.seconds
    }

    // MARK: Tray

    private var tray: some View {
        VStack(alignment: .leading, spacing: 10) {
            chipRow("Background", options: ShareCardBackground.allCases, selected: $backgroundRaw)
            chipRow("Frame", options: ShareCardFrame.allCases, selected: $frameRaw)
            if !content.lines.isEmpty {
                chipRow("Text", options: ShareCardText.allCases, selected: $textRaw)
            }
            HStack(alignment: .bottom, spacing: 16) {
                group("Colours") {
                    HStack(spacing: 8) {
                        ForEach(0..<ShareCardContent.paletteCount, id: \.self) { index in
                            paletteSwatch(index)
                        }
                    }
                }
                group("Stickers") { stickerStrip }
            }
            formatRow
        }
    }

    private var stickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if !stickers.isEmpty {
                    Button {
                        withAnimation(.spring(duration: 0.3)) { stickers.removeAll() }
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(width: 36, height: 36)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(IconPressStyle(motion: .deflate))
                    .accessibilityLabel("Remove all stickers")
                    .transition(.scale.combined(with: .opacity))
                }
                ForEach(Self.stickerChoices, id: \.self) { emoji in
                    Button { addSticker(emoji) } label: {
                        Text(verbatim: emoji)
                            .font(.title3)
                            .frame(width: 36, height: 36)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(IconPressStyle(motion: .pop))
                    .accessibilityLabel("Add \(emoji) sticker")
                }
            }
        }
    }

    private var formatRow: some View {
        HStack(spacing: 8) {
            if hasTimestamp {
                toggleChip("Time", systemImage: "play.circle", isOn: $showsTimestamp)
            }
            toggleChip("QR Code", systemImage: "qrcode", isOn: $showsCode)
            Spacer(minLength: 0)
            Picker("Format", selection: $exportsVideo) {
                Text("Photo").tag(false)
                Text("Video").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func chipRow<Option: ShareCardOption>(
        _ title: String, options: [Option], selected: Binding<String>
    ) -> some View {
        group(title) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(options) { option in
                        chip(option.title, isSelected: selected.wrappedValue == option.rawValue) {
                            selected.wrappedValue = option.rawValue
                        }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func toggleChip(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(isOn.wrappedValue ? Color.white : Color.primary)
                .background(isOn.wrappedValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private func paletteSwatch(_ index: Int) -> some View {
        let colors = content.palette(index)
        return Button { palette = index } label: {
            Circle()
                .fill(LinearGradient(colors: [colors[1], colors[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 30, height: 30)
                .overlay {
                    Circle().strokeBorder(palette == index ? Color.primary : Color.clear, lineWidth: 2)
                        .padding(-3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Colours \(index + 1)")
        .accessibilityAddTraits(palette == index ? .isSelected : [])
    }

    // MARK: Share

    private func shareRow(code: UIImage?) -> some View {
        HStack(spacing: 10) {
            Button {
                Task { await share(code: code) }
            } label: {
                Group {
                    if let exportProgress {
                        ProgressView(value: exportProgress)
                            .progressViewStyle(.linear)
                            .tint(.white)
                            .padding(.horizontal, 20)
                    } else {
                        Label(exportsVideo ? "Share Video" : "Share", systemImage: "square.and.arrow.up")
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(exportProgress != nil)

            if let link = content.link(atLine: showsTimestamp) {
                Button {
                    presentShareSheet(items: [link])
                } label: {
                    Image(systemName: "link")
                        .font(.headline)
                        .frame(width: 30)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityLabel("Share Link Only")
            }
        }
    }

    private func share(code: UIImage?) async {
        let link = content.link(atLine: showsTimestamp)
        if exportsVideo {
            exportProgress = 0
            defer { exportProgress = nil }
            do {
                let url = try await ShareCardVideo.export(content: content, style: style, stickers: stickers, code: code) { progress in
                    exportProgress = progress
                }
                presentShareSheet(items: [url])
            } catch {
                Log.player.error("SHARE_CARD video export failed: \(error)")
                exportFailed = true
            }
        } else if let image = ShareCard.render(content: content, style: style, stickers: stickers, code: code) {
            // The link rides along as the message.
            presentShareSheet(items: [UIImage(cgImage: image)] + (link.map { [$0.absoluteString] } ?? []))
        }
    }

    // MARK: Actions

    private func addSticker(_ emoji: String) {
        let spot = CGPoint(x: Double.random(in: 0.25...0.75), y: Double.random(in: 0.3...0.7))
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) {
            stickers.append(ShareCardSticker(emoji: emoji, position: spot))
        }
    }

    /// A random look: background, frame, text style and colours.
    private func shuffle() {
        guard exportProgress == nil else { return }
        withAnimation(.smooth(duration: 0.3)) {
            backgroundRaw = ShareCardBackground.allCases.randomElement()?.rawValue ?? backgroundRaw
            frameRaw = ShareCardFrame.allCases.randomElement()?.rawValue ?? frameRaw
            textRaw = ShareCardText.allCases.randomElement()?.rawValue ?? textRaw
            palette = Int.random(in: 0..<ShareCardContent.paletteCount)
        }
        diceTrigger += 1
    }
}

// MARK: - Video

/// Writes the card as a looping H.264 video: `seconds` long, one loop of the
/// moving parts, so it repeats without a jump.
@MainActor
enum ShareCardVideo {
    static let seconds = 4.0
    static let framesPerSecond: Int32 = 24
    private static let pixelSize = CGSize(width: 1080, height: 1920)

    enum ExportError: Error { case setup, frame }

    static func export(
        content: ShareCardContent, style: ShareCardStyle, stickers: [ShareCardSticker], code: UIImage?,
        progress: (Double) -> Void
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Woof Music Card.mp4")
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(pixelSize.width),
            AVVideoHeightKey: Int(pixelSize.height)
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(pixelSize.width),
            kCVPixelBufferHeightKey as String: Int(pixelSize.height)
        ])
        guard writer.canAdd(input) else { throw ExportError.setup }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ExportError.setup }
        writer.startSession(atSourceTime: .zero)

        let count = Int(seconds * Double(framesPerSecond))
        for frame in 0..<count {
            try Task.checkCancellation()
            let phase = Double(frame) / Double(count)
            guard let image = ShareCard.render(content: content, style: style, stickers: stickers, code: code, phase: phase) else {
                throw ExportError.frame
            }
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(10))
            }
            guard let pool = adaptor.pixelBufferPool, let buffer = pixelBuffer(from: image, pool: pool) else {
                throw ExportError.frame
            }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: framesPerSecond))
            progress(Double(frame + 1) / Double(count))
            // Lets the progress bar draw between frames.
            await Task.yield()
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ExportError.setup }
        return url
    }

    private static func pixelBuffer(from image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
        return buffer
    }
}

// MARK: - Shake

extension Notification.Name {
    /// Posted when the iPhone is shaken; the share card studio shuffles its look.
    static let deviceDidShake = Notification.Name("deviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}
