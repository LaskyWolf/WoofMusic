//
//  BadgeKind.swift
//  Compiled into both targets: the app (Trop) and the widget extension (WoofWidgets).
//

/// Woof Recap's badges. The app works them out, and the stats widget shows them.
/// The widget saves them by name, so a badge keeps its name here.
enum BadgeKind: String, Codable, Sendable, CaseIterable {
    case nightOwl, earlyBird, loyalPup, streak, explorer, podcastSage, timeBender
    case firstSteps, thousandClub, hundredHours, marathon, weekendWarrior, lunchBreak, insomniac, ironPaw
    case oldFriend, onRepeat, superfan, deepDiver, collector, varietyPack, podcastPup, bingeListener
    case primeTime, aroundTheClock, mondayMood, blackCat, spookyPup, newYearPup, musicDay, allSeasons, diamondPaw
    case dogYear, boomerang, goodHabit, highFive, topDog, summit, longStory, fullBowl, shortAndSweet
    case globetrotter, bestBuddy, packLeader, comfortSong, throwback, showHopper, takeover, longJam, homeTapes
}
