import Foundation

/// The counts behind a recap, from the plays in its period.
struct RecapTally {
    let totalMs: Int64
    /// Whole weeks; the last one takes the period's leftover days.
    let weeklyMs: [Int64]
    /// Plays per song, podcast episodes left out.
    let songPlays: [String: Int]
    /// Most played song; equal counts go to the lower id, so the pick is stable.
    let topSongId: String?
    let artistMs: [String: Int64]
    let artistPlays: [String: Int]
    /// The five artists with the most listening time; equal times go by name.
    let topArtistNames: [String]
    /// Each top artist's most played song.
    let artistTopSong: [String: String]

    init(plays: [RecapPlay], interval: DateInterval, calendar: Calendar) {
        totalMs = plays.reduce(Int64(0)) { $0 + $1.ms }
        weeklyMs = Self.weekly(plays, interval: interval, calendar: calendar)

        let music = plays.filter { !$0.isEpisode }
        songPlays = Dictionary(grouping: music, by: \.songId).mapValues(\.count)
        topSongId = songPlays.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key

        var artistMs: [String: Int64] = [:]
        var artistPlays: [String: Int] = [:]
        var artistSongPlays: [String: [String: Int]] = [:]
        for play in music {
            guard let artist = play.artist else { continue }
            artistMs[artist, default: 0] += play.ms
            artistPlays[artist, default: 0] += 1
            artistSongPlays[artist, default: [:]][play.songId, default: 0] += 1
        }
        self.artistMs = artistMs
        self.artistPlays = artistPlays
        topArtistNames = artistMs.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .prefix(5).map(\.key)
        artistTopSong = Dictionary(uniqueKeysWithValues: topArtistNames.compactMap { name in
            artistSongPlays[name]?.max { $0.value < $1.value }.map { (name, $0.key) }
        })
    }

    private static func weekly(_ plays: [RecapPlay], interval: DateInterval, calendar: Calendar) -> [Int64] {
        let dayCount = max(1, calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1)
        var weekly = Array(repeating: Int64(0), count: max(1, dayCount / 7))
        for play in plays {
            let day = calendar.dateComponents([.day], from: interval.start, to: play.date).day ?? 0
            weekly[min(max(0, day / 7), weekly.count - 1)] += play.ms
        }
        return weekly
    }
}
