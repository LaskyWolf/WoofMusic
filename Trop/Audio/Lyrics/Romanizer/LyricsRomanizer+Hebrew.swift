//
//  LyricsRomanizer+Hebrew.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Hebrew → Latin.
/// Pointed words (with niqqud) go through the nikud-aware engine below.
/// Unpointed modern Hebrew — most lyrics — goes through a phonetic engine:
/// a common-words dictionary plus ktiv-male letter rules (ו → o/u, י → i,
/// final ה → a, positional ב/כ/פ, ע/א as vowel markers), because accurate
/// consonant-only transliteration is unreadable.
extension LyricsRomanizer {
    static func romanizeHebrew(_ text: String) -> String {
        // Split into words and separators; route each word individually.
        var out = ""
        var word = ""
        func flushWord() {
            guard !word.isEmpty else { return }
            out += word.unicodeScalars.contains(where: { isHebrewPoint($0.value) })
                ? romanizePointedHebrew(word)
                : romanizeUnpointedHebrewWord(word)
            word = ""
        }

        for scalar in text.unicodeScalars {
            if isHebrewBase(scalar.value) || isHebrewPoint(scalar.value) {
                word.unicodeScalars.append(scalar)
            } else {
                flushWord()
                out.unicodeScalars.append(scalar)
            }
        }
        flushWord()
        return out
    }

    // MARK: - Unpointed (modern) Hebrew

    /// Common lyric words — full-vowel transliterations the letter rules
    /// can't infer.
    private static let hebrewWordOverrides: [String: String] = [
        "אני": "ani", "את": "at", "אתה": "ata", "אנחנו": "anachnu",
        "הוא": "hu", "היא": "hi", "הם": "hem", "הנה": "hine",
        "יש": "yesh", "אין": "ein", "ישלי": "yesh li",
        "כן": "ken", "לא": "lo", "אולי": "ulai", "רק": "rak",
        "אז": "az", "עכשיו": "achshav", "עוד": "od", "כבר": "kvar",
        "מה": "ma", "למה": "lama", "כמה": "kama", "מי": "mi",
        "גם": "gam", "אבל": "aval", "שלך": "shelacha", "שלי": "sheli",
        "שלנו": "shelanu", "לך": "lecha", "איתך": "itach",
        "אותי": "oti", "אותך": "otacha", "אותו": "oto", "אותה": "ota",
        "לי": "li", "לנו": "lanu", "בשבילך": "bishvilecha",
        "אהבה": "ahava", "אוהב": "ohev", "אוהבת": "ohevet",
        "שלום": "shalom", "חיים": "chayim", "החיים": "hachayim",
        "לב": "lev", "ליבי": "libi", "הלב": "halev",
        "לילה": "laila", "יום": "yom", "בוקר": "boker", "ערב": "erev",
        "טוב": "tov", "אמת": "emet", "שקר": "sheker",
        "חלום": "chalom", "חלמתי": "chalamti", "דמעות": "dmaot",
        "ודמעת": "udmaot", "שילמתי": "shilamti", "מחכתי": "mechaketi",
        "מחכת": "mechaka", "מחכות": "mechakot", "מחכה": "mechaka",
        "רוצה": "rotze", "ללכת": "lalechet", "ביחד": "beyachad",
        "ושוב": "veshuv", "שוב": "shuv", "פשוט": "pashut",
        "הלך": "halach", "מזמן": "mizman", "אמר": "amar",
        "תן": "ten", "סליחה": "slicha", "בבקשה": "bevakasha",
        "תודה": "toda", "ולפעמים": "ulifamim", "לפעמים": "lifamim",
        "בינינו": "beineinu", "שנאה": "sina", "הוספתי": "hosafati",
        "להודות": "lehodot", "מנגן": "menagen", "על": "al",
        "משוחרר": "meshucharar", "החרדות": "hachardot",
        "נשברה": "nishbera", "חושב": "choshev", "יודע": "yodea",
        "בוכה": "boche", "שיר": "shir", "לבד": "levad",
        "בלבד": "bilvad", "איתי": "iti", "כאב": "ke'ev"
    ]

    private static func romanizeUnpointedHebrewWord(_ word: String) -> String {
        let scalars = Array(word.unicodeScalars.filter { isHebrewBase($0.value) })
        guard !scalars.isEmpty else { return word }
        let bare = String(String.UnicodeScalarView(scalars))
        if let hit = hebrewWordOverrides[bare] { return hit }

        let values = scalars.map(\.value)
        var phonemes: [Phoneme] = []
        var i = 0
        while i < values.count {
            let letter = unpointedHebrewLetter(values, at: i)
            if let phoneme = letter.phoneme { phonemes.append(phoneme) }
            i += letter.length
        }

        // Epenthetic "e" between adjacent consonants keeps ktiv-chaser
        // words readable (משחר → meshecher, מזמן → mezemen).
        phonemes = insertEpenthetic(in: phonemes, vowel: "e")

        return phonemes.map(\.text).joined()
    }

    /// The phoneme for one unpointed letter (nil when silent) and how many
    /// letters it consumes.
    private typealias UnpointedLetter = (phoneme: Phoneme?, length: Int)

    private static func unpointedHebrewLetter(_ values: [UInt32], at i: Int) -> UnpointedLetter {
        let atStart = i == 0
        let next = i + 1 < values.count ? values[i + 1] : 0
        let isLast = i == values.count - 1
        switch values[i] {
        case 0x05D0:
            return unpointedAlef(atStart: atStart, next: next)
        case 0x05D4:
            return unpointedHe(atStart: atStart, next: next, isLast: isLast)
        case 0x05D5:
            let previous = i > 0 ? values[i - 1] : 0
            return (unpointedVav(atStart: atStart, previous: previous, isLast: isLast), 1)
        default:
            return (unpointedLetter(values[i], atStart: atStart, next: next), 1)
        }
    }

    /// א — vowel marker in ktiv male.
    private static func unpointedAlef(atStart: Bool, next: UInt32) -> UnpointedLetter {
        if atStart, next == 0x05D5 { return (("o", true), 2) }
        if atStart, next == 0x05D9 { return (("ei", true), 1) }
        return (("a", true), 1)
    }

    /// ה — "ha" word-initially, "a" word-finally.
    private static func unpointedHe(atStart: Bool, next: UInt32, isLast: Bool) -> UnpointedLetter {
        if atStart, next == 0x05D5 { return (("ho", true), 2) }
        if atStart, next == 0x05D9 { return (("hi", true), 2) }
        if atStart { return (("ha", true), 1) }
        return (isLast ? ("a", true) : ("h", false), 1)
    }

    /// ו — "ve" word-initially, consonant when doubled, else o/u.
    private static func unpointedVav(atStart: Bool, previous: UInt32, isLast: Bool) -> Phoneme {
        if atStart { return ("ve", true) }
        if previous == 0x05D5 { return ("v", false) }
        return isLast ? ("u", true) : ("o", true)
    }

    private static func unpointedLetter(_ value: UInt32, atStart: Bool, next: UInt32) -> Phoneme? {
        // ע — silent glottal, usually a vowel marker; word-initially
        // before י, the י carries the vowel.
        if value == 0x05E2 { return atStart && next == 0x05D9 ? nil : ("a", true) }
        if let forms = unpointedPositional[value] { return atStart ? forms.initial : forms.medial }
        return (unpointedSimple[value] ?? UnicodeScalar(value).map(String.init) ?? "", false)
    }

    /// Letters read differently word-initially and elsewhere.
    private static let unpointedPositional: [UInt32: (initial: Phoneme, medial: Phoneme)] = [
        0x05D9: (("y", false), ("i", true)),        // י
        0x05D1: (("b", false), ("v", false)),       // ב
        0x05DB: (("k", false), ("ch", false)),      // כ
        0x05DA: (("ech", true), ("ech", true)),     // ך — לך → lech
        0x05E4: (("p", false), ("f", false))        // פ
    ]

    /// Context-free one-letter sounds for the unpointed fallback rules.
    /// Letters whose reading depends on context (ב כ ך פ ו י ע א ה)
    /// are handled above.
    private static let unpointedSimple: [UInt32: String] = [
        0x05D2: "g", 0x05D3: "d", 0x05D6: "z", 0x05D7: "ch", 0x05D8: "t",
        0x05DC: "l", 0x05DE: "m", 0x05DD: "m", 0x05E0: "n", 0x05DF: "n",
        0x05E1: "s", 0x05E6: "ts", 0x05E5: "ts", 0x05E7: "k", 0x05E8: "r",
        0x05E9: "sh", 0x05EA: "t", 0x05E3: "f"
    ]

    // MARK: - Pointed (nikud) Hebrew

    static func romanizePointedHebrew(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = ""
        var i = 0
        var atWordStart = true
        var previousHadSheva = false
        /// Previous letter carried a long vowel — a sheva after it is vocal.
        var previousVowelLong = false
        var previousNikud: UInt32?

        while i < scalars.count {
            let value = scalars[i].value

            guard isHebrewBase(value) else {
                out.unicodeScalars.append(scalars[i])
                atWordStart = true
                previousVowelLong = false
                i += 1
                continue
            }

            let points = hebrewPoints(scalars, from: i + 1)
            let context = NikudContext(
                atWordStart: atWordStart,
                previousHadSheva: previousHadSheva,
                previousVowelLong: previousVowelLong,
                hasDagesh: points.hasDagesh,
                isBegadkefat: isHebrewBegadkefat(value),
                nextBaseIndex: points.end,
                scalars: scalars
            )
            let vowel = hebrewVowel(for: points.nikud, context: context)

            if let mater = pointedMaleLetter(value, points, vowel: vowel.sound, atWordStart: atWordStart, after: out) {
                out += mater
                previousVowelLong = true // shuruk and hiriq male are long
            } else {
                out += pointedHebrewSyllable(value, points, vowel: vowel.sound, previousNikud: previousNikud, after: out, scalars)
                // Long vowels keep a following sheva vocal: tsere, holam, and
                // qamats gadol (qatan — before a sheva-letter — is short).
                previousVowelLong = vowel.isLong
            }
            previousHadSheva = points.nikud == 0x05B0
            previousNikud = points.nikud
            atWordStart = false
            i = points.end
        }
        return out
    }

    /// The points attached to a base letter.
    private struct HebrewPoints {
        /// Index of the first scalar after the points.
        var end: Int
        var hasDagesh = false
        var sinDot = false
        var nikud: UInt32?
    }

    private static func hebrewPoints(_ scalars: [Unicode.Scalar], from start: Int) -> HebrewPoints {
        var points = HebrewPoints(end: start)
        while points.end < scalars.count, isHebrewPoint(scalars[points.end].value) {
            switch scalars[points.end].value {
            case 0x05BC: points.hasDagesh = true                    // dagesh
            case 0x05C2: points.sinDot = true                       // sin dot
            case 0x05B0...0x05BB: points.nikud = scalars[points.end].value
            default: break                                          // cantillation etc.
            }
            points.end += 1
        }
        return points
    }

    /// ו (shuruk / holam male / consonant vav) and hiriq-male יִ, which
    /// carry a long vowel; nil for every other letter.
    private static func pointedMaleLetter(
        _ value: UInt32,
        _ points: HebrewPoints,
        vowel: String,
        atWordStart: Bool,
        after out: String
    ) -> String? {
        // יִ — hiriq male; word-initially the yod is a consonant ("yi").
        if value == 0x05D9, points.nikud == 0x05B4 { return atWordStart ? "yi" : "i" }
        guard value == 0x05D5 else { return nil }
        if points.hasDagesh { return "u" }
        if points.nikud == 0x05B9 { return "o" }
        // Bare vav prolongs an o/u vowel — silent mater.
        if points.nikud == nil, endsWithVowel(out, "ou") { return "" }
        return "v" + vowel
    }

    /// Consonant + vowel for every letter except ו and hiriq-male יִ.
    private static func pointedHebrewSyllable(
        _ value: UInt32,
        _ points: HebrewPoints,
        vowel: String,
        previousNikud: UInt32?,
        after out: String,
        _ scalars: [Unicode.Scalar]
    ) -> String {
        // Silent glottals: alef/`ayin carry vowels but no sound of their
        // own in casual romanization — EXCEPT hataf-vowel alef/`ayin
        // right after another vowel keeps its break audible
        // (הַאֲזִין → ha'azin).
        if value == 0x05D0 || value == 0x05E2 {
            return hebrewGlottalBreak(points.nikud, vowel: vowel, after: out) + vowel
        }
        // Word-final ה is silent.
        if value == 0x05D4, isHebrewWordEnd(scalars, from: points.end) { return vowel }
        // Bare matres: silent yod after "i", male "i" after tsere/segol.
        if value == 0x05D9, points.nikud == nil, let mater = bareHebrewYod(previousNikud: previousNikud, after: out) {
            return mater
        }
        return hebrewConsonant(value, hasDagesh: points.hasDagesh, sinDot: points.sinDot) + vowel
    }

    private static func endsWithVowel(_ string: String, _ set: String) -> Bool {
        guard let last = string.last else { return false }
        return set.contains(last)
    }

    /// Hataf-vowel alef/`ayin after a vowel keeps its glottal break.
    private static func hebrewGlottalBreak(_ nikud: UInt32?, vowel: String, after out: String) -> String {
        let isHataf = nikud == 0x05B1 || nikud == 0x05B2 || nikud == 0x05B3
        return isHataf && !vowel.isEmpty && endsWithVowel(out, "aeiou") ? "'" : ""
    }

    /// Whether no base letter follows the points ending at `start`.
    private static func isHebrewWordEnd(_ scalars: [Unicode.Scalar], from start: Int) -> Bool {
        var k = start
        while k < scalars.count, isHebrewPoint(scalars[k].value) { k += 1 }
        return k >= scalars.count || !isHebrewBase(scalars[k].value)
    }

    /// Bare yod: silent after "i", male "i" after tsere/segol; nil when it
    /// is a plain consonant.
    private static func bareHebrewYod(previousNikud: UInt32?, after out: String) -> String? {
        if endsWithVowel(out, "i") { return "" }
        if previousNikud == 0x05B5 || previousNikud == 0x05B6 { return "i" }
        return nil
    }

    /// Letter state for niqqud resolution.
    private struct NikudContext {
        let atWordStart: Bool
        let previousHadSheva: Bool
        let previousVowelLong: Bool
        let hasDagesh: Bool
        let isBegadkefat: Bool
        let nextBaseIndex: Int
        let scalars: [Unicode.Scalar]
    }

    /// Resolves the niqqud point into its vowel sound + whether it is long.
    private static func hebrewVowel(
        for nikud: UInt32?,
        context: NikudContext
    ) -> (sound: String, isLong: Bool) {
        guard let nikud else { return ("", false) }

        switch nikud {
        case 0x05B0:
            return isVocalSheva(context) ? ("e", false) : ("", false)
        case 0x05B8:
            // Qamats qatan (short "o") in closed unstressed syllables;
            // otherwise long "a".
            return nextBaseHasSheva(context.nextBaseIndex, context.scalars) ? ("o", false) : ("a", true)
        default:
            return hebrewVowels[nikud] ?? ("", false)
        }
    }

    /// Sheva na (vocal): word-initial, second of two consecutive
    /// shevas, or under a dagesh'd non-begadkefat letter. After long
    /// vowels it stays silent per modern Israeli usage.
    private static func isVocalSheva(_ context: NikudContext) -> Bool {
        context.atWordStart || context.previousHadSheva
            || (context.hasDagesh && !context.isBegadkefat)
    }

    private static let hebrewVowels: [UInt32: (sound: String, isLong: Bool)] = [
        0x05B3: ("o", false),                           // hataf qamats
        0x05B1: ("e", false),                           // hataf segol
        0x05B2: ("a", false),                           // hataf patah
        0x05B4: ("i", false),                           // hiriq (short unless male)
        0x05B5: ("e", true),                            // tsere
        0x05B6: ("e", false),                           // segol
        0x05B7: ("a", false),                           // patah
        0x05B9: ("o", true),                            // holam
        0x05BB: ("u", false)                            // qubuts
    ]

    /// Whether the next base letter carries a sheva (for the qamats-qatan rule).
    private static func nextBaseHasSheva(_ index: Int, _ scalars: [Unicode.Scalar]) -> Bool {
        var k = index
        // Skip to the next base letter first.
        while k < scalars.count, !isHebrewBase(scalars[k].value) { k += 1 }
        guard k < scalars.count else { return false }
        // Then inspect its attached points.
        k += 1
        while k < scalars.count, isHebrewPoint(scalars[k].value) {
            if scalars[k].value == 0x05B0 { return true }
            k += 1
        }
        return false
    }

    private static func isHebrewBase(_ value: UInt32) -> Bool {
        (0x05D0...0x05EA).contains(value)
    }

    /// בגדכפת letters whose dagesh is lene (pronunciation only).
    private static func isHebrewBegadkefat(_ value: UInt32) -> Bool {
        switch value {
        case 0x05D1, 0x05D2, 0x05D3, 0x05DB, 0x05DA, 0x05E4, 0x05E3, 0x05EA:
            return true
        default:
            return false
        }
    }

    /// Niqqud, dagesh, shin/sin dots and cantillation marks.
    private static func isHebrewPoint(_ value: UInt32) -> Bool {
        guard (0x0591...0x05C7).contains(value) else { return false }
        return value != 0x05BE && value != 0x05C0 && value != 0x05C3 && value != 0x05C6
    }

    private static func hebrewConsonant(_ value: UInt32, hasDagesh: Bool, sinDot: Bool) -> String {
        if value == 0x05E9 { return sinDot ? "s" : "sh" }     // ש
        if hasDagesh, let hard = hebrewDageshConsonants[value] { return hard }
        return hebrewConsonants[value] ?? ""
    }

    /// ב כ פ with dagesh.
    private static let hebrewDageshConsonants: [UInt32: String] = [
        0x05D1: "b",                                    // ב
        0x05DB: "k",                                    // כ
        0x05E4: "p"                                     // פ
    ]

    private static let hebrewConsonants: [UInt32: String] = [
        0x05D0: "'",                                    // א
        0x05D1: "v",                                    // ב
        0x05D2: "g",                                    // ג
        0x05D3: "d",                                    // ד
        0x05D4: "h",                                    // ה
        0x05D5: "v",                                    // ו
        0x05D6: "z",                                    // ז
        0x05D7: "ch",                                   // ח
        0x05D8: "t",                                    // ט
        0x05D9: "y",                                    // י
        0x05DA: "ch",                                   // ך
        0x05DB: "ch",                                   // כ
        0x05DC: "l",                                    // ל
        0x05DE: "m",                                    // מ
        0x05DD: "m",                                    // ם
        0x05E0: "n",                                    // נ
        0x05DF: "n",                                    // ן
        0x05E1: "s",                                    // ס
        0x05E2: "'",                                    // ע
        0x05E3: "f",                                    // ף
        0x05E4: "f",                                    // פ
        0x05E6: "ts",                                   // צ
        0x05E5: "ts",                                   // ץ
        0x05E7: "k",                                    // ק
        0x05E8: "r",                                    // ר
        0x05EA: "t"                                     // ת
    ]
}
