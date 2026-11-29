//
//  BadgeArt.swift
//  Compiled into both targets: the app (Trop) and the widget extension (WoofWidgets).
//

import SwiftUI

/// Woof Recap's badges. The app works them out, and the stats widget shows them.
enum BadgeKind: String, Codable, Sendable, CaseIterable {
    case nightOwl, earlyBird, loyalPup, streak, explorer, podcastSage, timeBender
    case firstSteps, thousandClub, hundredHours, marathon, weekendWarrior, lunchBreak, insomniac, ironPaw
    case oldFriend, onRepeat, superfan, deepDiver, collector, varietyPack, podcastPup, bingeListener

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
}
