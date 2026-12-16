//
//  RecapStoryView.swift
//  Trop
//

import SwiftUI
import UIKit

extension View {
    /// Full-screen Woof Recap for `interval` while `isPresented` is true.
    func recapStory(isPresented: Binding<Bool>, interval: DateInterval) -> some View {
        fullScreenCover(isPresented: isPresented) {
            RecapStory(period: interval)
                .presentationBackground(.clear)
        }
    }
}

// MARK: - Look

/// A slide's colours: its ground, the text on it, softer text, and bars.
private struct RecapLook {
    let ground, ink, soft, bar: Color

    static let mint = RecapLook(
        ground: adaptive(0x52d3a2, 0x0b3a2a), ink: adaptive(0x04261a, 0xf3fff9),
        soft: adaptive(0x0b4130, 0xb9e3d1), bar: adaptive(0x0f7a56, 0x52d3a2)
    )
    static let sun = RecapLook(
        ground: adaptive(0xffe23a, 0x403600), ink: adaptive(0x1a1b20, 0xfffbe0),
        soft: adaptive(0x4a4110, 0xe9dc96), bar: adaptive(0xf09a1a, 0xf0a92b)
    )
    static let rose = RecapLook(
        ground: adaptive(0xffc4d8, 0x521535), ink: adaptive(0x4a0f2a, 0xfff0f6),
        soft: adaptive(0x742347, 0xf5bfd5), bar: adaptive(0xe0457f, 0xff7fae)
    )
    static let sky = RecapLook(
        ground: adaptive(0xbfe4ff, 0x12365f), ink: adaptive(0x0d2a52, 0xeff8ff),
        soft: adaptive(0x24497a, 0xb5d6f2), bar: adaptive(0x1f4fd8, 0x62a6ff)
    )
    static let night = RecapLook(
        ground: adaptive(0x23305f, 0x1b2449), ink: adaptive(0xeaf5ff, 0xeaf5ff),
        soft: adaptive(0xbccbee, 0xbccbee), bar: adaptive(0x8fa1d0, 0x8fa1d0)
    )

    /// The month's label and the biggest week, the same in light and dark.
    static let label = Color(hex: 0xffe23a)
    static let best = Color(hex: 0x1f4fd8)
    static let paper = Color(hex: 0xfdfdfb)
    static let paperInk = Color(hex: 0x1a1b20)
    static let paperSoft = Color(hex: 0x4a4c55)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }
}

private extension Text {
    /// The story's headings. They shrink before they're cut off.
    func recapTitle(_ size: CGFloat = 34, lines: Int = 2) -> some View {
        font(.bricolage(size, relativeTo: .title))
            .tracking(-0.02 * size)
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
    }
}

private extension View {
    /// Cuts a picture out with a white edge.
    func cutOut(_ shape: some InsettableShape, edge: CGFloat) -> some View {
        clipShape(shape)
            .overlay { shape.strokeBorder(.white, lineWidth: edge) }
            .stickerShadow()
    }
}

// MARK: - Story

/// Slides that move on by themselves. A tap on the left third goes back, and anywhere else goes on.
/// Holding pauses, and a swipe down or ✕ closes it.
private struct RecapStory: View {
    private enum Slide {
        case intro, time, artist, song, badges, summary

        var look: RecapLook {
            switch self {
            case .intro, .summary: .mint
            case .time: .sun
            case .artist: .rose
            case .song: .sky
            case .badges: .night
            }
        }
    }

    let period: DateInterval

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var stats: RecapStats?
    @State private var isLoading = true
    @State private var songCover: UIImage?
    @State private var artistPicture: UIImage?
    @State private var shareImage: UIImage?

    @State private var index = 0
    /// Goes up as each slide starts, so the timer also starts over when Back stays on the first one.
    @State private var slideRun = 0
    @State private var isPaused = false
    @State private var pressStart: Date?
    @State private var dragY: CGFloat = 0
    @State private var music = RecapMusic()

    /// The least height the slides are laid out for. A shorter screen shrinks them.
    private static let slideHeight: CGFloat = 740
    /// In landscape the slides keep this width.
    private static let slideWidth: CGFloat = 402
    private static let sidePadding: CGFloat = 24
    private static let closeDistance: CGFloat = 120
    private static let tapDistance: CGFloat = 12
    private static let tapSeconds = 0.3

    private var slides: [Slide] {
        guard let stats, !stats.isEmpty else { return [] }
        var list: [Slide] = [.intro, .time]
        if !stats.topArtists.isEmpty { list.append(.artist) }
        if stats.topSong != nil { list.append(.song) }
        if !stats.newBadges.isEmpty { list.append(.badges) }
        list.append(.summary)
        return list
    }

    private var slide: Slide? { slides.indices.contains(index) ? slides[index] : nil }
    private var look: RecapLook { slide?.look ?? .mint }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                look.ground.ignoresSafeArea()
                content(in: geometry.size)
                controls
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .animation(.easeInOut(duration: 0.35), value: index)
        }
        .foregroundStyle(look.ink)
        // The slides already use large text, and a slide can't scroll.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .offset(y: dragY)
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .sensoryFeedback(.selection, trigger: index)
        .onAppear {
            PlaySync.shared.start()
            music.pauseSong()
        }
        .onDisappear { music.stop() }
        .task(id: PlaySync.shared.changes) { await load() }
    }

    @ViewBuilder
    private func content(in size: CGSize) -> some View {
        if let stats, let slide {
            gestures(width: size.width)
            fitted(page(slide, stats), in: size)
                .id(index)
                .transition(.opacity)
            if slide == .summary {
                summaryButtons
                    .frame(maxWidth: Self.slideWidth)
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.bottom, DesignTokens.screenHPadding)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        } else if isLoading {
            ProgressView()
                .tint(look.ink)
        } else {
            emptyState
                .padding(.horizontal, Self.sidePadding)
        }
    }

    private func fitted(_ page: some View, in size: CGSize) -> some View {
        let scale = min(1, size.height / Self.slideHeight)
        let width = size.width > size.height ? Self.slideWidth : size.width / scale
        return page
            .padding(.horizontal, Self.sidePadding)
            .padding(.top, 96)
            .padding(.bottom, DesignTokens.screenHPadding)
            .frame(width: width, height: size.height / scale)
            .scaleEffect(scale)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Next Slide") { next() }
            .accessibilityAction(named: "Previous Slide") { previous() }
    }

    @ViewBuilder
    private func page(_ slide: Slide, _ stats: RecapStats) -> some View {
        let month = RecapService.monthName(period)
        switch slide {
        case .intro: IntroSlide(month: month, look: look)
        case .time: TimeSlide(stats: stats, look: look)
        case .artist: ArtistSlide(artists: stats.topArtists, picture: artistPicture, look: look)
        case .song: SongSlide(song: stats.topSong, cover: songCover, newBadge: stats.newBadges.first, look: look)
        case .badges: BadgesSlide(stats: stats, month: month, look: look)
        case .summary: SummarySlide(stats: stats, month: month)
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            if !slides.isEmpty {
                RecapProgress(
                    count: slides.count, index: index, slideRun: slideRun,
                    // With VoiceOver, the slides wait for its actions.
                    isTimed: !voiceOver, color: look.ink, isPaused: $isPaused, onFinish: next
                )
                .accessibilityElement()
                .accessibilityLabel("Slide \(index + 1) of \(slides.count)")
            }
            HStack {
                Text("Woof Recap").font(.subheadline.weight(.semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(ZoomPressStyle())
                .accessibilityLabel("Close")
            }
        }
        .padding(.leading, DesignTokens.screenHPadding)
        .padding(.trailing, 8)
        .padding(.top, 8)
    }

    /// One gesture for tapping, holding and swiping, so they can't get in each other's way.
    private func gestures(width: CGFloat) -> some View {
        Color.clear
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        if pressStart == nil { pressStart = value.time }
                        isPaused = true
                        dragY = max(0, value.translation.height)
                    }
                    .onEnded { pressEnded($0, width: width) }
            )
            .accessibilityHidden(true)
    }

    private func pressEnded(_ value: DragGesture.Value, width: CGFloat) {
        let held = value.time.timeIntervalSince(pressStart ?? value.time)
        pressStart = nil
        isPaused = false
        if value.translation.height > Self.closeDistance {
            dismiss()
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragY = 0 }
        let distance = hypot(value.translation.width, value.translation.height)
        guard distance < Self.tapDistance, held < Self.tapSeconds else { return }
        if value.startLocation.x < width / 3 { previous() } else { next() }
    }

    private func next() {
        guard index < slides.count - 1 else { return }
        slideRun += 1
        index += 1
    }

    private func previous() {
        slideRun += 1
        if index > 0 { index -= 1 }
    }

    private var summaryButtons: some View {
        HStack(spacing: 10) {
            Button {
                slideRun += 1
                index = 0
            } label: {
                buttonFace("Replay", icon: "arrow.counterclockwise")
                    .background(look.ink.opacity(0.13), in: .capsule)
            }
            if let shareImage {
                let image = Image(uiImage: shareImage)
                ShareLink(item: image, preview: SharePreview("Woof Recap", image: image)) {
                    buttonFace("Share", icon: "square.and.arrow.up")
                        .foregroundStyle(look.ground)
                        .background(look.ink, in: .capsule)
                }
            }
        }
        .buttonStyle(ZoomPressStyle())
    }

    private func buttonFace(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(.capsule)
    }

    private var emptyState: some View {
        VStack(spacing: DesignTokens.rowSpacing) {
            StandingPup().frame(height: 220)
            Text(stats == nil ? "The recap didn’t open" : "Nothing to sniff yet")
                .recapTitle(27)
            Text(stats == nil ? "Close it and try again." : "Play some music and come back.")
                .font(.body)
                .foregroundStyle(look.soft)
        }
        .multilineTextAlignment(.center)
    }

    private func load() async {
        let loaded = await RecapService.compute(for: period)
        guard !Task.isCancelled else { return }
        stats = loaded
        isLoading = false
        guard let loaded, !loaded.isEmpty else { return }
        if let song = loaded.topSong { music.play(songId: song.id) }
        // ImageRenderer can't wait for pictures, so the cover comes first.
        if let song = loaded.topSong {
            songCover = await Self.picture(DownloadCovers.shared.address(for: song.id, url: song.thumbnailUrl))
        }
        artistPicture = await Self.picture(loaded.topArtists.first?.thumbnailUrl)
        guard !Task.isCancelled else { return }
        let card = RecapShareCard(stats: loaded, month: RecapService.monthName(period), cover: songCover)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1080 / RecapShareCard.size.width
        shareImage = renderer.uiImage
    }

    private static func picture(_ address: String?) async -> UIImage? {
        guard let url = (ArtworkURLs.highRes(address) ?? address).flatMap(URL.init(string:)) else { return nil }
        return try? await ArtworkLoader.image(for: url)
    }
}

/// The bars on top, and the timer that fills them. They're on their own, so 20 steps a second don't redraw the slide.
private struct RecapProgress: View {
    let count: Int
    let index: Int
    let slideRun: Int
    let isTimed: Bool
    let color: Color
    /// A binding, so the running timer sees it change.
    @Binding var isPaused: Bool
    let onFinish: () -> Void

    @State private var progress = 0.0

    private static let slideSeconds = 4.0
    private static let step = 0.05

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { bar in
                Capsule()
                    .fill(color.opacity(0.24))
                    .overlay {
                        Rectangle()
                            .fill(color)
                            .scaleEffect(x: CGFloat(fill(bar)), anchor: .leading)
                    }
                    .clipShape(.capsule)
                    .frame(height: 4)
            }
        }
        .padding(.trailing, 8)
        .animation(.linear(duration: Self.step), value: progress)
        .task(id: "\(slideRun)-\(isTimed)") { await run() }
    }

    private func fill(_ bar: Int) -> Double {
        if bar == index { return isTimed ? progress : 1 }
        return bar < index ? 1 : 0
    }

    private func run() async {
        progress = 0
        guard isTimed else { return }
        while progress < 1 {
            try? await Task.sleep(for: .seconds(Self.step))
            if Task.isCancelled { return }
            if !isPaused { progress = min(1, progress + Self.step / Self.slideSeconds) }
        }
        onFinish()
    }
}

// MARK: - Entrances

private enum Entrance {
    /// Fades in on its way up.
    case rise
    /// Grows with a twist and goes a little too far, for covers.
    case zoom
    /// Springs out of nothing, for stickers and bars.
    case pop
}

/// With Reduce Motion, everything only fades in.
private struct EntranceModifier: ViewModifier {
    let style: Entrance
    let isShown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isMoved && style == .rise ? 14 : 0)
            .scaleEffect(isMoved ? startScale : 1)
            .rotationEffect(.degrees(isMoved && style == .zoom ? -10 : 0))
            .animation(animation, value: isShown)
    }

    private var isMoved: Bool { !isShown && !reduceMotion }

    private var startScale: CGFloat {
        switch style {
        case .rise: 1
        case .zoom: 0.3
        case .pop: 0.01
        }
    }

    private var animation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.3).delay(delay) }
        return switch style {
        case .rise: .easeOut(duration: 0.6).delay(delay)
        case .zoom: .spring(response: 0.8, dampingFraction: 0.6).delay(delay)
        case .pop: .spring(response: 0.5, dampingFraction: 0.5).delay(delay)
        }
    }
}

private extension View {
    func entrance(_ style: Entrance, _ isShown: Bool, delay: Double) -> some View {
        modifier(EntranceModifier(style: style, isShown: isShown, delay: delay))
    }
}

/// Tells a slide when it's on screen, so its parts can come in.
private struct Appearing<Content: View>: View {
    var alignment = Alignment.topLeading
    @ViewBuilder let content: (Bool) -> Content
    @State private var isShown = false

    var body: some View {
        content(isShown)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .onAppear { isShown = true }
    }
}

// MARK: - Slides

private enum RecapText {
    /// Such as "1 day, 23 hours".
    static func time(_ seconds: Int, units: Int = 2) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: units))
    }

    /// Such as "7h".
    static func shortTime(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow, maximumUnitCount: 1))
    }

    static func count(_ number: Int, _ word: String) -> String {
        "\(number.formatted()) \(word)\(number == 1 ? "" : "s")"
    }
}

private struct IntroSlide: View {
    let month: String
    let look: RecapLook

    var body: some View {
        Appearing { isShown in
            VStack(alignment: .leading, spacing: 22) {
                Text("Your month in music")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.1)
                StickerLabel(text: month, fill: RecapLook.label, size: 54, style: .largeTitle)
                    .rotationEffect(.degrees(-5))
                    .entrance(.pop, isShown, delay: 0.4)
                Text("The pup kept track. Let’s hear what you played.")
                    .font(.body)
                    .foregroundStyle(look.soft)
                    .entrance(.rise, isShown, delay: 0.8)
                pup(isShown)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .accessibilityHidden(true)
            }
        }
    }

    private func pup(_ isShown: Bool) -> some View {
        StandingPup()
            .frame(maxWidth: 300)
            .entrance(.rise, isShown, delay: 0.2)
            .overlay(alignment: .topLeading) {
                sticker(RecapBadge.Kind.bingeListener.art, size: 112, degrees: -12)
                    .entrance(.pop, isShown, delay: 1)
                    .offset(x: -33, y: 67)
            }
            .overlay(alignment: .topTrailing) {
                sticker(.heart, size: 92, degrees: 11)
                    .entrance(.pop, isShown, delay: 1.2)
                    .offset(x: 23, y: 31)
            }
            .overlay(alignment: .bottomTrailing) {
                sticker(RecapBadge.Kind.podcastSage.art, size: 100, degrees: 8)
                    .entrance(.pop, isShown, delay: 1.4)
                    .offset(x: 33, y: -84)
            }
    }

    private func sticker(_ art: StickerArt, size: CGFloat, degrees: Double) -> some View {
        Sticker(art: art)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(degrees))
    }
}

private struct TimeSlide: View {
    let stats: RecapStats
    let look: RecapLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counted = 0

    private static let barHeight: CGFloat = 200
    private static let shortestBar: CGFloat = 26
    private static let barEdge: CGFloat = 5
    private static let barRadius: CGFloat = 13

    var body: some View {
        Appearing { isShown in
            VStack(alignment: .leading, spacing: 0) {
                Text("You listened for")
                    .recapTitle(lines: 1)
                    // Room for the clock.
                    .padding(.trailing, 84)
                    .entrance(.rise, isShown, delay: 0.1)
                Text(counted, format: .number)
                    .font(.bricolage(fixedSize: 104))
                    .tracking(-4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(counted)))
                    .accessibilityLabel(stats.totalMinutes.formatted())
                Text(stats.totalMinutes == 1 ? "minute" : "minutes")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.4)
                Text(summary)
                    .font(.body)
                    .foregroundStyle(look.soft)
                    .padding(.top, DesignTokens.rowSpacing)
                    .entrance(.rise, isShown, delay: 1.4)
                Spacer(minLength: DesignTokens.rowSpacing)
                if bestWeek == nil {
                    // Too early in the month to compare weeks.
                    StandingPup()
                        .frame(maxWidth: .infinity, maxHeight: 320)
                        .entrance(.rise, isShown, delay: 1.8)
                } else {
                    weeks(isShown)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Sticker(art: .clock)
                .frame(width: 92, height: 92)
                .rotationEffect(.degrees(9))
                .offset(x: 10, y: -20)
                .accessibilityHidden(true)
        }
        .task { await countUp() }
    }

    private var bestWeek: Int? {
        let weeks = stats.weeklyMinutes
        guard weeks.count > 1 else { return nil }
        return weeks.indices.max { weeks[$0] < weeks[$1] }
    }

    private var summary: String {
        let total = "That’s \(RecapText.time(stats.totalMinutes * 60)) of tail-wagging."
        guard let bestWeek else { return total }
        let time = RecapText.time(stats.weeklyMinutes[bestWeek] * 60, units: 1)
        return "\(total) Week \(bestWeek + 1) was your loudest, with \(time)."
    }

    private func weeks(_ isShown: Bool) -> some View {
        HStack(alignment: .bottom, spacing: DesignTokens.rowSpacing) {
            ForEach(stats.weeklyMinutes.indices, id: \.self) { week in
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: Self.barRadius + Self.barEdge, style: .continuous)
                        .fill(.white)
                        .overlay {
                            RoundedRectangle(cornerRadius: Self.barRadius, style: .continuous)
                                .fill(week == bestWeek ? RecapLook.best : look.bar)
                                .padding(Self.barEdge)
                        }
                        .stickerShadow()
                        .frame(height: height(of: week))
                        .entrance(.pop, isShown, delay: 1.8 + Double(week) * 0.15)
                    Text("Week \(week + 1)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func height(of week: Int) -> CGFloat {
        let most = CGFloat(max(1, stats.weeklyMinutes.max() ?? 1))
        return max(Self.shortestBar, Self.barHeight * CGFloat(stats.weeklyMinutes[week]) / most)
    }

    /// Counts up for about 1.2 seconds, slower towards the end.
    private func countUp() async {
        let total = stats.totalMinutes
        guard !reduceMotion else {
            counted = total
            return
        }
        try? await Task.sleep(for: .seconds(0.4))
        let steps = 24
        for step in 1...steps {
            try? await Task.sleep(for: .seconds(0.05))
            if Task.isCancelled { return }
            let left = 1 - Double(step) / Double(steps)
            let share = 1 - left * left * left
            withAnimation(.snappy(duration: 0.1)) { counted = Int((Double(total) * share).rounded()) }
        }
    }
}

private struct ArtistSlide: View {
    let artists: [RecapStats.Artist]
    let picture: UIImage?
    let look: RecapLook

    private static let pictureSize: CGFloat = 204

    var body: some View {
        Appearing(alignment: .top) { isShown in
            VStack(spacing: 0) {
                Text("Your top artist")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.1)
                if let top = artists.first {
                    RecapCover(picture: picture, icon: "person.fill")
                        .frame(width: Self.pictureSize, height: Self.pictureSize)
                        .cutOut(Circle(), edge: 10)
                        .rotationEffect(.degrees(-4))
                        .entrance(.zoom, isShown, delay: 0.3)
                        .padding(.top, 30)
                    StickerLabel(text: top.name, size: 34, style: .title)
                        .rotationEffect(.degrees(3))
                        .entrance(.pop, isShown, delay: 1)
                        .padding(.top, -26)
                    Text("\(RecapText.time(top.minutes * 60, units: 1)) over \(RecapText.count(top.plays, "play"))")
                        .font(.body)
                        .foregroundStyle(look.soft)
                        .padding(.top, 14)
                        .entrance(.rise, isShown, delay: 1.3)
                }
                Spacer(minLength: DesignTokens.rowSpacing)
                others
                    .entrance(.rise, isShown, delay: 2)
            }
        }
    }

    private var others: some View {
        VStack(spacing: 14) {
            ForEach(Array(artists.enumerated()).dropFirst(), id: \.offset) { place, artist in
                HStack(spacing: DesignTokens.rowSpacing) {
                    Text("\(place + 1)")
                        .font(.bricolage(20, relativeTo: .title3))
                        .frame(minWidth: 18)
                    AsyncImageView(url: artist.thumbnailUrl)
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .accessibilityHidden(true)
                    Text(artist.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(RecapText.shortTime(artist.minutes * 60))
                        .font(.body)
                        .foregroundStyle(look.soft)
                }
            }
        }
    }
}

private struct SongSlide: View {
    let song: RecapStats.Song?
    let cover: UIImage?
    let newBadge: RecapBadge?
    let look: RecapLook
    @State private var isBadgeShown = false

    private static let coverSize: CGFloat = 204
    private static let badgeDelay = 1.8

    var body: some View {
        Appearing(alignment: .top) { isShown in
            VStack(spacing: 0) {
                Text("Your top song")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.1)
                if let song {
                    RecapCover(picture: cover)
                        .frame(width: Self.coverSize, height: Self.coverSize)
                        .cutOut(RoundedRectangle(cornerRadius: 24, style: .continuous), edge: 8)
                        .rotationEffect(.degrees(-3))
                        .entrance(.zoom, isShown, delay: 0.3)
                        .padding(.top, 32)
                        .padding(.bottom, 26)
                    Text(song.title)
                        .recapTitle(27, lines: 3)
                        .entrance(.rise, isShown, delay: 0.9)
                    Text(detail(of: song))
                        .font(.body)
                        .foregroundStyle(look.soft)
                        .padding(.top, 10)
                        .entrance(.rise, isShown, delay: 1.1)
                }
                Spacer(minLength: DesignTokens.rowSpacing)
                if let newBadge { earned(newBadge, isShown) }
            }
            .multilineTextAlignment(.center)
        }
    }

    private func earned(_ badge: RecapBadge, _ isShown: Bool) -> some View {
        HStack(spacing: 14) {
            Sticker(art: badge.kind.art)
                .frame(width: 116, height: 116)
                .rotationEffect(.degrees(-7))
                .entrance(.pop, isShown, delay: Self.badgeDelay)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.cardInnerSpacing) {
                Text(badge.kind.name).recapTitle(27)
                Text("New badge: \(badge.kind.summary)")
                    .font(.body)
                    .foregroundStyle(look.soft)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .entrance(.rise, isShown, delay: Self.badgeDelay)
        }
        .sensoryFeedback(.success, trigger: isBadgeShown)
        .task {
            try? await Task.sleep(for: .seconds(Self.badgeDelay))
            if !Task.isCancelled { isBadgeShown = true }
        }
    }

    private func detail(of song: RecapStats.Song) -> String {
        [song.artist, "Played \(RecapText.count(song.plays, "time"))"].compactMap { $0 }.joined(separator: "\n")
    }
}

/// A picture, or an icon while it loads or when there is none.
private struct RecapCover: View {
    let picture: UIImage?
    var icon = "music.note"

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Image(systemName: icon).font(.largeTitle)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

private struct BadgesSlide: View {
    let stats: RecapStats
    let month: String
    let look: RecapLook

    /// How far each place leans, in degrees.
    private static let leans = [-7.0, 5, 4, -5, 6, -3]
    /// As many as fit on a small iPhone.
    private static let limit = 12

    private var summary: String {
        let earned = "You’ve earned \(stats.unlocked.count) of \(stats.badges.count)"
        let more = stats.newBadges.count - Self.limit
        if more <= 0 { return earned }
        return more == 1
            ? "\(earned). The other new one is on your profile."
            : "\(earned). The other \(more) new ones are on your profile."
    }

    var body: some View {
        let count = stats.newBadges.count
        let badges = stats.newBadges.prefix(Self.limit)
        let columns = badges.count <= 4 ? 2 : (badges.count <= 9 ? 3 : 4)
        let size: CGFloat = columns == 2 ? 142 : (columns == 3 ? 100 : 62)
        Appearing { isShown in
            VStack(alignment: .leading, spacing: 8) {
                Text("\(RecapText.count(count, "new badge")) in \(month)")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.1)
                Text(summary)
                    .font(.body)
                    .foregroundStyle(look.soft)
                    .entrance(.rise, isShown, delay: 0.3)
                Spacer(minLength: 0)
                let grid = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: columns)
                LazyVGrid(columns: grid, spacing: columns == 4 ? 12 : 24) {
                    ForEach(Array(badges.enumerated()), id: \.element.id) { place, badge in
                        VStack(spacing: DesignTokens.cardInnerSpacing) {
                            Sticker(art: badge.kind.art)
                                .frame(width: size, height: size)
                                .rotationEffect(.degrees(Self.leans[place % Self.leans.count]))
                                .accessibilityHidden(true)
                            Text(badge.kind.name)
                                .recapTitle(columns == 4 ? 13 : 19, lines: columns == 4 ? 2 : 1)
                                .multilineTextAlignment(.center)
                        }
                        .entrance(.pop, isShown, delay: 0.6 + Double(place) * 0.15)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// The story's buttons go under this.
private struct SummarySlide: View {
    let stats: RecapStats
    let month: String

    /// Only the pup's head shows above the paper.
    private static let pupWidth: CGFloat = 200
    private static let headHeight: CGFloat = 146

    var body: some View {
        Appearing(alignment: .top) { isShown in
            VStack(alignment: .leading, spacing: 18) {
                Text("That was your \(month)")
                    .recapTitle()
                    .entrance(.rise, isShown, delay: 0.1)
                VStack(spacing: -10) {
                    StandingPup()
                        .frame(width: Self.pupWidth, height: Self.pupWidth / StandingPup.aspect)
                        .frame(height: Self.headHeight, alignment: .top)
                        .clipped()
                        .entrance(.rise, isShown, delay: 0.6)
                    paper
                        .entrance(.rise, isShown, delay: 0.3)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var paper: some View {
        VStack(spacing: 30) {
            row("Time", RecapText.count(stats.totalMinutes, "minute"))
            if let artist = stats.topArtists.first { row("Top artist", artist.name) }
            if let song = stats.topSong { row("Top song", song.title) }
            HStack(spacing: 0) {
                Text("Badges").foregroundStyle(RecapLook.paperSoft)
                Spacer(minLength: DesignTokens.rowSpacing)
                RecapBadgeRow(badges: stats.unlocked, size: 40, limit: 3)
            }
        }
        .font(.body)
        .foregroundStyle(RecapLook.paperInk)
        .padding(.vertical, 32)
        .padding(.horizontal, 22)
        .background(RecapLook.paper, in: .rect(cornerRadius: 26, style: .continuous))
        .stickerShadow()
        .rotationEffect(.degrees(-1.5))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: DesignTokens.rowSpacing) {
            Text(title)
                .foregroundStyle(RecapLook.paperSoft)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(value)
                .font(.bricolage(20, relativeTo: .title3))
                .lineLimit(1)
        }
    }
}

/// The first badges as small stickers, then how many more there are.
private struct RecapBadgeRow: View {
    let badges: [RecapBadge]
    let size: CGFloat
    let limit: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(badges.prefix(limit)) { badge in
                Sticker(art: badge.kind.art)
                    .frame(width: size, height: size)
                    .accessibilityLabel(badge.kind.name)
            }
            if badges.count > limit {
                Text("+\(badges.count - limit)")
            } else if badges.isEmpty {
                Text("None yet")
            }
        }
        .font(.bricolage(20, relativeTo: .title3))
    }
}

// MARK: - Share

/// The picture to share. It's always light, so it looks the same on every phone.
private struct RecapShareCard: View {
    let stats: RecapStats
    let month: String
    let cover: UIImage?

    static let size = CGSize(width: 360, height: 640)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("My month in music", 24)
            StickerLabel(text: month, fill: RecapLook.label, size: 42, style: .largeTitle)
                .rotationEffect(.degrees(-4))
                .padding(.top, 10)
            title(stats.totalMinutes.formatted(), 84)
                .padding(.top, 12)
            title(stats.totalMinutes == 1 ? "minute listened" : "minutes listened", 22)
            if let song = stats.topSong { top(song) }
            if let artist = stats.topArtists.first {
                title(artist.name, 22)
                    .padding(.top, 18)
                    // The pup's ears come up this far.
                    .padding(.trailing, 110)
                Text("My top artist").font(.system(size: 16))
            }
            Spacer(minLength: 0)
        }
        .padding(30)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) {
            StandingPup()
                .frame(width: 124)
                .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            if !stats.unlocked.isEmpty {
                RecapBadgeRow(badges: stats.newBadges.isEmpty ? stats.unlocked : stats.newBadges, size: 56, limit: 3)
                    .padding(20)
            }
        }
        .foregroundStyle(WoofLook.light.ink)
        .background(WoofLook.light.ground)
        .clipped()
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private func top(_ song: RecapStats.Song) -> some View {
        HStack(spacing: 14) {
            RecapCover(picture: cover)
                .frame(width: 104, height: 104)
                .cutOut(RoundedRectangle(cornerRadius: 14, style: .continuous), edge: 5)
                .rotationEffect(.degrees(-3))
            title(song.title, 18, lines: 3)
        }
        .padding(.top, 20)
    }

    private func title(_ text: String, _ size: CGFloat, lines: Int = 1) -> some View {
        Text(text)
            .font(.bricolage(fixedSize: size))
            .tracking(-0.02 * size)
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
    }
}
