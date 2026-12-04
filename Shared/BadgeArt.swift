//
//  BadgeArt.swift
//  Compiled into both targets: the app (Trop) and the widget extension (WoofWidgets).
//

import SwiftUI

extension BadgeKind {
    var art: StickerArt {
        switch self {
        case .nightOwl: .nightOwl
        case .earlyBird: .earlyBird
        case .loyalPup: .loyalPup
        case .streak: .streak
        case .explorer: .explorer
        case .podcastSage: .podcastSage
        case .timeBender: .timeBender
        case .firstSteps: .firstSteps
        case .thousandClub: .thousandClub
        case .hundredHours: .hundredHours
        case .marathon: .marathon
        case .weekendWarrior: .weekendWarrior
        case .lunchBreak: .lunchBreak
        case .insomniac: .insomniac
        case .ironPaw: .ironPaw
        case .oldFriend: .oldFriend
        case .onRepeat: .onRepeat
        case .superfan: .superfan
        case .deepDiver: .deepDiver
        case .collector: .collector
        case .varietyPack: .varietyPack
        case .podcastPup: .podcastPup
        case .bingeListener: .bingeListener
        case .primeTime: .primeTime
        case .aroundTheClock: .aroundTheClock
        case .mondayMood: .mondayMood
        case .blackCat: .blackCat
        case .spookyPup: .spookyPup
        case .newYearPup: .newYearPup
        case .musicDay: .musicDay
        case .allSeasons: .allSeasons
        case .diamondPaw: .diamondPaw
        case .dogYear: .dogYear
        case .boomerang: .boomerang
        case .goodHabit: .goodHabit
        case .highFive: .highFive
        case .topDog: .topDog
        case .summit: .summit
        case .longStory: .longStory
        case .fullBowl: .fullBowl
        case .shortAndSweet: .shortAndSweet
        case .globetrotter: .globetrotter
        case .bestBuddy: .bestBuddy
        case .packLeader: .packLeader
        case .comfortSong: .comfortSong
        case .throwback: .throwback
        case .showHopper: .showHopper
        case .takeover: .takeover
        case .longJam: .longJam
        case .homeTapes: .homeTapes
        }
    }
}

extension StickerArt {
    fileprivate static let nightOwl = StickerArt(parts: [
        fill("M22 12Q32 22 50 21Q68 22 78 12Q84 30 82 52Q84 91 50 92Q16 91 18 52Q16 30 22 12Z", 0x6b4fd8),
        fill("M50 54C64 54 69 66 66 78C62 87 38 87 34 78C31 66 36 54 50 54Z", 0xcdbcff),
        line("M22 56Q20 72 30 83M78 56Q80 72 70 83", 0x4a30ad, 8),
        dot(35, 40, 14, 0xfff4d6),
        dot(65, 40, 14, 0xfff4d6),
        dot(38, 41, 7, 0x1e1740),
        dot(62, 41, 7, 0x1e1740),
        dot(40.5, 38.5, 2.2, 0xffffff),
        dot(64.5, 38.5, 2.2, 0xffffff),
        fill("M44 48L56 48L50 59Z", 0xffa51f),
        line("M43 68L47 71M53 71L57 68M47 77L50 79L53 77", 0x8e78e6, 3.5),
    ])

    fileprivate static let earlyBird = StickerArt(parts: [
        dot(66, 33, 25, 0xffd23e),
        line("M22 62L9 46", 0x1667bd, 13),
        dot(46, 58, 29, 0x2f9bff),
        fill("M46 87C62 87 74 76 74 62C62 60 48 68 34 84Q40 87 46 87Z", 0xe6f5ff),
        fill("M72 50L89 56L72 63Z", 0xff8a1f),
        dot(58, 49, 4.4, 0x10233d),
        dot(59.4, 47.6, 1.4, 0xffffff),
        line("M28 54Q34 72 50 66", 0x1667bd, 10),
        line("M40 88L40 92M54 87L54 92", 0xff8a1f, 5),
    ])

    fileprivate static let loyalPup = StickerArt(parts: [
        line("M14 36C14 16 86 16 86 36C86 56 14 56 14 36Z", 0xe0453a, 14),
        line("M22 27Q32 21 45 20", 0xff9b92, 4.5),
        line("M50 50L50 56", 0xb78a12, 8),
        dot(50, 72, 20, 0xf5c542),
        fill("M50 84C39 76 36 70 39 65C42 61 48 62 50 67C52 62 58 61 61 65C64 70 61 76 50 84Z", 0xe0453a),
    ])

    fileprivate static let streak = StickerArt(parts: [
        fill("M28 54L8 40Q6 56 13 66Q18 74 30 76Z", 0xb5281c),
        fill("M72 54L92 40Q94 56 87 66Q82 74 70 76Z", 0xb5281c),
        fill("M52 8C55 24 80 38 80 63C80 82 66 92 50 92C34 92 20 82 20 63C20 50 29 44 33 31Q37 38 42 38C41 27 45 17 52 8Z", 0xff5a36),
        fill("M50 64C60 64 67 70 67 78C67 86 59 89 50 89C41 89 33 86 33 78C33 70 40 64 50 64Z", 0xffc93c),
        dot(40, 56, 5.5, 0x3b0f0a),
        dot(60, 56, 5.5, 0x3b0f0a),
        dot(41.8, 54.2, 1.8, 0xffffff),
        dot(61.8, 54.2, 1.8, 0xffffff),
        dot(45, 73, 2, 0xb5281c),
        dot(55, 73, 2, 0xb5281c),
        line("M43 80Q50 85 57 80", 0xb5281c, 3.5),
    ])

    fileprivate static let explorer = StickerArt(parts: [
        line("M50 8L50 12", 0x0b6f64, 14),
        dot(50, 54, 39, 0x14a594),
        dot(50, 54, 28, 0xf0fffb),
        dot(50, 31, 2.6, 0x0b6f64),
        dot(50, 77, 2.6, 0x0b6f64),
        dot(27, 54, 2.6, 0x0b6f64),
        dot(73, 54, 2.6, 0x0b6f64),
        fill("M65 37L55.5 59L44.5 49Z", 0xe0453a),
        fill("M35 71L55.5 59L44.5 49Z", 0x23305f),
        dot(50, 54, 4, 0xffd23e),
        line("M19 46Q23 31 36 24", 0x86ead9, 5),
    ])

    fileprivate static let podcastSage = StickerArt(parts: [
        line("M30 34L68 12", 0x8a93a5, 6),
        bar(8, 32, 84, 56, radius: 14, 0xe0653a),
        dot(34, 60, 18, 0xfff1dc),
        dot(34, 60, 8, 0xb8463a),
        bar(60, 44, 24, 10, radius: 4, 0xffe79e),
        dot(64, 72, 5, 0xfff1dc),
        dot(80, 72, 5, 0xfff1dc),
    ])

    fileprivate static let timeBender = StickerArt(parts: [
        fill("M16 26L46 50L16 74Z", 0x62a6ff),
        line("M16 26L46 50L16 74Z", 0x62a6ff, 13),
        fill("M52 26L84 50L52 74Z", 0x1f5fe0),
        line("M52 26L84 50L52 74Z", 0x1f5fe0, 13),
        line("M15 30L15 42", 0xd7e9ff, 5),
        line("M51 30L51 42", 0x9dc6ff, 5),
    ])

    fileprivate static let firstSteps = StickerArt(parts: [
        line("M50 16Q46 8 40 9M50 16Q52 7 59 8", 0xff9f1f, 5),
        dot(50, 39, 26, 0xffdb3d),
        dot(40, 36, 3.8, 0x3a2a08),
        dot(60, 36, 3.8, 0x3a2a08),
        fill("M44 41L56 41L50 49Z", 0xff8a1f),
        fill("M14 56L26 47L35 57L43 48L50 58L57 48L65 57L74 47L86 56C86 80 70 92 50 92C30 92 14 80 14 56Z", 0x8fd0f5),
        dot(32, 72, 4.5, 0x4ba3d8),
        dot(54, 78, 5.5, 0x4ba3d8),
        dot(70, 68, 4, 0x4ba3d8),
    ])

    fileprivate static let thousandClub = StickerArt(parts: [
        fill(
            "M13 24L87 24Q92 24 92 29L92 40Q82 42 82 50Q82 58 92 60L92 71Q92 76 87 76L13 76Q8 76 8 71L8 60Q18 58 18 50Q18 42 8 40L8 29Q8 24 13 24Z",
            0xf2468e
        ),
        fill("M44 32L49.3 43.7L62.1 45.1L52.6 53.8L55.2 66.4L44 60L32.8 66.4L35.4 53.8L25.9 45.1L38.7 43.7Z", 0xffe23a),
        line("M44 32L49.3 43.7L62.1 45.1L52.6 53.8L55.2 66.4L44 60L32.8 66.4L35.4 53.8L25.9 45.1L38.7 43.7Z", 0xffe23a, 3),
        line("M71 33L71 37M71 48L71 52M71 63L71 67", 0xffc4dc, 4.5),
    ])

    fileprivate static let hundredHours = StickerArt(parts: [
        fill("M27 20L73 20C73 38 57 43 57 50C57 57 73 62 73 80L27 80C27 62 43 57 43 50C43 43 27 38 27 20Z", 0xaee4ff),
        fill("M33 31L67 31C64 40 53 43 50 49C47 43 36 40 33 31Z", 0xffa51f),
        fill("M50 59C59 65 67 70 68 80L32 80C33 70 41 65 50 59Z", 0xffa51f),
        line("M50 46L50 64", 0xffa51f, 3.5),
        bar(17, 8, 66, 14, radius: 7, 0x9a5a2b),
        bar(17, 78, 66, 14, radius: 7, 0x9a5a2b),
        line("M26 13L42 13", 0xd69b62, 3.5),
    ])

    fileprivate static let marathon = StickerArt(parts: [
        fill("M10 30Q20 42 31 36Q37 32 39 26L61 48Q69 55 82 58Q91 61 91 74L10 74Z", 0x83cf1b),
        fill("M10 30Q17 38 25 38L25 74L10 74Z", 0x57980c),
        line("M49 44L42 51M58 51L51 58", 0xf4ffe0, 5.5),
        line("M38 66L66 66", 0x4c870a, 4.5),
        line("M14 80L87 80", 0x23305f, 12),
        line("M22 80L30 80M42 80L50 80M62 80L70 80", 0x8fa1d0, 4),
    ])

    fileprivate static let weekendWarrior = StickerArt(parts: [
        fill("M50 14L84 78Q50 96 16 78Z", 0xb63fd0),
        line("M42 33Q50 37 58 33", 0xffe23a, 7),
        line("M32 53Q50 63 68 53", 0x62e0b4, 8),
        line("M18 79Q50 94 82 79", 0x7a2394, 9),
        dot(50, 14, 10, 0xffe23a),
        dot(47, 11, 3, 0xfff8c2),
        dot(38, 70, 4, 0xffc4f2),
        dot(62, 71, 4, 0xffc4f2),
    ])

    fileprivate static let lunchBreak = StickerArt(parts: [
        bar(10, 68, 80, 20, radius: 9, 0xc97a2c),
        line("M18 66L82 66", 0xa8452e, 11),
        fill("M16 55L84 55L62 72L54 62L24 62Z", 0xffd23e),
        line("M14 53Q22 61 32 53Q41 47 50 54Q59 61 68 53Q77 47 86 54", 0x5fbf2f, 9),
        fill("M10 47C10 22 28 13 50 13C72 13 90 22 90 47Z", 0xeda64a),
        line("M32 30L35 28M49 25L52 26M64 32L67 34M44 38L47 37", 0xfff0cf, 4),
    ])

    fileprivate static let insomniac = StickerArt(parts: [
        fill("M60 9C33 5 11 25 11 51C11 78 36 96 61 89C71 86 79 80 84 72C62 77 43 65 42 45C41 30 48 17 60 9Z", 0xffd84a),
        dot(29, 48, 4.2, 0x4b3a05),
        dot(30.4, 46.6, 1.4, 0xffffff),
        line("M33 64Q40 68 45 64", 0x4b3a05, 3.5),
        dot(25, 60, 3.6, 0xffab4a),
        fill("M74 19L78.1 28.3L88.3 29.4L80.7 36.2L82.8 46.1L74 41L65.2 46.1L67.3 36.2L59.7 29.4L69.9 28.3Z", 0x8a7bff),
        line("M74 19L78.1 28.3L88.3 29.4L80.7 36.2L82.8 46.1L74 41L65.2 46.1L67.3 36.2L59.7 29.4L69.9 28.3Z", 0x8a7bff, 3),
    ])

    fileprivate static let ironPaw = StickerArt(parts: [
        dot(20, 47, 11, 0x66758e),
        dot(38, 24, 12, 0x66758e),
        dot(62, 24, 12, 0x66758e),
        dot(80, 47, 11, 0x66758e),
        fill("M50 45C65 45 78 62 76 75C74 88 61 88 50 84C39 88 26 88 24 75C22 62 35 45 50 45Z", 0x66758e),
        line("M35 65Q40 55 50 54", 0xcfdaea, 5.5),
        line("M16 45L18 42M34 22L36 18M58 22L60 18M76 45L78 42", 0xcfdaea, 4),
    ])

    fileprivate static let oldFriend = StickerArt(parts: [
        dot(20, 64, 13, 0xe6b667),
        dot(36, 80, 13, 0xe6b667),
        dot(64, 20, 13, 0xe6b667),
        dot(80, 36, 13, 0xe6b667),
        line("M31 69L69 31", 0xe6b667, 24),
        line("M41 52L57 36", 0xfff0cc, 6),
        line("M15 63L17 59M62 15L58 18", 0xfff0cc, 4.5),
    ])

    fileprivate static let onRepeat = StickerArt(parts: [
        line("M18 60Q14 25 50 25L58 25", 0x14b3d6, 14),
        fill("M58 11L80 25L58 39Z", 0x14b3d6),
        line("M58 11L80 25L58 39Z", 0x14b3d6, 6),
        line("M82 40Q86 75 50 75L42 75", 0x0a7299, 14),
        fill("M42 61L20 75L42 89Z", 0x0a7299),
        line("M42 61L20 75L42 89Z", 0x0a7299, 6),
        line("M19 48Q21 33 36 26", 0xb6f1ff, 4.5),
    ])

    fileprivate static let superfan = StickerArt(parts: [
        fill("M50 15L61.2 37.6L86.1 41.3L68.1 58.9L72.3 83.7L50 72L27.7 83.7L31.9 58.9L13.9 41.3L38.8 37.6Z", 0xffb81f),
        line("M50 15L61.2 37.6L86.1 41.3L68.1 58.9L72.3 83.7L50 72L27.7 83.7L31.9 58.9L13.9 41.3L38.8 37.6Z", 0xffb81f, 11),
        line("M36 39L24 41", 0xfff0a6, 6),
        dot(41, 51, 4, 0x4b3205),
        dot(59, 51, 4, 0x4b3205),
        fill("M42 59Q50 73 58 59Z", 0x8a2a1c),
    ])

    fileprivate static let deepDiver = StickerArt(parts: [
        line("M86 20L86 66Q86 86 66 86L58 86", 0xff8a1f, 10),
        line("M86 13L86 22", 0xe0453a, 11),
        bar(8, 32, 68, 44, radius: 20, 0x1f5fe0),
        fill("M30 70L54 70L50 84Q42 90 34 84Z", 0x1f5fe0),
        bar(16, 40, 52, 28, radius: 13, 0xa5ebff),
        fill("M34 70Q42 56 50 70Z", 0x1f5fe0),
        line("M25 53L33 46", 0xffffff, 5),
    ])

    fileprivate static let collector = StickerArt(parts: [
        bar(12, 66, 76, 23, radius: 6, 0x23305f),
        bar(26, 72, 34, 11, radius: 3, 0xcfe0ff),
        dot(76, 77.5, 4, 0x8fa1d0),
        bar(18, 41, 74, 23, radius: 6, 0xe0453a),
        bar(44, 47, 36, 11, radius: 3, 0xffe1d6),
        dot(30, 52.5, 4, 0xffaaa2),
        bar(8, 16, 74, 23, radius: 6, 0x14a594),
        bar(20, 22, 34, 11, radius: 3, 0xe3fff9),
        dot(70, 27.5, 4, 0x86ead9),
    ])

    fileprivate static let varietyPack = StickerArt(parts: [
        fill("M52 12C78 12 93 29 93 49C93 64 81 67 71 65C61 63 57 71 61 79C64 87 57 90 48 90C24 90 7 73 7 52C7 29 26 12 52 12Z", 0xd98e4b),
        dot(30, 34, 8, 0xe0453a),
        dot(52, 26, 8, 0xffe23a),
        dot(74, 36, 8, 0x2f7bff),
        dot(23, 56, 8, 0x62d946),
        dot(37, 74, 8, 0xb63fd0),
    ])

    fileprivate static let podcastPup = StickerArt(parts: [
        line("M24 46Q24 74 50 74Q76 74 76 46", 0x5b6475, 8),
        line("M50 74L50 88M36 90L64 90", 0x5b6475, 8),
        bar(34, 8, 32, 54, radius: 16, 0x8f6cf0),
        line("M44 30L56 30M44 40L56 40", 0x4a30ad, 4),
        line("M43 22Q44 15 50 14", 0xdfd1ff, 5),
    ])

    fileprivate static let bingeListener = StickerArt(parts: [
        line("M16 62Q14 14 50 14Q86 14 84 62", 0x2f7bff, 11),
        bar(8, 52, 22, 38, radius: 10, 0x1f4fd8),
        bar(70, 52, 22, 38, radius: 10, 0x1f4fd8),
        line("M26 60L26 82M74 60L74 82", 0x8fc0ff, 5),
        line("M28 32Q36 21 50 21", 0xb5d8ff, 4),
    ])

    fileprivate static let primeTime = StickerArt(parts: [
        line("M25 80L25 89M75 80L75 89", 0x6b3a1e, 7),
        bar(20, 22, 60, 46, radius: 14, 0xd9487d),
        line("M50 30L50 48", 0xa82a5b, 4),
        bar(18, 54, 64, 28, radius: 8, 0xf78bb0),
        line("M50 60L50 74", 0xd9487d, 3.5),
        bar(7, 42, 20, 41, radius: 10, 0xb8326a),
        bar(73, 42, 20, 41, radius: 10, 0xb8326a),
        line("M13 54Q13 49 18 48", 0xffc0d6, 4),
    ])

    fileprivate static let aroundTheClock = StickerArt(parts: [
        line("M18 50L9 50M28 28L21 21M28 72L21 79", 0xff8a1f, 7),
        fill("M50 16C31 16 16 31 16 50C16 69 31 84 50 84L52 84L52 16Z", 0xffc21f),
        fill("M50 16C69 16 84 31 84 50C84 69 69 84 50 84Z", 0x2b3a8f),
        dot(64, 34, 3.2, 0xfff3c4),
        dot(73, 48, 2.4, 0xfff3c4),
        dot(61, 56, 2.2, 0xfff3c4),
        dot(67, 67, 3.2, 0xfff3c4),
        line("M25 47Q27 35 37 28", 0xfff0a6, 5.5),
    ])

    fileprivate static let mondayMood = StickerArt(parts: [
        line("M36 28Q29 21 36 12M54 28Q47 21 54 12", 0xa9b4c7, 5.5),
        line("M70 49Q91 45 89 60Q87 74 68 74", 0xc9502f, 9),
        bar(14, 37, 60, 53, radius: 15, 0xf0714a),
        bar(21, 42, 46, 11, radius: 5.5, 0x6b3a1e),
        dot(35, 67, 3.8, 0x4d1606),
        dot(53, 67, 3.8, 0x4d1606),
        line("M39 78L49 78", 0x4d1606, 3.8),
    ])

    fileprivate static let blackCat = StickerArt(parts: [
        line("M24 66L9 62M24 73L10 77M76 66L91 62M76 73L90 77", 0x8d93b8, 3.5),
        fill("M18 52L17 11Q34 15 46 28Z", 0x34364f),
        fill("M82 52L83 11Q66 15 54 28Z", 0x34364f),
        fill("M24 34L23 20Q31 23 36 29Z", 0xff8fb1),
        fill("M76 34L77 20Q69 23 64 29Z", 0xff8fb1),
        dot(50, 57, 34, 0x34364f),
        dot(36, 53, 9, 0xffe23a),
        dot(64, 53, 9, 0xffe23a),
        line("M36 48L36 58M64 48L64 58", 0x14152b, 4),
        fill("M45 65L55 65L50 71Z", 0xff8fb1),
        line("M50 71Q46 79 40 75M50 71Q54 79 60 75", 0xa5abd0, 3.2),
    ])

    fileprivate static let spookyPup = StickerArt(parts: [
        line("M50 28Q49 16 59 11", 0x3f7a0a, 9),
        bar(7, 31, 42, 57, radius: 21, 0xe8731a),
        bar(51, 31, 42, 57, radius: 21, 0xe8731a),
        bar(27, 27, 46, 64, radius: 23, 0xff8f2e),
        fill("M29 54L45 54L37 41Z", 0x4a1d00),
        fill("M55 54L71 54L63 41Z", 0x4a1d00),
        fill("M27 63Q50 72 73 63Q68 83 50 83Q32 83 27 63Z", 0x4a1d00),
        fill("M44 67L53 67L53 74L44 74Z", 0xff8f2e),
        line("M15 52Q15 43 21 39", 0xffc48a, 4.5),
    ])

    fileprivate static let newYearPup = StickerArt(parts: [
        line("M44 46Q52 32 42 18", 0x2f7bff, 6),
        line("M57 59Q72 48 86 58", 0x3fb04a, 6),
        line("M53 49L72 27", 0xb63fd0, 6),
        dot(27, 25, 5, 0xe0453a),
        dot(60, 14, 5, 0xffb81f),
        dot(87, 19, 5.5, 0x14a594),
        dot(88, 39, 4.5, 0xff6f91),
        dot(76, 76, 5, 0x2f9bff),
        fill("M11 90L30 42L59 71Z", 0xffd23e),
        line("M11 90L30 42L59 71Z", 0xffd23e, 5),
        line("M24 59L42 77M17 75L26 84", 0xe0453a, 6),
        line("M31 42Q49 47 59 70", 0xc47a00, 7),
    ])

    fileprivate static let musicDay = StickerArt(parts: [
        line("M34 20L30 9M19 35L8 31M19 63L8 67M34 78L30 89M66 20L70 9M81 35L92 31M81 63L92 67M66 78L70 89", 0xff8a1f, 7),
        dot(50, 49, 31, 0xffd23e),
        line("M30 42Q33 31 43 27", 0xfff0a6, 5),
        line("M43 63L43 36L64 32L64 58", 0x4b3205, 6),
        dot(37.5, 63, 6.5, 0x4b3205),
        dot(58.5, 58, 6.5, 0x4b3205),
    ])

    fileprivate static let allSeasons = StickerArt(parts: [
        dot(50, 28, 21, 0xff8fb1),
        dot(72, 50, 21, 0xffd23e),
        dot(50, 72, 21, 0xf0713a),
        dot(28, 50, 21, 0x6fc3f2),
        line("M40 22Q43 15 50 14", 0xffd6e3, 4.5),
        dot(50, 50, 15, 0xfff6d6),
        dot(45, 48, 2.5, 0x4b3205),
        dot(55, 48, 2.5, 0x4b3205),
        line("M45 54Q50 59 55 54", 0x4b3205, 2.8),
    ])

    fileprivate static let diamondPaw = StickerArt(parts: [
        fill("M27 16L73 16L91 40L50 88L9 40Z", 0x4fd0f5),
        line("M27 16L73 16L91 40L50 88L9 40Z", 0x4fd0f5, 6),
        fill("M91 40L50 88L68 40L73 16Z", 0x22a9d8),
        line("M17 37L28 22", 0xe3fbff, 5),
        dot(33.5, 41, 5.2, 0x0b4f78),
        dot(44, 32, 5.8, 0x0b4f78),
        dot(56, 32, 5.8, 0x0b4f78),
        dot(66.5, 41, 5.2, 0x0b4f78),
        fill("M50 43C58 43 65 52 63 59C62 66 55 65 50 63C45 65 38 66 37 59C35 52 42 43 50 43Z", 0x0b4f78),
    ])

    fileprivate static let dogYear = StickerArt(parts: [
        line("M12 88L88 88", 0x8fa1d0, 8),
        fill("M50 6Q59 15 56 21Q50 27 44 21Q41 15 50 6Z", 0xffb81f),
        bar(45, 26, 10, 26, radius: 3, 0x2f9bff),
        line("M47 36L53 33", 0xd7ecff, 3.5),
        bar(16, 50, 68, 36, radius: 8, 0xb9702f),
        fill("M16 64L16 56Q16 45 27 45L73 45Q84 45 84 56L84 64Q78 74 71 65Q65 57 59 67Q50 79 41 67Q35 57 29 65Q22 74 16 64Z", 0xff8fb1),
        line("M28 53L32 55M44 56L48 53M62 53L66 56", 0xfff3c4, 3.5),
    ])

    fileprivate static let boomerang = StickerArt(parts: [
        line("M50 80Q75 75 80 50", 0x8fa1d0, 5.5),
        line("M18 80Q20 22 80 19", 0xc9641a, 21),
        line("M28 45Q36 33 49 28", 0xffb36b, 5.5),
        line("M11 70L27 71M70 12L71 28", 0xffe23a, 5),
    ])

    fileprivate static let goodHabit = StickerArt(parts: [
        line("M50 60L50 36", 0x3f7a0a, 6.5),
        fill("M50 41Q21 43 14 15Q46 11 50 41Z", 0x83cf1b),
        fill("M50 46Q56 18 87 21Q85 51 50 46Z", 0x4fa82a),
        line("M27 23Q36 26 41 33", 0xd0f78f, 4),
        fill("M25 62L75 62L68 92L32 92Z", 0xc9502f),
        bar(18, 54, 64, 15, radius: 6, 0xf0824f),
        dot(42, 77, 3, 0x4d1606),
        dot(58, 77, 3, 0x4d1606),
        line("M46 83Q50 87 54 83", 0x4d1606, 3),
    ])

    fileprivate static let highFive = StickerArt(parts: [
        line("M35 58L28 28M46 54L44 15M58 54L61 15M69 58L77 29M35 78L14 60", 0xffc933, 12.5),
        bar(28, 48, 48, 44, radius: 19, 0xffc933),
        line("M38 68Q48 60 64 63M40 79Q48 74 54 78", 0xc48a00, 4),
        line("M42 18L43 28M59 28L60 18", 0xfff0a6, 3.5),
    ])

    fileprivate static let topDog = StickerArt(parts: [
        line("M28 24Q8 21 13 38Q17 52 35 51M72 24Q92 21 87 38Q83 52 65 51", 0xd18b00, 7.5),
        line("M50 60L50 78", 0xd18b00, 11),
        bar(27, 76, 46, 16, radius: 5, 0x6b3a1e),
        fill("M23 11L77 11Q80 63 50 66Q20 63 23 11Z", 0xffcf2e),
        line("M25 12L75 12", 0xffe98f, 7),
        line("M42 37L58 37", 0x9a6500, 8),
        dot(41, 33, 5, 0x9a6500),
        dot(41, 41, 5, 0x9a6500),
        dot(59, 33, 5, 0x9a6500),
        dot(59, 41, 5, 0x9a6500),
    ])

    fileprivate static let summit = StickerArt(parts: [
        line("M48 30L48 9", 0x8a93a5, 5),
        fill("M48 7L72 15L48 24Z", 0xe0453a),
        fill("M46 86L72 44L92 86Z", 0x4b5ea8),
        line("M46 86L72 44L92 86Z", 0x4b5ea8, 5),
        fill("M9 86L48 30L78 86Z", 0x8496dd),
        line("M9 86L48 30L78 86Z", 0x8496dd, 5),
        fill("M48 28L64 57L56 53L49 62L41 53L30 55Z", 0xf2f7ff),
    ])

    fileprivate static let longStory = StickerArt(parts: [
        fill("M8 28Q30 18 50 30Q70 18 92 28L92 84Q70 75 50 87Q30 75 8 84Z", 0x7a4b1d),
        fill("M13 25Q33 15 50 27L50 80Q33 69 13 77Z", 0xfff3d6),
        fill("M87 25Q67 15 50 27L50 80Q67 69 87 77Z", 0xf5dfb0),
        line("M21 35Q32 32 42 37M21 47Q32 44 42 49M21 59Q32 56 42 61", 0xc9a66a, 4),
        line("M58 37Q68 32 79 35M58 49Q68 44 79 47", 0xb78a4a, 4),
        fill("M64 54L76 52L76 74L70 68L64 76Z", 0xe0453a),
    ])

    fileprivate static let fullBowl = StickerArt(parts: [
        dot(27, 40, 10, 0xa35d22),
        dot(73, 40, 10, 0xa35d22),
        dot(38, 29, 11, 0xd98e4b),
        dot(61, 28, 11, 0xc47a38),
        dot(50, 39, 12, 0xb9702f),
        line("M33 26Q36 22 40 23M56 25Q59 21 63 22", 0xf2c08c, 3.5),
        fill("M16 48L84 48L93 82Q94 89 87 89L13 89Q6 89 7 82Z", 0x2f9bff),
        line("M17 49L83 49", 0x1667bd, 8),
        line("M41 71L59 71", 0xe6f5ff, 8),
        dot(40, 67, 5, 0xe6f5ff),
        dot(40, 75, 5, 0xe6f5ff),
        dot(60, 67, 5, 0xe6f5ff),
        dot(60, 75, 5, 0xe6f5ff),
    ])

    fileprivate static let shortAndSweet = StickerArt(parts: [
        fill("M30 50L10 31Q17 50 10 69Z", 0xffa8c8),
        line("M30 50L10 31Q17 50 10 69Z", 0xffa8c8, 6),
        fill("M70 50L90 31Q83 50 90 69Z", 0xffa8c8),
        line("M70 50L90 31Q83 50 90 69Z", 0xffa8c8, 6),
        dot(50, 50, 27, 0xe8327f),
        line("M50 51Q56 45 60 51Q62 64 49 64Q34 62 36 47Q40 33 57 35", 0xffe0ec, 5),
    ])

    fileprivate static let globetrotter = StickerArt(parts: [
        line("M50 80L50 90M33 91L67 91", 0x9a5a2b, 7),
        line("M73 12Q98 44 74 70Q56 88 30 78", 0xd69b62, 6.5),
        dot(46, 43, 33, 0x2f9bff),
        fill("M22 28Q33 13 49 18Q55 29 44 34Q42 45 31 44Q19 41 22 28Z", 0x62c946),
        fill("M52 43Q65 36 76 44Q75 61 61 69Q49 60 52 43Z", 0x62c946),
        line("M20 53Q23 63 31 68", 0xb5deff, 4.5),
    ])

    fileprivate static let bestBuddy = StickerArt(parts: [
        fill("M50 90C19 67 7 50 9 33C12 12 38 7 50 27C62 7 88 12 91 33C93 50 81 67 50 90Z", 0xff4f64),
        line("M18 33Q21 22 31 20", 0xffc2ca, 5.5),
        dot(37, 45, 4.4, 0x5d0d18),
        dot(63, 45, 4.4, 0x5d0d18),
        dot(28, 54, 4.8, 0xff98a5),
        dot(72, 54, 4.8, 0xff98a5),
        line("M42 55Q50 64 58 55", 0x5d0d18, 4),
    ])

    fileprivate static let packLeader = StickerArt(parts: [
        fill("M13 33L32 52L50 20L68 52L87 33L80 78L20 78Z", 0xffc21f),
        line("M13 33L32 52L50 20L68 52L87 33L80 78L20 78Z", 0xffc21f, 7),
        dot(13, 30, 6.5, 0xe0453a),
        dot(50, 16, 7.5, 0x2f7bff),
        dot(87, 30, 6.5, 0xe0453a),
        line("M23 54L26 65", 0xfff0a6, 5),
        line("M22 80L78 80", 0xc47a00, 13),
        dot(33, 80, 3.5, 0x8ff0cf),
        dot(50, 80, 4, 0xffc0d6),
        dot(67, 80, 3.5, 0x8ff0cf),
    ])

    fileprivate static let comfortSong = StickerArt(parts: [
        dot(23, 26, 15, 0xa8652e),
        dot(77, 26, 15, 0xa8652e),
        dot(23, 26, 7.5, 0xf0cfa2),
        dot(77, 26, 7.5, 0xf0cfa2),
        dot(50, 55, 37, 0xc27f42),
        bar(31, 55, 38, 29, radius: 14.5, 0xf5dab5),
        dot(34, 47, 4.5, 0x33190a),
        dot(66, 47, 4.5, 0x33190a),
        fill("M44 60L56 60L50 67Z", 0x33190a),
        line("M44 60L56 60L50 67Z", 0x33190a, 2.5),
        line("M50 67L50 72M43 73Q50 79 57 73", 0x33190a, 3),
    ])

    fileprivate static let throwback = StickerArt(parts: [
        dot(60, 51, 33, 0x2d2f47),
        line("M85 38Q89 51 85 64M76 34Q82 51 76 68", 0x8f95c2, 3.5),
        dot(60, 51, 13, 0xffe23a),
        bar(6, 15, 56, 72, radius: 6, 0xf0603a),
        dot(34, 45, 16, 0xffd23e),
        line("M20 45Q27 38 34 45Q41 52 48 45", 0xf0603a, 4.5),
        line("M19 74L49 74", 0xffd0ba, 5.5),
    ])

    fileprivate static let showHopper = StickerArt(parts: [
        dot(29, 29, 16, 0x45b32f),
        dot(71, 29, 16, 0x45b32f),
        bar(8, 31, 84, 56, radius: 28, 0x45b32f),
        dot(29, 28, 10, 0xf6fff0),
        dot(71, 28, 10, 0xf6fff0),
        dot(31, 29, 5.2, 0x14300c),
        dot(69, 29, 5.2, 0x14300c),
        dot(45, 49, 2, 0x1c5c10),
        dot(55, 49, 2, 0x1c5c10),
        dot(20, 57, 5, 0xffa3b5),
        dot(80, 57, 5, 0xffa3b5),
        line("M29 60Q50 78 71 60", 0x1c5c10, 5),
    ])

    fileprivate static let takeover = StickerArt(parts: [
        line("M50 76L50 88M30 90L70 90", 0x5b6475, 8),
        line("M21 32Q16 43 21 54M79 32Q84 43 79 54", 0xffb02e, 5),
        line("M13 22Q6 43 13 64M87 22Q94 43 87 64", 0xff8a1f, 5.5),
        bar(26, 8, 48, 70, radius: 14, 0x8f3fe0),
        dot(50, 27, 10, 0x3b1470),
        dot(50, 27, 4, 0xd9b8ff),
        dot(50, 56, 15, 0x3b1470),
        dot(50, 56, 6, 0xd9b8ff),
        line("M34 22Q34 16 40 15", 0xd9b8ff, 4),
    ])

    fileprivate static let longJam = StickerArt(parts: [
        bar(18, 26, 64, 66, radius: 16, 0xd9284f),
        line("M27 42L27 56", 0xff9db2, 6),
        bar(16, 10, 68, 20, radius: 7, 0xffc933),
        line("M28 16L28 24M42 16L42 24M58 16L58 24M72 16L72 24", 0xc78600, 4),
        bar(32, 44, 44, 34, radius: 6, 0xfff6e0),
        line("M50 68L50 52L63 50L63 65", 0x8a1530, 4.5),
        dot(46.5, 68, 4.5, 0x8a1530),
        dot(59.5, 65, 4.5, 0x8a1530),
    ])

    fileprivate static let homeTapes = StickerArt(parts: [
        fill("M50 8L92 40L8 40Z", 0xe0453a),
        line("M50 12L88 40L12 40Z", 0xe0453a, 8),
        bar(12, 38, 76, 50, radius: 9, 0x2f9bff),
        bar(20, 46, 60, 23, radius: 5, 0xfff6e0),
        dot(35, 57.5, 8, 0x23305f),
        dot(65, 57.5, 8, 0x23305f),
        dot(35, 57.5, 3, 0xfff6e0),
        dot(65, 57.5, 3, 0xfff6e0),
        line("M44 57.5L56 57.5", 0x8fa1d0, 4),
        fill("M30 88L36 75L64 75L70 88Z", 0x1667bd),
        line("M42 25L58 25", 0xff9b92, 5),
    ])
}
