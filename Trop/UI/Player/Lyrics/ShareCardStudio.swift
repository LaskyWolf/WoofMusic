//
//  ShareCardStudio.swift
//  Trop
//

import AVFoundation
import CoreImage.CIFilterBuiltins
import Photos
import SwiftUI

// MARK: - Studio

/// The share card editor: the live card on top, and under it a sheet with a header,
/// tabs of looks, colours and stickers, and Copy, Save and Share. The last look is remembered.
struct ShareCardStudio: View {
    let content: ShareCardContent

    @AppStorage("shareCard.background") private var backgroundRaw = ShareCardBackground.glow.rawValue
    @AppStorage("shareCard.frame") private var frameRaw = ShareCardFrame.polaroid.rawValue
    @AppStorage("shareCard.text") private var textRaw = ShareCardText.paper.rawValue
    @AppStorage("shareCard.palette") private var palette = 0
    @AppStorage("shareCard.timestamp") private var showsTimestamp = true
    @AppStorage("shareCard.code") private var showsCode = false
    /// What Share sends when tapped: the last format picked from its menu.
    @AppStorage("shareCard.video") private var sharesVideo = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dismiss) private var dismiss
    @State private var pane = Pane.look
    /// Not saved: each card starts on the app's accent.
    @State private var colorName = SettingsStore.shared.accentName
    @State private var stickers: [ShareCardSticker] = []
    @State private var earned: [BadgeKind]?
    @State private var badgeCount = 0
    @State private var diceTrigger = 0
    @State private var exportProgress: Double?
    @State private var exportFailed = false
    @State private var notice: String?

    enum Pane: String, CaseIterable, Identifiable {
        case look = "Look", frame = "Frame", text = "Text", colours = "Colours", stickers = "Stickers", extras = "Extras"
        var id: Self { self }
    }

    private static let tile = CGSize(width: 58, height: 103)

    private var style: ShareCardStyle {
        ShareCardStyle(
            background: ShareCardBackground(rawValue: backgroundRaw) ?? .glow,
            frame: ShareCardFrame(rawValue: frameRaw) ?? .polaroid,
            text: ShareCardText(rawValue: textRaw) ?? .paper,
            palette: palette,
            colorName: colorName,
            showsTimestamp: showsTimestamp,
            showsCode: showsCode
        )
    }

    private var hasTimestamp: Bool { content.startTime != nil }
    private var link: URL? { content.link(atLine: showsTimestamp) }

    /// The sheet's tabs. Text only on a lyric card; Extras only when Time or the QR code applies.
    private var panes: [Pane] {
        Pane.allCases.filter { pane in
            switch pane {
            case .text: !content.lines.isEmpty
            case .extras: hasTimestamp || content.link(atLine: false) != nil
            default: true
            }
        }
    }

    private var code: UIImage? {
        guard showsCode, let link else { return nil }
        return ShareCard.qrCode(for: link)
    }

    var body: some View {
        let code = code
        // Landscape: the card beside its sheet, so it isn't squeezed to a thumbnail.
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        layout {
            preview(code: code)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            panel(code: code)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.impact(weight: .medium), trigger: diceTrigger)
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in shuffle() }
        .task { await loadBadges() }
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

    // MARK: Sheet

    private func panel(code: UIImage?) -> some View {
        VStack(spacing: 14) {
            header
            tabBar
            ScrollView {
                tabContent
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 210)
            actionBar(code: code)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Color(.secondarySystemBackground), in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .ignoresSafeArea(edges: .bottom)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            VStack(spacing: 1) {
                Text("Share card")
                    .font(.headline)
                Text(content.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            Button(action: shuffle) {
                Image(systemName: "dice")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle")
            .accessibilityHint("Picks a random look. Shaking the iPhone does the same.")
        }
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(panes) { option in
                    chip(option.rawValue, isSelected: pane == option) {
                        withAnimation(.snappy(duration: 0.2)) { pane = option }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch panes.contains(pane) ? pane : .look {
        case .look:
            tiles(ShareCardBackground.allCases, selected: $backgroundRaw) { style, option in style.background = option }
        case .frame:
            tiles(ShareCardFrame.allCases, selected: $frameRaw) { style, option in style.frame = option }
        case .text:
            HStack(spacing: 6) {
                ForEach(ShareCardText.allCases) { option in
                    chip(option.title, isSelected: textRaw == option.rawValue) { textRaw = option.rawValue }
                }
            }
        case .colours:
            colours
        case .stickers:
            stickerTray
        case .extras:
            HStack(spacing: 8) {
                if hasTimestamp {
                    toggleChip("Time", systemImage: "play.circle", isOn: $showsTimestamp)
                }
                if content.link(atLine: false) != nil {
                    toggleChip("QR Code", systemImage: "qrcode", isOn: $showsCode)
                }
            }
        }
    }

    /// A small picture of the card for each option, with its name under it.
    private func tiles<Option: ShareCardOption>(
        _ options: [Option], selected: Binding<String>, apply: @escaping (inout ShareCardStyle, Option) -> Void
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(options) { option in
                    let isSelected = selected.wrappedValue == option.rawValue
                    Button { selected.wrappedValue = option.rawValue } label: {
                        VStack(spacing: 6) {
                            tilePicture { apply(&$0, option) }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2.5)
                                        .padding(-3)
                                }
                            Text(option.title)
                                .font(.caption2.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .frame(width: Self.tile.width + 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(4)
        }
    }

    private func tilePicture(_ change: (inout ShareCardStyle) -> Void) -> some View {
        var tileStyle = style
        tileStyle.showsCode = false
        change(&tileStyle)
        let scale = Self.tile.width / ShareCard.size.width
        return ShareCard(content: content, style: tileStyle, stickers: .constant([]))
            .frame(width: ShareCard.size.width, height: ShareCard.size.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: Self.tile.width, height: Self.tile.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .drawingGroup()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var colours: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccentFamilyPicker(selection: colorName) { colorName = $0.name }
            if colorName != SettingsStore.shared.accentName {
                Button("Use my accent") { colorName = SettingsStore.shared.accentName }
                    .font(.footnote.weight(.semibold))
            }
            Text("Mix")
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ForEach(0..<ShareCardContent.paletteCount, id: \.self) { index in
                    paletteSwatch(index)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private func paletteSwatch(_ index: Int) -> some View {
        let colors = ShareCardContent.palette(accent: style.color, index: index)
        return Button { palette = index } label: {
            HStack(spacing: 0) {
                ForEach(colors.indices, id: \.self) { colors[$0] }
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(palette % ShareCardContent.paletteCount == index ? Color.primary : Color.clear, lineWidth: 2)
                    .padding(-4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mix \(index + 1)")
        .accessibilityAddTraits(palette % ShareCardContent.paletteCount == index ? .isSelected : [])
    }

    @ViewBuilder
    private var stickerTray: some View {
        if let earned {
            if earned.isEmpty {
                Text("Earn badges in Profile to unlock stickers.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                        if !stickers.isEmpty {
                            Button("Clear", role: .destructive) {
                                withAnimation(.snappy(duration: 0.2)) { stickers.removeAll() }
                            }
                            .font(.footnote.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .background(.quaternary, in: Circle())
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Remove all stickers")
                        }
                        ForEach(earned, id: \.self) { badge in
                            Button { addSticker(badge) } label: {
                                Sticker(art: badge.art)
                                    .frame(width: 42, height: 42)
                                    .frame(width: 48, height: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(ZoomPressStyle(scale: 0.9))
                            .accessibilityLabel("Add \(badge.name) sticker")
                        }
                    }
                    Text("\(earned.count) of \(badgeCount) badges earned. Earn more in Profile.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
        }
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? SettingsStore.shared.accentColor.readableInk : Color.primary)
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
                .foregroundStyle(isOn.wrappedValue ? SettingsStore.shared.accentColor.readableInk : Color.primary)
                .background(isOn.wrappedValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    // MARK: Actions bar

    private func actionBar(code: UIImage?) -> some View {
        HStack(spacing: 10) {
            Menu {
                Button("Copy Image", systemImage: "photo") { copyImage(code: code) }
                if let link {
                    Button("Copy Link", systemImage: "link") { copy(link) }
                }
            } label: {
                menuLabel("Copy", systemImage: "doc.on.doc")
            }
            Menu {
                Button("Save Image", systemImage: "photo") { Task { await saveImage(code: code) } }
                Button("Save Video", systemImage: "video") { Task { await saveVideo(code: code) } }
            } label: {
                menuLabel("Save", systemImage: "square.and.arrow.down")
            }
            Menu {
                Button("Share Image", systemImage: "photo") { sharesVideo = false; Task { await share(code: code) } }
                Button("Share Video", systemImage: "video") { sharesVideo = true; Task { await share(code: code) } }
            } label: {
                Group {
                    if let exportProgress {
                        ProgressView(value: exportProgress)
                            .progressViewStyle(.linear)
                            .tint(SettingsStore.shared.accentColor.readableInk)
                            .padding(.horizontal, 12)
                    } else {
                        Label(notice ?? "Share", systemImage: notice == nil ? "square.and.arrow.up" : "checkmark")
                            .font(.headline)
                    }
                }
                .foregroundStyle(SettingsStore.shared.accentColor.readableInk)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(.tint, in: Capsule())
            } primaryAction: {
                Task { await share(code: code) }
            }
            .disabled(exportProgress != nil)
        }
        .sensoryFeedback(.success, trigger: notice) { _, new in new != nil }
    }

    private func menuLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Label(title, systemImage: systemImage)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(.quaternary, in: Capsule())
    }

    private func image(code: UIImage?) -> UIImage? {
        ShareCard.render(content: content, style: style, stickers: stickers, code: code).map { UIImage(cgImage: $0) }
    }

    private func copyImage(code: UIImage?) {
        guard let image = image(code: code) else { return }
        UIPasteboard.general.image = image
        show("Copied")
    }

    private func copy(_ link: URL) {
        UIPasteboard.general.url = link
        show("Copied")
    }

    private func saveImage(code: UIImage?) async {
        guard let data = image(code: code)?.pngData() else { return }
        await save { PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil) }
    }

    private func saveVideo(code: UIImage?) async {
        guard let url = await exportVideo(code: code) else { return }
        await save { _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
    }

    private func save(_ change: @escaping @Sendable () -> Void) async {
        do {
            try await PHPhotoLibrary.shared().performChanges(change)
            show("Saved")
        } catch {
            Log.player.error("SHARE_CARD save to Photos failed: \(error)")
        }
    }

    private func share(code: UIImage?) async {
        if sharesVideo {
            guard let url = await exportVideo(code: code) else { return }
            presentShareSheet(items: [url])
        } else if let image = image(code: code) {
            // The link rides along as the message.
            presentShareSheet(items: [image] + (link.map { [$0.absoluteString] } ?? []))
        }
    }

    private func exportVideo(code: UIImage?) async -> URL? {
        exportProgress = 0
        defer { exportProgress = nil }
        do {
            return try await ShareCardVideo.export(content: content, style: style, stickers: stickers, code: code) { progress in
                exportProgress = progress
            }
        } catch {
            Log.player.error("SHARE_CARD video export failed: \(error)")
            exportFailed = true
            return nil
        }
    }

    /// A word in the Share button for a moment: "Copied", "Saved".
    private func show(_ word: String) {
        notice = word
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if notice == word { notice = nil }
        }
    }

    private func addSticker(_ badge: BadgeKind) {
        let spot = CGPoint(x: Double.random(in: 0.25...0.75), y: Double.random(in: 0.3...0.7))
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) {
            stickers.append(ShareCardSticker(badge: badge, position: spot))
        }
    }

    private func loadBadges() async {
        let badges = await RecapService.lifetimeBadges()
        earned = badges.filter(\.isUnlocked).map(\.kind)
        badgeCount = badges.count
    }

    /// A random look: background, frame, text style and mix.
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
