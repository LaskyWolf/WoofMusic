import XCTest
@testable import TropLogic

/// What Discord shows for a song: plain in simple mode, from the user's templates in advanced mode.
final class DiscordActivityBuilderTests: XCTestCase {
    private func song(_ id: String = "v1", artists: [String] = ["Mira", "Oto"]) -> SongItem {
        SongItem(videoId: id, title: "Night Drive", artists: artists.map { YTArtist(name: $0) }, duration: 200, isExplicit: false)
    }

    private func build(_ song: SongItem, _ settings: DiscordPresenceSettings) -> DiscordActivity {
        DiscordActivityBuilder.build(song: song, startTimestamp: 1, endTimestamp: 2, settings: settings)
    }

    func testSimpleModeShowsTitleArtistAndFixedButtons() {
        var settings = DiscordPresenceSettings()
        settings.stateTemplate = "ignored {song.name}"
        let activity = build(song(), settings)
        XCTAssertEqual(activity.state, "Mira, Oto")
        XCTAssertEqual(activity.details, "Night Drive")
        XCTAssertEqual(activity.name, "Mira, Oto")
        XCTAssertEqual(activity.button1Url, "https://music.youtube.com/watch?v=v1")
        XCTAssertEqual(activity.button2Label, DiscordDefaults.button2Label)
        XCTAssertEqual(build(song(artists: []), settings).state, DiscordDefaults.unknownArtist)
    }

    func testAdvancedModeRendersTemplatesAndDisabledButtons() {
        var settings = DiscordPresenceSettings()
        settings.advancedMode = true
        settings.stateTemplate = "by {artist.name}"
        settings.detailsTemplate = ""
        settings.activityName = "{song.name} on Woof"
        settings.button2.isEnabled = false
        let activity = build(song(), settings)
        XCTAssertEqual(activity.state, "by Mira, Oto")
        // An empty template falls back to the default one.
        XCTAssertEqual(activity.details, "Night Drive")
        XCTAssertEqual(activity.name, "Night Drive on Woof")
        XCTAssertEqual(activity.button1Url, "https://music.youtube.com/watch?v=v1")
        XCTAssertNil(activity.button2Label)
        XCTAssertNil(activity.button2Url)
    }

    func testLocalSongsDropButtonsThatOpenTheirPage() {
        let activity = build(song("local-1"), DiscordPresenceSettings())
        XCTAssertNil(activity.button1Url)
        XCTAssertEqual(activity.button2Url, DiscordDefaults.button2Url)
    }

    func testSettingsFromDefaults() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DiscordActivityBuilderTests"))
        defaults.removePersistentDomain(forName: "DiscordActivityBuilderTests")
        XCTAssertEqual(DiscordPresenceSettings(defaults: defaults), DiscordPresenceSettings())
        defaults.set(true, forKey: DiscordPresenceSettings.Keys.advancedMode)
        defaults.set("3", forKey: DiscordPresenceSettings.Keys.activityType)
        defaults.set(false, forKey: DiscordPresenceSettings.Keys.button1Enabled)
        defaults.set("dnd", forKey: DiscordPresenceSettings.Keys.userStatus)
        let settings = DiscordPresenceSettings(defaults: defaults)
        XCTAssertEqual(settings.activityType, ActivityType.watching.rawValue)
        XCTAssertFalse(settings.button1.isEnabled)
        XCTAssertEqual(settings.presenceStatus, .dnd)
        var simple = settings
        simple.advancedMode = false
        XCTAssertEqual(simple.presenceStatus, .online)
        defaults.removePersistentDomain(forName: "DiscordActivityBuilderTests")
    }
}
