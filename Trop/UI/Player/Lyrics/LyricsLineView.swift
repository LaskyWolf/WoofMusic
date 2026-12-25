//
//  LyricsLineView.swift
//  Trop
//

import NaturalLanguage
import SwiftUI
import Translation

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
struct LyricsTimeTracker: View {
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
struct InstrumentalGapRing: View {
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

struct LyricsLineView: View {
    let text: String
    let isActive: Bool
    let alignment: LyricsAlignment
    let fontSize: Double
    /// Nil for the app's own font.
    var songFont: Font?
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
                .font(songFont ?? .system(size: fontSize, weight: isActive ? .bold : .semibold))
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
