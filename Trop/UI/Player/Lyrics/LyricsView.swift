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
        // Like the title's font. The size stays the same at every text size, as it did.
        let font = PageFonts.shared.style(ofSong: np.videoId)?.lyrics.font(for: lines, size: Self.lineFontSize)
        return VStack(alignment: settings.lyricsAlignment.textAlignment.horizontal, spacing: 18) {
            Spacer().frame(height: 20)

            if !isKaraoke, let provider = LyricsState.shared.providerName {
                Text("Lyrics from \(provider)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: settings.lyricsAlignment.textAlignment)
                    .padding(.horizontal, 24)
            }

            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                lyricsLineRow(index: index, line: line, font: font)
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
            .glassEffect(.regular.interactive(), in: .capsule)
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
    private func lyricsLineRow(index: Int, line: LyricLine, font: Font?) -> some View {
        let gap = settings.showIntervalIndicator ? instrumentalGaps.last(where: { $0.afterIndex == index }) : nil
        // From three lines above the current one down, about the visible window.
        let cascadeDelay = Double(min(max(index - activeIndex + 3, 0), 9)) * 0.08

        return VStack(spacing: 0) {
            lineView(index: index, line: line, font: font)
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
    private func lineView(index: Int, line: LyricLine, font: Font?) -> some View {
        let distance = abs(index - activeIndex)
        return LyricsLineView(
            text: line.text,
            isActive: distance == 0,
            alignment: settings.lyricsAlignment,
            fontSize: Self.lineFontSize,
            songFont: font,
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
