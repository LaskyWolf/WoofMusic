import SwiftUI
import XCTest
@testable import Trop

/// The progress bar's arithmetic, the play button's symbol, and renders of the player controls.
@MainActor
final class PlayerComponentsTests: XCTestCase {
    func testVoiceOverStepMovesFivePercent() {
        XCTAssertEqual(ProgressBar.stepped(0.5, increment: true), 0.55, accuracy: 0.0001)
        XCTAssertEqual(ProgressBar.stepped(0.5, increment: false), 0.45, accuracy: 0.0001)
    }

    func testVoiceOverStepStopsAtTheEnds() {
        XCTAssertEqual(ProgressBar.stepped(0.98, increment: true), 1)
        XCTAssertEqual(ProgressBar.stepped(0.02, increment: false), 0)
    }

    func testFingerPositionBecomesAFraction() {
        XCTAssertEqual(ProgressBar.fraction(x: 50, width: 200), 0.25)
    }

    func testFingerOutsideTheBarIsClamped() {
        XCTAssertEqual(ProgressBar.fraction(x: -10, width: 200), 0)
        XCTAssertEqual(ProgressBar.fraction(x: 300, width: 200), 1)
    }

    func testBarWithNoWidthGivesZero() {
        XCTAssertEqual(ProgressBar.fraction(x: 50, width: 0), 0)
    }

    func testReduceMotionShortensTheResize() {
        XCTAssertEqual(ProgressBar.resizeSeconds(reduceMotion: true, isScrubbing: true), 0.12)
        XCTAssertEqual(ProgressBar.resizeSeconds(reduceMotion: true, isScrubbing: false), 0.12)
    }

    func testGrowingTakesLongerThanShrinking() {
        XCTAssertEqual(ProgressBar.resizeSeconds(reduceMotion: false, isScrubbing: true), 0.4)
        XCTAssertEqual(ProgressBar.resizeSeconds(reduceMotion: false, isScrubbing: false), 0.3)
    }

    func testSongShowsPauseWhilePlayingAndPlayWhilePaused() {
        XCTAssertEqual(PlayPauseGlyph.symbol(playing: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"), "pause.fill")
        XCTAssertEqual(PlayPauseGlyph.symbol(playing: false, musicVideoType: nil), "play.fill")
    }

    func testPodcastEpisodeShowsAMicrophone() {
        XCTAssertEqual(PlayPauseGlyph.symbol(playing: true, musicVideoType: "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"), "mic.fill")
        XCTAssertEqual(PlayPauseGlyph.symbol(playing: false, musicVideoType: "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"), "mic.slash.fill")
    }

    func testPlaybackControlsRender() {
        let row = PlaybackControlsRow(
            isPlaying: true, hasPrevious: false, hasNext: true,
            onPrevious: {}, onPlayPause: {}, onNext: {}
        )
        XCTAssertNotNil(ImageRenderer(content: row.frame(width: 390, height: 300)).uiImage)
    }

    func testSecondaryActionsRenderWithEveryPanel() {
        let row = SecondaryActionsRow(
            showQueue: .constant(false), isRepeatOn: .constant(true),
            showLyrics: .constant(true), showComments: .constant(false)
        )
        XCTAssertNotNil(ImageRenderer(content: row.frame(width: 390, height: 300)).uiImage)
    }

    func testProgressBarRenders() {
        let bar = ProgressBar(progress: .constant(0.4), accentColor: .white, isPlaying: true, onEditingChanged: { _ in })
        XCTAssertNotNil(ImageRenderer(content: bar.frame(width: 390, height: 300)).uiImage)
    }
}
