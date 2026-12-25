import Foundation

/// The fonts a page's title can have. Both apps have the same ones, in the same order.
/// `title_fonts.json` has the words, artists and fonts of each style, and is the same file in both.
enum TitleFont: String, CaseIterable, Codable, CodingKeyRepresentable {
    case abrilFatface = "AbrilFatface"
    case alfaSlabOne = "AlfaSlabOne"
    case alumniSans = "AlumniSans"
    case amaticSC = "AmaticSC"
    case anton = "Anton"
    case archivoBlack = "ArchivoBlack"
    case arima = "Arima"
    case audiowide = "Audiowide"
    case bangers = "Bangers"
    case bigShouldersDisplay = "BigShouldersDisplay"
    case bigShouldersStencil = "BigShouldersStencil"
    case bioRhyme = "BioRhyme"
    case bodoniModa = "BodoniModa"
    case bowlbyOne = "BowlbyOne"
    case bricolage = "Bricolage"
    case bungee = "Bungee"
    case cabinSketch = "CabinSketch"
    case caveat = "Caveat"
    case caveatBrush = "CaveatBrush"
    case chakraPetch = "ChakraPetch"
    case chewy = "Chewy"
    case cinzel = "Cinzel"
    case cinzelDecorative = "CinzelDecorative"
    case comfortaa = "Comfortaa"
    case creepster = "Creepster"
    case dancingScript = "DancingScript"
    case eczar = "Eczar"
    case epilogue = "Epilogue"
    case exo2 = "Exo2"
    case fasterOne = "FasterOne"
    case fraunces = "Fraunces"
    case fredoka = "Fredoka"
    case genos = "Genos"
    case gluten = "Gluten"
    case grandstander = "Grandstander"
    case greatVibes = "GreatVibes"
    case grenzeGotisch = "GrenzeGotisch"
    case handjet = "Handjet"
    case imbue = "Imbue"
    case josefinSans = "JosefinSans"
    case josefinSlab = "JosefinSlab"
    case jost = "Jost"
    case kaushanScript = "KaushanScript"
    case kodeMono = "KodeMono"
    case kreon = "Kreon"
    case leagueSpartan = "LeagueSpartan"
    case lemonada = "Lemonada"
    case limelight = "Limelight"
    case lobster = "Lobster"
    case londrinaSolid = "LondrinaSolid"
    case merienda = "Merienda"
    case metalMania = "MetalMania"
    case monoton = "Monoton"
    case montserratAlternates = "MontserratAlternates"
    case mountainsOfChristmas = "MountainsOfChristmas"
    case newRocker = "NewRocker"
    case oleoScript = "OleoScript"
    case orbitron = "Orbitron"
    case oswald = "Oswald"
    case outfit = "Outfit"
    case oxanium = "Oxanium"
    case pacifico = "Pacifico"
    case passionOne = "PassionOne"
    case permanentMarker = "PermanentMarker"
    case philosopher = "Philosopher"
    case pixelifySans = "PixelifySans"
    case playfairDisplaySC = "PlayfairDisplaySC"
    case podkova = "Podkova"
    case poiretOne = "PoiretOne"
    case pressStart = "PressStart"
    case quantico = "Quantico"
    case quicksand = "Quicksand"
    case righteous = "Righteous"
    case rockSalt = "RockSalt"
    case rokkitt = "Rokkitt"
    case rubikMonoOne = "RubikMonoOne"
    case rye = "Rye"
    case sansitaSwashed = "SansitaSwashed"
    case sedgwickAve = "SedgwickAve"
    case shadowsIntoLight = "ShadowsIntoLight"
    case shrikhand = "Shrikhand"
    case silkscreen = "Silkscreen"
    case smoochSans = "SmoochSans"
    case sniglet = "Sniglet"
    case sourGummy = "SourGummy"
    case spaceGrotesk = "SpaceGrotesk"
    case specialElite = "SpecialElite"
    case stardosStencil = "StardosStencil"
    case syncopate = "Syncopate"
    case syne = "Syne"
    case teko = "Teko"
    case tektur = "Tektur"
    case texturina = "Texturina"
    case titanOne = "TitanOne"
    case tomorrow = "Tomorrow"
    case unbounded = "Unbounded"
    case unifrakturCook = "UnifrakturCook"
    case urbanist = "Urbanist"
    case vt323 = "Vt323"
    case yanoneKaffeesatz = "YanoneKaffeesatz"
    /// Whether it looks like the app's own font: no title gets it, lyrics do.
    var isPlain: Bool { TitleTables.shared.plain.contains(self) }
}

/// A font at one of its weights.
struct TitleStyle: Hashable, Codable {
    let font: TitleFont
    /// 100 to 900; 400 for a font that has only one.
    let weight: Int

    /// What a style needs for the title's shape and the cover to count least.
    private static let sure = 1.5
    /// The most a font gets for suiting several of the page's styles; one style gives 1.
    private static let both = 1.15
    /// What each place down a style's list of fonts costs.
    private static let place = 0.01
    /// The title's shape and the cover, each.
    private static let extra = 0.25
    /// The most that chance adds, so that alike pages differ.
    private static let chance = 0.6
    /// What a wide font costs on a long title.
    private static let wide = 0.3

    /// The font that suits the page best. The same facts always give the same one.
    static func pick(_ page: PageFacts) -> TitleStyle {
        let tables = TitleTables.shared
        let scores = tables.scores(page)
        let most = scores.max() ?? 0
        let sure = min(most / Self.sure, 1)
        let shape = TitleShape(page.title)
        var lists: [[TitleFont]] = switch page.isVivid {
        case true?: [tables.vivid]
        case false?: [tables.calm]
        case nil: [tables.vivid, tables.calm]
        }
        if shape.isLoud { lists.append(tables.loud) }
        if shape.isQuiet { lists.append(tables.quiet) }

        func score(_ font: TitleFont) -> Double {
            var fit = 0.0
            for (style, score) in zip(tables.styles, scores) {
                if let index = style.fonts.firstIndex(of: font) { fit += score * (1 - place * Double(index)) }
            }
            fit = most > 0 ? min(fit / most, both) : 0
            let extras = Double(lists.count { $0.contains(font) })
            let luck = TitleTables.chance(page.id + font.rawValue)
            let cost = shape.isLong && tables.wide.contains(font) ? wide : 0
            return sure * fit + (1 - 0.6 * sure) * (extra * extras + chance * luck) - cost
        }
        // The first of the best.
        var best = (font: TitleFont.righteous, score: -Double.infinity)
        for font in TitleFont.allCases where !tables.plain.contains(font) {
            let score = score(font)
            if score > best.score { best = (font, score) }
        }
        return TitleStyle(font: best.font, weight: tables.weight(of: best.font, scores: scores, sure: sure, shape: shape, id: page.id))
    }

    /// The font for the lyrics of a song whose title has this one: like it, and easy to read in long lines.
    var lyrics: TitleStyle {
        let tables = TitleTables.shared
        let partner = tables.lyrics.first { $0.value.contains(font) }?.key ?? font
        return TitleStyle(font: partner, weight: tables.nearestWeight(of: partner, to: 700))
    }
}

/// What a page or a song says about its music.
struct PageFacts: Equatable {
    struct Artist: Equatable {
        let name: String
        /// The part of the page's songs that are theirs, 0 to 1.
        let share: Double
        /// The most common first; nil until they're looked up.
        var genres: [String]?
    }

    /// Songs looked at, so that a very long list is quick too.
    private static let mostSongs = 200

    let id: String
    let title: String
    var artists: [Artist]
    let songs: [String]
    /// Whether the cover has a lively colour; nil until it's read.
    var isVivid: Bool?
}

extension PageFacts {
    /// `artists` has one name a song, or the page's own artists.
    init(id: String, title: String, artists: [String], songs: [String] = []) {
        let names = artists.prefix(Self.mostSongs)
        var counts: [(name: String, count: Int)] = []
        var places: [String: Int] = [:]
        for name in names {
            if let place = places[name] {
                counts[place].count += 1
            } else {
                places[name] = counts.count
                counts.append((name, 1))
            }
        }
        // The first of two with as many songs stays first.
        let sorted = counts.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element)
        self.init(
            id: id,
            title: title,
            artists: sorted.map { Artist(name: $0.name, share: Double($0.count) / Double(names.count)) },
            songs: Array(songs.prefix(Self.mostSongs))
        )
    }
}

/// How a title is written.
struct TitleShape {
    private static let long = 24
    /// All in capitals, or all in small letters.
    let isLoud, isQuiet: Bool
    let isLong: Bool

    init(_ title: String) {
        let letters = title.unicodeScalars.map(\.properties)
        let hasWord = letters.count { $0.isAlphabetic } > 1
        isLoud = hasWord && !letters.contains { $0.isLowercase }
        isQuiet = hasWord && !letters.contains { $0.isUppercase }
        isLong = letters.count > Self.long
    }
}

/// `title_fonts.json`, and what it says about a page.
struct TitleTables {
    struct Style: Decodable {
        /// How much a word of it in the page's title counts.
        let title: Double
        /// The weight that suits it.
        let weight: Double
        let words: [String]
        /// The best first.
        let fonts: [TitleFont]
        let artists: [String]
    }

    private struct File: Decodable {
        let styles: [Style]
        let vivid, calm, loud, quiet, wide, plain: [TitleFont]
        let lyrics: [TitleFont: [TitleFont]]
        let weights: [TitleFont: [Int]]
    }

    static let shared: TitleTables = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "title_fonts", withExtension: "json"),
              let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)) else {
            preconditionFailure("title_fonts.json is part of the app, and a test reads it")
        }
        return TitleTables(file)
    }()

    let styles: [Style]
    let vivid, calm: [TitleFont]
    /// For a title in capitals, and for one in small letters.
    let loud, quiet: [TitleFont]
    let wide: [TitleFont]
    /// Those that look like the app's own font.
    let plain: Set<TitleFont>
    /// For lyrics, each with the title fonts it goes with.
    let lyrics: [TitleFont: [TitleFont]]
    /// Of each font that has more than one, the lightest first.
    let weights: [TitleFont: [Int]]
    /// The styles of each word or phrase, and of each artist.
    private var words: [String: [Int]] = [:]
    private var artists: [String: [Int]] = [:]

    private init(_ file: File) {
        styles = file.styles
        (vivid, calm, loud, quiet) = (file.vivid, file.calm, file.loud, file.quiet)
        (wide, plain) = (file.wide, Set(file.plain))
        (lyrics, weights) = (file.lyrics, file.weights)
        for (index, style) in styles.enumerated() {
            for word in style.words { words[Self.simplified(word), default: []].append(index) }
            for artist in style.artists { artists[Self.simplified(artist), default: []].append(index) }
        }
    }

    /// Whether the app knows this artist's style itself.
    func knows(_ artist: String) -> Bool { artists[Self.simplified(artist)] != nil }

    /// How well each style suits the page.
    func scores(_ page: PageFacts) -> [Double] {
        var scores = [Double](repeating: 0, count: styles.count)
        for style in matches(page.title) { scores[style] += styles[style].title }
        for artist in page.artists {
            for style in artists[Self.simplified(artist.name)] ?? [] { scores[style] += 4 * artist.share }
            for style in matches(artist.name) { scores[style] += 1.5 * artist.share }
            var part = 3 * artist.share
            for genre in artist.genres ?? [] {
                for style in matches(genre) { scores[style] += part }
                // Each genre counts this much of the one before it.
                part *= 0.7
            }
        }
        var counts = [Int](repeating: 0, count: styles.count)
        for song in page.songs {
            for style in matches(song) { counts[style] += 1 }
        }
        // One song with "Love" in its title says nothing.
        for (style, count) in counts.enumerated() where count > 1 {
            scores[style] += 5 * Double(count) / Double(page.songs.count)
        }
        return scores
    }

    /// The font's weight nearest to the one that suits the page's styles.
    func weight(of font: TitleFont, scores: [Double], sure: Double, shape: TitleShape, id: String) -> Int {
        let usual = 650.0
        let total = scores.reduce(0, +)
        var target = usual
        if total > 0 {
            let mean = zip(styles, scores).reduce(0) { $0 + $1.0.weight * $1.1 / total }
            target += (mean - usual) * sure
        }
        if shape.isLoud { target += 150 }
        if shape.isQuiet { target -= 150 }
        // Chance moves it up to 200 up or down.
        target += (Self.chance(id + "weight") * 2 - 1) * 200
        return nearestWeight(of: font, to: target)
    }

    /// The lighter one of two as near; 400 for a font that has only one.
    func nearestWeight(of font: TitleFont, to target: Double) -> Int {
        weights[font]?.min { abs(Double($0) - target) < abs(Double($1) - target) } ?? 400
    }

    /// The styles with a word or a phrase of up to four words in `text`.
    func matches(_ text: String) -> Set<Int> {
        let parts = Self.simplified(text).split(separator: " ")
        var found = Set<Int>()
        for start in parts.indices {
            for end in start..<min(start + 4, parts.count) {
                found.formUnion(words[parts[start...end].joined(separator: " ")] ?? [])
            }
        }
        return found
    }

    /// `text`'s words in small letters, with one space between them.
    private static func simplified(_ text: String) -> String {
        text.lowercased().unicodeScalars.split { scalar in
            switch scalar.properties.generalCategory {
            case .decimalNumber, .letterNumber, .otherNumber: false
            default: !scalar.properties.isAlphabetic
            }
        }
        .map { String($0) }.joined(separator: " ")
    }

    /// 0 to 1, always the same for the same text. FNV alone gives related numbers
    /// for texts that start alike, so its bits are mixed once more.
    static func chance(_ text: String) -> Double {
        let hash = stableHash(text)
        let mixed = (hash ^ (hash >> 32)) &* 0x9e37_79b9_7f4a_7c15
        return Double((mixed ^ (mixed >> 29)) % 1000) / 1000
    }

    /// FNV-1a. Swift's own hash changes at every launch.
    static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
