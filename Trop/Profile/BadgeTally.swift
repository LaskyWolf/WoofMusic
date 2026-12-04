//
//  BadgeTally.swift
//  Trop
//

import Foundation

/// One play, as Woof Recap counts it.
struct RecapPlay: Sendable {
    let songId: String
    let date: Date
    let ms: Int64
    let artist: String?
    let isEpisode: Bool
    /// The podcast an episode is from.
    var show: String?
    /// How long the whole song is, or 0 when that isn't known.
    var length = 0
    /// Added from Files.
    var isOwnFile = false
}

/// A badge worked out from the play history, with no table of its own, so deleting history can lock it again.
struct RecapBadge: Sendable, Hashable, Identifiable {
    typealias Kind = BadgeKind

    let kind: Kind
    let isUnlocked: Bool
    /// When its rule was first met. It stays earned after that. Time Bender has no date,
    /// because a show's speed is saved without one.
    let earnedOn: Date?
    /// 0...1 toward unlocking.
    let progress: Double
    /// "4/7 days".
    let progressText: String

    var id: Kind { kind }
}

extension [RecapBadge] {
    /// The newest earned first, then the closest to being earned.
    var newestFirst: [RecapBadge] {
        sorted { first, second in
            if first.isUnlocked != second.isUnlocked { return first.isUnlocked }
            if first.isUnlocked { return (first.earnedOn ?? .distantPast) > (second.earnedOn ?? .distantPast) }
            return first.progress > second.progress
        }
    }
}

extension BadgeKind {
    var name: String {
        switch self {
        case .nightOwl: "Night Owl"
        case .earlyBird: "Early Bird"
        case .loyalPup: "Loyal Pup"
        case .streak: "Streak Dragon"
        case .explorer: "Explorer"
        case .podcastSage: "Podcast Sage"
        case .timeBender: "Time Bender"
        case .firstSteps: "First Steps"
        case .thousandClub: "Thousand Club"
        case .hundredHours: "Hundred Hours"
        case .marathon: "Marathon"
        case .weekendWarrior: "Weekend Warrior"
        case .lunchBreak: "Lunch Break"
        case .insomniac: "Insomniac"
        case .ironPaw: "Iron Paw"
        case .oldFriend: "Old Friend"
        case .onRepeat: "On Repeat"
        case .superfan: "Superfan"
        case .deepDiver: "Deep Diver"
        case .collector: "Collector"
        case .varietyPack: "Variety Pack"
        case .podcastPup: "Podcast Pup"
        case .bingeListener: "Binge Listener"
        case .primeTime: "Prime Time"
        case .aroundTheClock: "Around the Clock"
        case .mondayMood: "Monday Mood"
        case .blackCat: "Black Cat"
        case .spookyPup: "Spooky Pup"
        case .newYearPup: "New Year Pup"
        case .musicDay: "Music Day"
        case .allSeasons: "All Seasons"
        case .diamondPaw: "Diamond Paw"
        case .dogYear: "Dog Year"
        case .boomerang: "Boomerang"
        case .goodHabit: "Good Habit"
        case .highFive: "High Five"
        case .topDog: "Top Dog"
        case .summit: "Summit"
        case .longStory: "Long Story"
        case .fullBowl: "Full Bowl"
        case .shortAndSweet: "Short and Sweet"
        case .globetrotter: "Globetrotter"
        case .bestBuddy: "Best Buddy"
        case .packLeader: "Pack Leader"
        case .comfortSong: "Comfort Song"
        case .throwback: "Throwback"
        case .showHopper: "Show Hopper"
        case .takeover: "Takeover"
        case .longJam: "Long Jam"
        case .homeTapes: "Home Tapes"
        }
    }

    enum Rule {
        /// A part of all the listening time, and what to call it.
        case share(Double, String)
        /// A number to reach, and its unit.
        case count(Int, String)
    }

    var rule: Rule {
        switch self {
        case .nightOwl: .share(0.4, "after midnight")
        case .earlyBird: .share(0.3, "before 9 am")
        case .weekendWarrior: .share(0.4, "on weekends")
        case .lunchBreak: .share(0.25, "at lunch")
        case .primeTime: .share(0.4, "in the evening")
        case .loyalPup: .count(50, "plays")
        case .streak: .count(BadgeTally.streakDays, "days")
        case .explorer: .count(50, "artists")
        case .podcastSage: .count(10, "h")
        case .timeBender: .count(1, "shows")
        case .firstSteps: .count(10, "plays")
        case .thousandClub: .count(1000, "plays")
        case .hundredHours: .count(100, "h")
        case .marathon: .count(180, "min in a day")
        case .insomniac: .count(10, "nights")
        case .ironPaw: .count(30, "days")
        case .oldFriend: .count(100, "days")
        case .onRepeat: .count(10, "plays in a day")
        case .superfan: .count(300, "plays")
        case .deepDiver: .count(25, "songs")
        case .collector: .count(500, "songs")
        case .varietyPack: .count(15, "artists in a day")
        case .podcastPup: .count(60, "min")
        case .bingeListener: .count(5, "episodes in a day")
        case .aroundTheClock: .count(24, "hours")
        case .mondayMood: .count(10, "Mondays")
        case .blackCat, .spookyPup, .newYearPup, .musicDay: .count(1, "day")
        case .allSeasons: .count(12, "months")
        case .diamondPaw: .count(100, "days")
        case .dogYear: .count(365, "days")
        case .boomerang: .count(7, "days away")
        case .goodHabit: .count(30, "days")
        case .highFive: .count(100, "plays")
        case .topDog: .count(5000, "plays")
        case .summit: .count(500, "h")
        case .longStory: .count(90, "min in a day")
        case .fullBowl: .count(40, "songs in a day")
        case .shortAndSweet, .longJam: .count(10, "songs")
        case .globetrotter: .count(200, "artists")
        case .bestBuddy: .count(30, "days")
        case .packLeader: .count(10, "artists")
        case .comfortSong: .count(20, "days")
        case .throwback: .count(180, "days")
        case .showHopper: .count(10, "shows")
        case .takeover: .count(25, "plays in a day")
        case .homeTapes: .count(5, "songs")
        }
    }

    var summary: String {
        switch rule {
        case .share(let needed, _):
            let percent = Int((needed * 100).rounded())
            return switch self {
            case .nightOwl: "\(percent)% of your listening between midnight and 5 am"
            case .earlyBird: "\(percent)% of your listening between 5 and 9 am"
            case .lunchBreak: "\(percent)% of your listening between noon and 2 pm"
            case .primeTime: "\(percent)% of your listening between 8 pm and midnight"
            default: "\(percent)% of your listening on weekends"
            }
        case .count(let goal, _):
            return countSummary(goal)
        }
    }

    private func countSummary(_ goal: Int) -> String {
        switch self {
        case .loyalPup: "Played one song \(goal) times"
        case .streak, .ironPaw, .diamondPaw: "Listened \(goal) days in a row"
        case .explorer, .globetrotter: "Played songs by \(goal) different artists"
        case .podcastSage: "Listened to \(goal) hours of episodes"
        case .timeBender: "Played a show at a speed other than 1×"
        case .firstSteps: "Played your first \(goal) songs"
        case .hundredHours, .summit: "Listened for \(goal) hours"
        case .marathon: "Listened for \(goal / 60) hours in a single day"
        case .insomniac: "Listened between 3 and 5 am on \(goal) nights"
        case .oldFriend, .dogYear: "Listened on \(goal) different days"
        case .onRepeat: "Played one song \(goal) times in a single day"
        case .superfan: "Played one artist \(goal) times"
        case .deepDiver: "Played \(goal) different songs by one artist"
        case .collector: "Played \(goal) different songs"
        case .varietyPack: "Played \(goal) different artists in a single day"
        case .podcastPup: "Listened to your first hour of episodes"
        case .bingeListener: "Played \(goal) episodes in a single day"
        case .aroundTheClock: "Listened at every hour of the day"
        case .mondayMood: "Listened on \(goal) Mondays"
        case .blackCat: "Listened on a Friday the 13th"
        case .spookyPup: "Listened on Halloween"
        case .newYearPup: "Listened on New Year’s Day"
        case .musicDay: "Listened on World Music Day, June 21"
        case .allSeasons: "Listened in all \(goal) months of the year"
        case .boomerang: "Came back after \(goal) days away"
        case .goodHabit: "Listened for \(BadgeTally.habitMinutes) minutes on \(goal) different days"
        case .longStory: "Listened to one episode for \(goal) minutes in a single day"
        case .fullBowl: "Played \(goal) different songs in a single day"
        case .shortAndSweet: "Played \(goal) different songs under \(BadgeTally.shortMinutes) minutes long"
        case .longJam: "Played \(goal) different songs over \(BadgeTally.longMinutes) minutes long"
        case .bestBuddy: "Played one artist on \(goal) different days"
        case .packLeader: "Played \(goal) artists \(BadgeTally.packPlays) times each"
        case .comfortSong: "Played one song on \(goal) different days"
        case .throwback: "Played a song again after \(goal) days"
        case .showHopper: "Played episodes of \(goal) different shows"
        case .takeover: "Played one artist \(goal) times in a single day"
        case .homeTapes: "Played \(goal) songs you added from Files"
        default: "Played \(goal.formatted()) songs"
        }
    }
}

/// Adds up the plays one at a time, oldest first, so each badge gets the day it was earned.
struct BadgeTally {
    static let streakDays = 7
    /// Listening this long makes a day count for Good Habit.
    static let habitMinutes = 30
    /// This many plays makes an artist count for Pack Leader.
    static let packPlays = 50
    static let shortMinutes = 2
    static let longMinutes = 8
    /// Shares need this much listening first, so one late song can't make a Night Owl.
    private static let shareMinutes = 120
    private static let secondsInDay = 86_400

    /// The special days are on this calendar, whichever one the phone uses.
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    /// Which days are the weekend depends on the phone's region.
    private static let local: Calendar = {
        var calendar = Calendar.current
        calendar.timeZone = .gmt
        return calendar
    }()

    private var earned: [BadgeKind: Date] = [:]
    /// The most any one song, artist or day has reached.
    private var best: [BadgeKind: Int] = [:]
    private var changedSpeed = false

    private var plays = 0
    private var ms = 0
    private var episodeMs = 0
    private var shareMs: [BadgeKind: Int] = [:]
    private var days = 0
    private var run = 0
    private var mondays = 0
    private var habitDays = 0
    private var packArtists = 0
    private var hours = Set<Int>()
    private var months = Set<Int>()
    private var lateNights = Set<Int>()
    private var shows = Set<String>()
    private var shortSongs = Set<String>()
    private var longSongs = Set<String>()
    private var ownFiles = Set<String>()
    private var songPlays: [String: Int] = [:]
    private var songDays: [String: Int] = [:]
    private var lastPlayed: [String: Int] = [:]
    private var artistPlays: [String: Int] = [:]
    private var artistDays: [String: Int] = [:]
    private var artistSongs: [String: Set<String>] = [:]

    // The day being added up.
    private var day: Int?
    private var isWeekend = false
    private var dayMs = 0
    private var daySongs: [String: Int] = [:]
    private var dayArtists: [String: Int] = [:]
    private var dayEpisodes: [String: Int] = [:]

    /// `changedSpeed` is whether any show has had a speed other than 1×.
    static func badges(of plays: [RecapPlay], changedSpeed: Bool = false, timeZone: TimeZone = .current) -> [RecapBadge] {
        var tally = BadgeTally()
        for play in plays { tally.add(play, in: timeZone) }
        // After the plays, so none of them gives Time Bender its date.
        tally.changedSpeed = changedSpeed
        return BadgeKind.allCases.map { tally.badge($0) }
    }

    private mutating func add(_ play: RecapPlay, in timeZone: TimeZone) {
        // The time on the phone's clock, written as if it were GMT.
        let clock = play.date.addingTimeInterval(TimeInterval(timeZone.secondsFromGMT(for: play.date)))
        let second = Int(clock.timeIntervalSince1970.rounded(.down))
        let today = Int((Double(second) / Double(Self.secondsInDay)).rounded(.down))
        let hour = (second - today * Self.secondsInDay) / 3600
        let played = Int(play.ms)
        startDay(today, clock)

        plays += 1
        ms += played
        let habit = Self.habitMinutes * 60_000
        if dayMs < habit, dayMs + played >= habit { habitDays += 1 }
        dayMs += played
        raise(.marathon, to: dayMs / 60_000)
        addHour(hour, today, played)
        if play.isEpisode {
            addEpisode(play, played)
        } else {
            addSong(play, today)
        }

        for kind in BadgeKind.allCases where earned[kind] == nil && isMet(kind) { earned[kind] = play.date }
    }

    private mutating func startDay(_ today: Int, _ clock: Date) {
        guard today != day else { return }
        if let day { raise(.boomerang, to: today - day - 1) }
        run = day == today - 1 ? run + 1 : 1
        raise(.streak, to: run)
        day = today
        days += 1
        isWeekend = Self.local.isDateInWeekend(clock)
        dayMs = 0
        daySongs = [:]
        dayArtists = [:]
        dayEpisodes = [:]
        countDate(clock)
    }

    /// The badges for the day of the week, and for special dates.
    private mutating func countDate(_ clock: Date) {
        let month = Self.gregorian.component(.month, from: clock)
        let monthDay = Self.gregorian.component(.day, from: clock)
        // 1 is Sunday.
        let weekday = Self.gregorian.component(.weekday, from: clock)
        months.insert(month)
        if weekday == 2 { mondays += 1 }
        if weekday == 6, monthDay == 13 { raise(.blackCat, to: 1) }
        if month == 10, monthDay == 31 { raise(.spookyPup, to: 1) }
        if month == 1, monthDay == 1 { raise(.newYearPup, to: 1) }
        if month == 6, monthDay == 21 { raise(.musicDay, to: 1) }
    }

    private mutating func addHour(_ hour: Int, _ today: Int, _ played: Int) {
        hours.insert(hour)
        if hour < 5 { shareMs[.nightOwl, default: 0] += played }
        if (5..<9).contains(hour) { shareMs[.earlyBird, default: 0] += played }
        if (12..<14).contains(hour) { shareMs[.lunchBreak, default: 0] += played }
        if hour >= 20 { shareMs[.primeTime, default: 0] += played }
        if isWeekend { shareMs[.weekendWarrior, default: 0] += played }
        if (3..<5).contains(hour) { lateNights.insert(today) }
    }

    private mutating func addEpisode(_ play: RecapPlay, _ played: Int) {
        episodeMs += played
        dayEpisodes[play.songId, default: 0] += played
        raise(.longStory, to: (dayEpisodes[play.songId] ?? 0) / 60_000)
        raise(.bingeListener, to: dayEpisodes.count)
        if let show = play.show { shows.insert(show) }
    }

    private mutating func addSong(_ play: RecapPlay, _ today: Int) {
        let song = play.songId
        songPlays[song, default: 0] += 1
        daySongs[song, default: 0] += 1
        if daySongs[song] == 1 { songDays[song, default: 0] += 1 }
        raise(.loyalPup, to: songPlays[song] ?? 0)
        raise(.onRepeat, to: daySongs[song] ?? 0)
        raise(.fullBowl, to: daySongs.count)
        raise(.comfortSong, to: songDays[song] ?? 0)
        if let last = lastPlayed[song] { raise(.throwback, to: today - last) }
        lastPlayed[song] = today
        addKind(of: play)
        if let artist = play.artist { addArtist(artist, song) }
    }

    /// Short songs, long songs, and songs from Files.
    private mutating func addKind(of play: RecapPlay) {
        if play.length > 0, play.length < Self.shortMinutes * 60 { shortSongs.insert(play.songId) }
        if play.length > Self.longMinutes * 60 { longSongs.insert(play.songId) }
        if play.isOwnFile { ownFiles.insert(play.songId) }
    }

    private mutating func addArtist(_ artist: String, _ song: String) {
        artistPlays[artist, default: 0] += 1
        dayArtists[artist, default: 0] += 1
        artistSongs[artist, default: []].insert(song)
        if artistPlays[artist] == Self.packPlays { packArtists += 1 }
        if dayArtists[artist] == 1 { artistDays[artist, default: 0] += 1 }
        raise(.superfan, to: artistPlays[artist] ?? 0)
        raise(.takeover, to: dayArtists[artist] ?? 0)
        raise(.varietyPack, to: dayArtists.count)
        raise(.bestBuddy, to: artistDays[artist] ?? 0)
        raise(.deepDiver, to: artistSongs[artist]?.count ?? 0)
    }

    private mutating func raise(_ kind: BadgeKind, to value: Int) {
        best[kind] = max(best[kind] ?? 0, value)
    }

    private func count(_ kind: BadgeKind) -> Int {
        switch kind {
        case .ironPaw, .diamondPaw: best[.streak] ?? 0
        case .explorer, .globetrotter: artistPlays.count
        case .podcastSage: episodeMs / 3_600_000
        case .podcastPup: episodeMs / 60_000
        case .timeBender: changedSpeed ? 1 : 0
        case .firstSteps, .highFive, .thousandClub, .topDog: plays
        case .hundredHours, .summit: ms / 3_600_000
        case .insomniac: lateNights.count
        case .oldFriend, .dogYear: days
        case .collector: songPlays.count
        case .aroundTheClock: hours.count
        case .mondayMood: mondays
        case .allSeasons: months.count
        case .goodHabit: habitDays
        case .packLeader: packArtists
        case .shortAndSweet: shortSongs.count
        case .longJam: longSongs.count
        case .showHopper: shows.count
        case .homeTapes: ownFiles.count
        default: best[kind] ?? 0
        }
    }

    private func share(_ kind: BadgeKind) -> Double {
        ms > 0 ? Double(shareMs[kind] ?? 0) / Double(ms) : 0
    }

    private func isMet(_ kind: BadgeKind) -> Bool {
        switch kind.rule {
        case .share(let needed, _): ms >= Self.shareMinutes * 60_000 && share(kind) >= needed
        case .count(let goal, _): count(kind) >= goal
        }
    }

    private func badge(_ kind: BadgeKind) -> RecapBadge {
        let progress: Double
        let text: String
        switch kind.rule {
        case .share(let needed, let label):
            let minutes = ms / 60_000
            progress = share(kind) / needed * min(1, Double(minutes) / Double(Self.shareMinutes))
            text = minutes >= Self.shareMinutes
                ? "\(Int(share(kind) * 100))% \(label)"
                : "\(minutes)/\(Self.shareMinutes) min listened"
        case .count(let goal, let unit):
            let value = count(kind)
            progress = Double(value) / Double(goal)
            text = "\(min(value, goal).formatted())/\(goal.formatted()) \(unit)"
        }
        return RecapBadge(
            kind: kind,
            isUnlocked: earned[kind] != nil || isMet(kind),
            earnedOn: earned[kind],
            progress: min(1, max(0, progress)),
            progressText: text
        )
    }
}
