//
//  LyricsView.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

import NaturalLanguage
import SwiftUI
import Translation

struct LyricsView: View {
    /// Point size of a lyric line.
    static let lineFontSize: Double = 18
    private let np = NowPlaying.shared
    private let player = PlayerController.shared
    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var showLyrics: Bool
    @AppStorage(LyricsState.karaokeEnabledKey) private var karaokeEnabled = false

    @State private var lines: [LyricLine] = []
    @State private var isLoading = true
    @State private var activeIndex: Int = 0
    @State private var instrumentalGaps: [InstrumentalGap] = []
    @State private var romanizedLines: [String?] = []
    /// Each line in the device language, when "Translate Lyrics" is on.
    @State private var translatedLines: [String?] = []
    @State private var translationConfig: TranslationSession.Configuration?

    struct InstrumentalGap {
        let afterIndex: Int
        let start: TimeInterval
        let end: TimeInterval
    }

    // MARK: - Auto-scroll & Re-sync

    @State private var isAutoScrollEnabled = true
    @State private var userHasScrolled = false
    @State private var hasPositionedInitialLyrics = false
    @State private var scrollProxy: ScrollViewProxy?
    @State private var loadGeneration = 0

    /// Karaoke runs only on lyrics with word timing; then the panel's own
    /// chrome (title, provider caption) steps aside.
    private var isKaraoke: Bool { karaokeEnabled && LyricsState.shared.hasWordTiming }

    /// Bumped on each karaoke start; the lines cascade in from below.
    @State private var cascadeTrigger = 0
    /// Karaoke started before the lines loaded: they cascade when they arrive.
    @State private var cascadePending = false
    /// The long-pressed line the share card composer opens with.
    @State private var shareCardLine: LyricLine?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            lyricsBody
                .layoutPriority(1)
        }
        .background { LyricsTimeTracker(onTimeChange: updateActiveLine) }
        .onAppear { if isKaraoke { karaokeDidChange() } }
        .onChange(of: isKaraoke) { _, _ in karaokeDidChange() }
        .onChange(of: lines.isEmpty) { _, isEmpty in
            guard !isEmpty, cascadePending else { return }
            cascadePending = false
            cascadeTrigger += 1
        }
        .task(id: np.videoId) { await loadLyrics() }
        .onChange(of: settings.lyricsOffsetSeconds) { _, _ in updateActiveLine() }
        .onChange(of: settings.romanizeCurrentTrack) { _, _ in
            Task { await rebuildRomanization() }
        }
        .onChange(of: settings.translateLyrics) { _, _ in prepareTranslation() }
        .onChange(of: settings.translateLanguage) { _, _ in prepareTranslation() }
        .translationTask(translationConfig) { session in
            await translate(with: session)
        }
        .onChange(of: LyricsState.shared.refreshToken) { _, _ in
            Task { await loadLyrics() }
        }
        .sheet(item: $shareCardLine) { line in
            LyricShareComposer(videoId: np.videoId ?? "", lines: lines, initialLineID: line.id)
        }
    }

    /// Karaoke turned on (menu toggle, word-timed lyrics arriving, or the
    /// panel opening with it on) or off. Closing the panel removes this view,
    /// so closing from karaoke shows no goodbye.
    private func karaokeDidChange() {
        guard !reduceMotion else { return }
        LyricsState.shared.karaokeGreetingIsOn = isKaraoke
        LyricsState.shared.karaokeGreeting += 1
        if !isKaraoke {
            cascadePending = false
        } else if lines.isEmpty {
            cascadePending = true
        } else {
            cascadeTrigger += 1
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            if !isKaraoke {
                Text("Lyrics")
                    .font(.title2.bold())
            }
            Spacer()
            LyricsOptionsMenu {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Lyrics options")
            }
            Button { showLyrics = false } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(IconPressStyle(disc: .white, motion: .deflate))
            .accessibilityLabel("Close lyrics")
        }
        .foregroundStyle(.white)
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.top, 8)
    }

    // MARK: - Lyrics Body

    private var lyricsBody: some View {
        Group {
            if isLoading {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if lines.isEmpty {
                ContentUnavailableView("No Lyrics", systemImage: "text.alignleft",
                                       description: Text("Lyrics are unavailable for this song."))
                    .foregroundStyle(.white)
            } else {
                lyricsContentView
            }
        }
    }

    // MARK: - Lyrics Content

    private var lyricsContentView: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        lyricsLines(bottomSpace: geo.size.height * 0.38)
                    }
                    .scrollIndicators(.hidden)
                    .onScrollPhaseChange { _, newPhase in
                        if newPhase == .tracking || newPhase == .interacting {
                            pauseAutoScroll()
                        }
                    }
                    .onAppear {
                        scrollProxy = proxy
                        positionInitialLyrics()
                    }
                    .onChange(of: activeIndex) { _, newIndex in activeLineChanged(to: newIndex) }
                }
            }

            if userHasScrolled && !lines.isEmpty {
                resyncButton
            }
        }
    }

    /// The provider credit, then every line, with room below so the last line can reach the middle.
    private func lyricsLines(bottomSpace: CGFloat) -> some View {
        VStack(alignment: settings.lyricsAlignment.textAlignment.horizontal, spacing: 18) {
            Spacer().frame(height: 20)

            if !isKaraoke, let provider = LyricsState.shared.providerName {
                Text("Lyrics from \(provider)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: settings.lyricsAlignment.textAlignment)
                    .padding(.horizontal, 24)
            }

            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                lyricsLineRow(index: index, line: line, fontSize: Self.lineFontSize)
                    .id(line.id)
            }

            Spacer().frame(height: bottomSpace)
        }
        .padding(.vertical, 8)
    }

    /// Follows the sung line unless the user scrolled away.
    private func activeLineChanged(to newIndex: Int) {
        guard lines.indices.contains(newIndex), isAutoScrollEnabled, !userHasScrolled else { return }
        if hasPositionedInitialLyrics {
            scrollToActive()
        } else {
            positionInitialLyrics()
        }
    }

    // MARK: - Re-sync Button

    private var resyncButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) {
                userHasScrolled = false
                isAutoScrollEnabled = true
            }
            scrollToActive()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                Text("Re-sync")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(.white.opacity(0.15)))
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .padding(.bottom, 16)
    }

    // MARK: - Scrolling

    private func pauseAutoScroll() {
        withAnimation(.easeInOut(duration: 0.3)) {
            isAutoScrollEnabled = false
            userHasScrolled = true
        }
    }

    private func resumeAutoScroll() {
        isAutoScrollEnabled = true
        userHasScrolled = false
        scrollToActive()
    }

    /// Centers the active line via the proxy only — writing the
    /// scrollPosition binding here would top-align the line and fight the
    /// center anchor.
    /// Jumps without animation to the current line the first time lyrics show.
    private func positionInitialLyrics() {
        guard lines.indices.contains(activeIndex) else { return }
        scrollProxy?.scrollTo(lines[activeIndex].id, anchor: .center)
        hasPositionedInitialLyrics = true
    }

    private func scrollToActive() {
        guard lines.indices.contains(activeIndex) else { return }
        let targetID = lines[activeIndex].id
        withAnimation(.easeInOut(duration: 0.4)) {
            scrollProxy?.scrollTo(targetID, anchor: .center)
        }
    }

    // MARK: - Distance-based Opacity & Scale (Metrolist-style)

    private func opacityForDistance(_ distance: Int) -> Double {
        switch distance {
        case 0: return 1
        case 1: return 0.7
        case 2: return 0.55
        default: return 0.4
        }
    }

    private func scaleForDistance(_ distance: Int) -> CGFloat {
        switch distance {
        case 0: return 1
        case 1: return 0.97
        default: return 0.94
        }
    }

    // MARK: - Interval Indicator (instrumental gaps)

    /// A lyric line plus its interval ring, which only exists in the hierarchy
    /// while playback is actually inside the gap.
    private func lyricsLineRow(index: Int, line: LyricLine, fontSize: Double) -> some View {
        let gap = settings.showIntervalIndicator ? instrumentalGaps.last(where: { $0.afterIndex == index }) : nil
        // From three lines above the current one down, about the visible window.
        let cascadeDelay = Double(min(max(index - activeIndex + 3, 0), 9)) * 0.08

        return VStack(spacing: 0) {
            lineView(index: index, line: line, fontSize: fontSize)
            if let gap {
                InstrumentalGapRing(
                    gap: gap,
                    offset: settings.lyricsOffsetSeconds,
                    color: intervalIndicatorColor
                )
            }
        }
        .modifier(CascadeEntrance(trigger: cascadeTrigger, delay: cascadeDelay, wag: index.isMultiple(of: 2) ? 3.0 : -3.0))
    }

    /// One line: tap to seek to it, long-press to share or copy it.
    private func lineView(index: Int, line: LyricLine, fontSize: Double) -> some View {
        let distance = abs(index - activeIndex)
        return LyricsLineView(
            text: line.text,
            isActive: distance == 0,
            alignment: settings.lyricsAlignment,
            fontSize: fontSize,
            lineOpacity: distance == 0 ? 1 : opacityForDistance(distance),
            lineScale: distance == 0 ? 1 : scaleForDistance(distance),
            romanizedText: secondaryText(for: index),
            karaokeWords: isKaraoke && distance == 0 ? line.words : nil,
            lyricsOffset: settings.lyricsOffsetSeconds,
            onTap: {
                if let t = line.startTime {
                    player.seek(to: t)
                    resumeAutoScroll()
                }
            }
        )
        .contextMenu {
            Button("Share Card", systemImage: "quote.bubble") { shareCardLine = line }
            Button("Copy Line", systemImage: "doc.on.doc") { UIPasteboard.general.string = line.text }
        } preview: {
            // The lyrics sit on the player's colours, so the lifted line brings its own background.
            Text(line.text)
                .font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)
                .padding()
                .frame(width: 320, alignment: .leading)
                .background(Color(.systemBackground))
        }
    }

    /// Metrolist's expressiveAccent: white on dynamic (album art) backgrounds,
    /// the accent color on solid ones.
    private var intervalIndicatorColor: Color {
        switch settings.playerBackgroundStyle {
        case .solid: return settings.accentColor
        case .dynamic: return .white
        }
    }

    /// The romanized variant for a line, when the toggle is on and one exists.
    private func romanization(for index: Int) -> String? {
        guard settings.romanizeCurrentTrack,
              romanizedLines.indices.contains(index) else { return nil }
        return romanizedLines[index]
    }

    /// The line under the lyric: its translation when Translate Lyrics is on
    /// and one exists, otherwise its romanization.
    private func secondaryText(for index: Int) -> String? {
        if settings.translateLyrics, translatedLines.indices.contains(index), let translated = translatedLines[index] {
            return translated
        }
        return romanization(for: index)
    }

    /// Blank / ♪-only timestamped lines declare instrumental spans.
    private static func isInstrumentalMarker(_ line: LyricLine) -> Bool {
        line.text.trimmingCharacters(in: CharacterSet(charactersIn: "♪*· "))
            .isEmpty
    }

    /// Mirrors Metrolist's updateMergedList: an interval ring is created only
    /// from positive evidence — a blank interlude marker whose timestamp says
    /// the words already ended. Nothing is estimated, so the ring never shows
    /// over actual singing.
    private func detectGaps(in all: [LyricLine]) -> [InstrumentalGap] {
        var displayIndices = [Int?](repeating: nil, count: all.count)
        var displayCount = 0
        for (i, line) in all.enumerated() where !Self.isInstrumentalMarker(line) {
            displayIndices[i] = displayCount
            displayCount += 1
        }

        var gaps: [InstrumentalGap] = []
        for (i, marker) in all.enumerated() {
            guard Self.isInstrumentalMarker(marker), let gapStart = marker.startTime else { continue }

            // Attach to the nearest preceding vocal line; intro markers have none.
            guard let afterIndex = displayIndices[..<i].lazy.compactMap({ $0 }).last,
                  // The break ends when the next lyrics start.
                  let gapEnd = all[(i + 1)...].lazy.compactMap(\.startTime).first,
                  gapEnd - gapStart > 4 else { continue }

            gaps.append(InstrumentalGap(afterIndex: afterIndex, start: gapStart, end: gapEnd))
        }
        return gaps
    }

    // MARK: - Romanization

    /// Transliterates lines off the main actor when the toggle is on.
    private func rebuildRomanization() async {
        guard settings.romanizeCurrentTrack, !lines.isEmpty else {
            romanizedLines = []
            return
        }
        let generation = loadGeneration
        let texts = lines.map(\.text)
        let romanized = await Task.detached(priority: .userInitiated) {
            texts.map { LyricsRomanizer.romanize($0) }
        }.value
        // A newer song may have loaded while this ran.
        guard generation == loadGeneration else { return }
        romanizedLines = romanized
    }

    // MARK: - Translation

    /// Points the translation task at this song: from the language the lines
    /// are in, to the chosen language. Nothing to do when they are the same.
    private func prepareTranslation() {
        translatedLines = []
        let sample = lines.prefix(30).map(\.text).joined(separator: "\n")
        guard settings.translateLyrics,
              let code = NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue else {
            translationConfig = nil
            return
        }
        let source = Locale.Language(identifier: code)
        let target = settings.translationTarget
        guard source.languageCode != target.languageCode else {
            translationConfig = nil
            return
        }
        // The same pair again, for the next song: a new value would not run the task.
        if var config = translationConfig, config.source == source, config.target == target {
            config.invalidate()
            translationConfig = config
        } else {
            translationConfig = .init(source: source, target: target)
        }
    }

    /// Translates every line on the device. The system asks to download the
    /// language the first time.
    private func translate(with session: TranslationSession) async {
        let generation = loadGeneration
        let sources = lines.map(\.text)
        let requests = sources.enumerated()
            .filter { !$0.element.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        guard let responses = try? await session.translations(from: requests) else { return }
        var result = [String?](repeating: nil, count: sources.count)
        for response in responses {
            guard let index = response.clientIdentifier.flatMap(Int.init), sources.indices.contains(index),
                  response.targetText.caseInsensitiveCompare(sources[index]) != .orderedSame else { continue }
            result[index] = response.targetText
        }
        // A newer song may have loaded while this ran.
        guard generation == loadGeneration else { return }
        translatedLines = result
    }

    // MARK: - Data

    private func loadLyrics() async {
        // Song changes and refreshes can overlap; only the newest load
        // may write results or clear the loading state.
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        defer { if generation == loadGeneration { isLoading = false } }
        guard let videoId = np.videoId else {
            lines = []
            LyricsState.shared.hasWordTiming = false
            return
        }
        clearForNewSong()

        guard !Task.isCancelled else { return }
        do {
            let result = try await LyricsService.shared.fetchLyrics(videoId: videoId)
            guard generation == loadGeneration else { return }
            await show(result)
        } catch {
            if generation == loadGeneration { LyricsState.shared.hasWordTiming = false }
        }
    }

    private func clearForNewSong() {
        lines = []
        instrumentalGaps = []
        romanizedLines = []
        translatedLines = []
        activeIndex = 0
        hasPositionedInitialLyrics = false
        isAutoScrollEnabled = true
        userHasScrolled = false
        LyricsState.shared.providerName = nil
    }

    /// Shows fetched lyrics. Instrumental markers become gaps, unless the song has nothing else.
    private func show(_ result: [LyricLine]) async {
        LyricsState.shared.hasWordTiming = result.contains { $0.words != nil }
        guard !result.isEmpty else { return }
        let withoutMarkers = result.filter { !Self.isInstrumentalMarker($0) }
        lines = withoutMarkers.isEmpty ? result : withoutMarkers
        instrumentalGaps = detectGaps(in: result)
        updateActiveLine()
        await rebuildRomanization()
        prepareTranslation()
    }

    private func updateActiveLine() {
        guard !lines.isEmpty else { return }
        let t = playbackClock() + settings.lyricsOffsetSeconds
        var idx = 0
        for (i, line) in lines.enumerated() {
            guard let start = line.startTime else { continue }
            if start <= t {
                idx = i
            } else {
                break
            }
        }
        if idx != activeIndex {
            activeIndex = idx
        }
    }
}

/// Offsets of a lyric line during the karaoke start cascade; at rest, none.
/// Karaoke start: the line rises from below with a little wag, after `delay`.
private struct CascadeEntrance: ViewModifier {
    let trigger: Int
    let delay: Double
    /// Degrees the line starts tilted.
    let wag: Double

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CascadeMotion(), trigger: trigger) { content, motion in
            content
                .rotationEffect(.degrees(motion.angle))
                .offset(y: motion.drop)
                .opacity(motion.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.drop) {
                MoveKeyframe(40.0)
                LinearKeyframe(40.0, duration: max(delay, 0.01))
                SpringKeyframe(0.0, duration: 0.55, spring: .bouncy)
            }
            KeyframeTrack(\.angle) {
                MoveKeyframe(wag)
                LinearKeyframe(wag, duration: max(delay, 0.01))
                CubicKeyframe(wag * -0.6, duration: 0.18)
                SpringKeyframe(0.0, duration: 0.4, spring: .bouncy)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0.0)
                LinearKeyframe(0.0, duration: max(delay, 0.01))
                LinearKeyframe(1.0, duration: 0.2)
            }
        }
    }
}

private struct CascadeMotion {
    /// Degrees.
    var angle = 0.0
    /// Points down from the line's spot.
    var drop = 0.0
    var opacity = 1.0
}

// MARK: - Playback Tracking

/// The playing song's time, shared by the lyrics, the karaoke fill and the music video
/// so they move together. `np.currentTime` only moves every 0.25 s, so while playing
/// the clock counts forward from the last progress update (read up to 80
/// times a second, too often to ask mpv). An estimate off by a second or more
/// means a seek or song change set `currentTime` directly; then that is used.
@MainActor
func playbackClock() -> TimeInterval {
    let np = NowPlaying.shared
    guard np.isPlaying, let last = PlayerController.shared.lastProgress else { return np.currentTime }
    let live = last.position + Date().timeIntervalSince(last.at) * PlaybackSpeed.shared.rate
    return abs(live - np.currentTime) < 1 ? live : np.currentTime
}

/// Reads the clock so the lyrics list does not: the list redraws only when
/// the active line changes, not on every playback tick. While playing it
/// checks 20 times a second, so a line turns active when it starts instead
/// of up to 0.25 s later.
private struct LyricsTimeTracker: View {
    let onTimeChange: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: !NowPlaying.shared.isPlaying)) { context in
            Color.clear
                .onChange(of: context.date) { _, _ in onTimeChange() }
        }
        .onChange(of: NowPlaying.shared.currentTime) { _, _ in onTimeChange() }
    }
}

/// The interval ring under a line, present only while playback is inside the
/// gap. Reads `currentTime` itself so only this view follows playback.
private struct InstrumentalGapRing: View {
    let gap: LyricsView.InstrumentalGap
    let offset: Double
    let color: Color

    var body: some View {
        let now = NowPlaying.shared.currentTime + offset
        // The ring disappears slightly before vocals resume, like Metrolist's -650ms.
        let isVisible = now >= gap.start && now <= gap.end - 0.65

        VStack(spacing: 0) {
            if isVisible {
                IntervalIndicatorView(
                    start: gap.start,
                    end: gap.end - 0.65,
                    now: now,
                    color: color
                )
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isVisible)
    }
}

// MARK: - Interval Indicator Ring

/// Circular progress ring shown during instrumental gaps — SwiftUI take on
/// Metrolist's wavy ring: colored stroke over a 20% track.
///
/// Instead of stepping with playback-position updates (which arrive in coarse
/// chunks), the sweep is one continuous linear animation timed to finish
/// exactly when the gap ends; playback seeks re-anchor it.
private struct IntervalIndicatorView: View {
    let start: TimeInterval
    let end: TimeInterval
    let now: TimeInterval
    let color: Color

    @State private var displayedProgress: Double
    @State private var anchorNow: TimeInterval

    init(start: TimeInterval, end: TimeInterval, now: TimeInterval, color: Color) {
        self.start = start
        self.end = end
        self.now = now
        self.color = color
        _displayedProgress = State(initialValue: Self.fraction(at: now, start: start, end: end))
        _anchorNow = State(initialValue: now)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.02, min(1, displayedProgress))))
                .stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 36, height: 36)
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .onAppear { animateToCompletion() }
        .onChange(of: now) { _, newNow in
            // Position ticks are small; anything larger is a seek — re-anchor
            // the sweep so it still completes exactly on time.
            if abs(newNow - anchorNow) > 0.75 {
                anchorNow = newNow
                displayedProgress = Self.fraction(at: newNow, start: start, end: end)
                animateToCompletion(at: newNow)
            } else {
                anchorNow = newNow
            }
        }
    }

    private static func fraction(at t: TimeInterval, start: TimeInterval, end: TimeInterval) -> Double {
        guard end > start else { return 1 }
        return min(1, max(0, (t - start) / (end - start)))
    }

    private func animateToCompletion(at reference: TimeInterval? = nil) {
        let remaining = max(0.15, end - (reference ?? now))
        displayedProgress = min(displayedProgress, 0.999)
        withAnimation(.linear(duration: remaining).delay(0)) {
            displayedProgress = 1
        }
    }
}

// MARK: - Lyrics Line View

private struct LyricsLineView: View {
    let text: String
    let isActive: Bool
    let alignment: LyricsAlignment
    let fontSize: Double
    var lineOpacity: Double = 1
    var lineScale: CGFloat = 1
    /// Romanized variant rendered under the main line, Metrolist-style.
    var romanizedText: String?
    /// Set only on the active line in karaoke mode.
    var karaokeWords: [LyricWord]?
    var lyricsOffset: Double = 0
    let onTap: () -> Void

    var body: some View {
        let textToDisplay = text.isEmpty ? "\u{266A}" : text

        Button(action: onTap) {
            VStack(alignment: alignment.textAlignment.horizontal, spacing: 4) {
                Group {
                    if let karaokeWords {
                        KaraokeLineText(words: karaokeWords, offset: lyricsOffset)
                    } else {
                        Text(textToDisplay)
                    }
                }
                .font(.system(size: fontSize, weight: isActive ? .bold : .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(alignment.multilineTextAlignment)

                if let romanizedText, !romanizedText.isEmpty {
                    Text(romanizedText)
                        .font(.system(size: max(12, fontSize * 0.55), weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .multilineTextAlignment(alignment.multilineTextAlignment)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment.textAlignment)
            .padding(.horizontal, 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(lineOpacity)
        .scaleEffect(lineScale, anchor: alignment.textAlignment == .leading ? .leading : alignment.textAlignment == .trailing ? .trailing : .center)
        .animation(.easeInOut(duration: 0.3), value: isActive)
    }
}

// MARK: - Karaoke

/// The active line in karaoke mode: sung words lit, the current word filling
/// left to right, upcoming words dimmed. Only this view follows the clock
/// frame by frame; the lyrics list redraws only when the active line changes.
private struct KaraokeLineText: View {
    let words: [LyricWord]
    let offset: Double

    private let np = NowPlaying.shared

    var body: some View {
        let text = Self.text(for: words)
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !np.isPlaying)) { _ in
            text.textRenderer(KaraokeRenderer(time: playbackClock() + offset))
        }
    }

    /// One text, so lines wrap normally; each word carries its timing.
    private static func text(for words: [LyricWord]) -> Text {
        words.enumerated().reduce(Text(verbatim: "")) { line, item in
            let (index, word) = item
            // ponytail: a last word with no end tag fills over a fixed 0.5 s.
            let timing = KaraokeWordTiming(index: index, start: word.startTime,
                                           end: word.endTime ?? word.startTime + 0.5)
            return Text("\(line)\(Text(verbatim: word.text).customAttribute(timing))")
        }
    }
}

private struct KaraokeWordTiming: TextAttribute {
    /// The word's position in the line, so two words with equal times stay apart.
    let index: Int
    let start: TimeInterval
    let end: TimeInterval
}

/// Draws each word dimmed, then its sung part at full strength, clipped from
/// the left. Only drawing changes per frame; the text layout is reused.
/// A word can span several runs — a line wrap, or kanji and kana drawn with
/// different fonts — so its sung width crosses those runs in order instead
/// of filling each run at once.
/// ponytail: fills left to right, so right-to-left scripts fill backwards.
private struct KaraokeRenderer: TextRenderer {
    var time: TimeInterval

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let runs = layout.flatMap { $0 }
        var wordWidth: [Int: CGFloat] = [:]
        for run in runs {
            guard let timing = run[KaraokeWordTiming.self] else { continue }
            wordWidth[timing.index, default: 0] += run.typographicBounds.rect.width
        }
        var drawnWidth: [Int: CGFloat] = [:]
        for run in runs {
            guard let timing = run[KaraokeWordTiming.self] else {
                context.draw(run)
                continue
            }
            let width = run.typographicBounds.rect.width
            let before = drawnWidth[timing.index, default: 0]
            drawnWidth[timing.index] = before + width
            drawWordRun(run, timing: timing, sungBefore: before,
                        wordWidth: wordWidth[timing.index, default: width], in: &context)
        }
    }

    /// One run of a word: `sungBefore` is the word's width already drawn in
    /// earlier runs, so the sung part continues where the previous run stopped.
    private func drawWordRun(_ run: Text.Layout.Run, timing: KaraokeWordTiming, sungBefore before: CGFloat,
                             wordWidth: CGFloat, in context: inout GraphicsContext) {
        let progress = min(1, max(0, (time - timing.start) / max(timing.end - timing.start, 0.01)))
        let rect = run.typographicBounds.rect
        let sungWidth = progress * wordWidth - before
        if progress >= 1 || sungWidth >= rect.width {
            context.draw(run)
            return
        }
        var upcoming = context
        upcoming.opacity = 0.35
        upcoming.draw(run)
        guard sungWidth > 0 else { return }
        var sung = context
        // Tall clip so only the horizontal edge cuts glyphs.
        sung.clip(to: Path(CGRect(x: rect.minX, y: rect.minY - rect.height,
                                  width: sungWidth, height: rect.height * 3)))
        sung.draw(run)
    }
}
