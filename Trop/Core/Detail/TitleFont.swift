import Foundation

/// The fonts a page's title can have. The raw value is the font's PostScript name.
enum TitleFont: String, CaseIterable {
    case abrilFatface = "AbrilFatface-Regular"
    case alfaSlabOne = "AlfaSlabOne-Regular"
    case anton = "Anton-Regular"
    case archivoBlack = "ArchivoBlack-Regular"
    case audiowide = "Audiowide-Regular"
    case bangers = "Bangers-Regular"
    case bowlbyOne = "BowlbyOne-Regular"
    case bricolage = "BricolageGrotesque-96ptExtraBold"
    case bungee = "Bungee-Regular"
    case caveatBrush = "CaveatBrush-Regular"
    case chewy = "Chewy-Regular"
    case cinzelDecorative = "CinzelDecorative-Bold"
    case creepster = "Creepster-Regular"
    case fasterOne = "FasterOne-Regular"
    case greatVibes = "GreatVibes-Regular"
    case kaushanScript = "KaushanScript-Regular"
    case limelight = "Limelight-Regular"
    case lobster = "Lobster-Regular"
    case metalMania = "MetalMania-Regular"
    case monoton = "Monoton-Regular"
    case mountainsOfChristmas = "MountainsofChristmas-Bold"
    case newRocker = "NewRocker-Regular"
    case pacifico = "Pacifico-Regular"
    case permanentMarker = "PermanentMarker-Regular"
    case playfairDisplaySC = "PlayfairDisplaySC-Bold"
    case poiretOne = "PoiretOne-Regular"
    case pressStart = "PressStart2P-Regular"
    case righteous = "Righteous-Regular"
    case rockSalt = "RockSalt-Regular"
    case rubikMonoOne = "RubikMonoOne-Regular"
    case rye = "Rye-Regular"
    case sedgwickAve = "SedgwickAveDisplay-Regular"
    case shadowsIntoLight = "ShadowsIntoLight"
    case shrikhand = "Shrikhand-Regular"
    case silkscreen = "Silkscreen-Regular"
    case specialElite = "SpecialElite-Regular"
    case titanOne = "TitanOne"
    case unifrakturCook = "UnifrakturCook-Bold"
    case vt323 = "VT323-Regular"

    /// The first theme with a matching word wins, so the narrow ones come first.
    private static let themes: [(words: [String], fonts: [TitleFont])] = [
        (["christmas", "xmas", "natale", "navidad"], [.mountainsOfChristmas]),
        (["halloween", "horror", "horrorcore", "spooky"], [.creepster]),
        (["kids", "children", "children s music", "nursery", "cartoon", "cartoons", "disney"], [.chewy]),
        (["drive", "driving", "racing", "race", "speed", "road trip", "roadtrip", "eurobeat"], [.fasterOne]),
        (["chiptune", "8 bit", "8bit", "16 bit", "video game", "video games", "videogame", "videogames", "game", "gaming", "hyperpop"],
         [.pressStart, .silkscreen, .vt323]),
        (["black metal", "death metal", "gothic", "goth"], [.unifrakturCook, .newRocker]),
        (["metal", "metalcore", "deathcore", "heavy metal"], [.metalMania, .newRocker]),
        (["punk", "pop punk", "grunge", "emo", "garage rock", "alternative rock"], [.permanentMarker, .rockSalt]),
        (["synthwave", "vaporwave", "retrowave", "disco", "funk"], [.monoton, .righteous, .shrikhand]),
        (["electronic", "edm", "house", "techno", "trance", "dubstep", "drum and bass", "dance", "electro", "rave", "dj"], [.audiowide, .righteous, .monoton]),
        (["hip hop", "rap", "trap", "drill", "phonk", "rapper"], [.bungee, .anton, .bowlbyOne, .sedgwickAve, .archivoBlack, .rubikMonoOne]),
        (["jazz", "swing", "blues", "bossa nova"], [.limelight, .poiretOne]),
        (["classical", "orchestra", "orchestral", "opera", "soundtrack", "piano", "baroque"], [.cinzelDecorative, .playfairDisplaySC]),
        (["country", "bluegrass", "western", "americana"], [.rye]),
        (["folk", "indie folk", "acoustic", "singer songwriter", "bedroom pop"], [.shadowsIntoLight, .caveatBrush, .specialElite]),
        (["lofi", "lo fi", "chill", "ambient", "sleep", "relax", "study"], [.shadowsIntoLight, .poiretOne]),
        (["latin", "reggaeton", "salsa", "bachata", "reggae", "summer", "beach"], [.kaushanScript, .pacifico, .lobster]),
        (["love", "romantic", "romance", "wedding", "soul", "r b", "rnb"], [.pacifico, .lobster, .greatVibes]),
        (["party", "workout", "gym", "hype"], [.bangers, .titanOne, .chewy, .rubikMonoOne]),
        (["rock", "hard rock", "indie rock"], [.anton, .permanentMarker, .shrikhand, .alfaSlabOne]),
        (["k pop", "kpop", "j pop", "pop", "dance pop"], [.bricolage, .titanOne, .righteous, .archivoBlack])
    ]
    private static let calm: [TitleFont] = [.abrilFatface, .playfairDisplaySC, .poiretOne, .specialElite]
    private static let vivid: [TitleFont] = [.bricolage, .righteous, .shrikhand, .titanOne, .bowlbyOne, .archivoBlack, .alfaSlabOne]

    /// By a word in the title, else by the genres in their order, else by the cover.
    /// The same `id` always gets the same font.
    static func pick(id: String, title: String, genres: [String], isVivid: Bool) -> TitleFont {
        let fonts = ([title] + genres).lazy.compactMap(themeFonts).first ?? (isVivid ? vivid : calm)
        return fonts[Int(stableHash(id) % UInt64(fonts.count))]
    }

    private static func themeFonts(in text: String) -> [TitleFont]? {
        let words = " " + text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ") + " "
        return themes.first { $0.words.contains { words.contains(" \($0) ") } }?.fonts
    }

    /// FNV-1a. Swift's own hash changes at every launch.
    private static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
