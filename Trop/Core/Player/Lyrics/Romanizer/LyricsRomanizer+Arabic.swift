//
//  LyricsRomanizer+Arabic.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Arabic → Latin.
/// Pointed text uses harakat: fatha/damma/kasra, tanwin, shadda doubling,
/// sun/moon letters, ta marbuta word-final "a".
/// Unpointed lyrics get inferred vowels from matres (ا = a, medial و = u,
/// non-initial ي = i) plus an epenthetic "a" between consonants, because
/// consonant-only output is unreadable (مرحبا → marahaba, not mrhba).
extension LyricsRomanizer {
    static func romanizeArabic(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var phonemes: [Phoneme] = []
        var startsWord: [Bool] = []
        var pendingWordStart = true
        var hasAnyPoints = false
        var i = 0
        /// The previous letter carried tanwin — a following bare alif is just
        /// its seat (شُكْرًا → "shukran", not "shukrana").
        var previousHadTanwin = false

        while i < scalars.count {
            let value = scalars[i].value

            guard isArabicBase(value) else {
                if !isArabicPoint(value) { pendingWordStart = true }
                previousHadTanwin = false
                i += 1
                continue
            }

            let points = arabicPoints(scalars, from: i + 1)
            if points.end > i + 1 { hasAnyPoints = true }

            if isSilentArabicMater(value, points, afterTanwin: previousHadTanwin, previous: phonemes.last?.text) {
                previousHadTanwin = false
                i = points.end
                continue
            }
            if isAssimilatedArticleLam(scalars, i, points, hasAnyPoints: hasAnyPoints) {
                i = points.end
                continue
            }

            let letter = arabicLetter(scalars, i, points)
            phonemes.append(arabicPhoneme(letter.sound, haraka: letter.haraka, shadda: points.shadda))
            startsWord.append(pendingWordStart)
            pendingWordStart = false

            previousHadTanwin = arabicTanwin.contains(letter.haraka ?? "")
            i = points.end
        }

        let finalPhonemes = hasAnyPoints
            ? phonemes
            : insertEpenthetic(in: phonemes, vowel: "a", startsWord: startsWord)
        return finalPhonemes.map(\.text).joined()
    }

    /// The points attached to a base letter.
    private struct ArabicPoints {
        /// Index of the first scalar after the points.
        var end: Int
        var haraka: String?
        var shadda = false
    }

    private static let arabicHarakat: [UInt32: String] = [
        0x064B: "an",                                 // fathatan
        0x064C: "un",                                 // dammatan
        0x064D: "in",                                 // kasratan
        0x064E: "a",                                  // fatha
        0x064F: "u",                                  // damma
        0x0650: "i",                                  // kasra
        0x0670: "a"                                   // superscript alef
    ]

    private static let arabicTanwin: Set<String> = ["an", "un", "in"]

    private static func arabicPoints(_ scalars: [Unicode.Scalar], from start: Int) -> ArabicPoints {
        var points = ArabicPoints(end: start)
        while points.end < scalars.count, isArabicPoint(scalars[points.end].value) {
            let value = scalars[points.end].value
            if value == 0x0651 { points.shadda = true }  // shadda
            // Sukun and other points leave the haraka unchanged.
            points.haraka = arabicHarakat[value] ?? points.haraka
            points.end += 1
        }
        return points
    }

    /// Bare waw / yāʾ and the vowel they prolong.
    private static let arabicLengtheningMatres: [UInt32: String] = [0x0648: "u", 0x064A: "i"]

    /// Letters that add no sound of their own.
    private static func isSilentArabicMater(
        _ value: UInt32,
        _ points: ArabicPoints,
        afterTanwin: Bool,
        previous: String?
    ) -> Bool {
        guard points.haraka == nil else { return false }
        // Bare alif right after a tanwin only seats the mark.
        if value == 0x0627 && afterTanwin { return true }
        // Silent lengthening matres: bare waw after a "u" phoneme and
        // bare yāʾ after an "i" phoneme just prolong the vowel.
        guard !points.shadda, let vowel = arabicLengtheningMatres[value] else { return false }
        return previous?.hasSuffix(vowel) == true
    }

    /// Sun-letter assimilation: the article's lām is silent before
    /// a sun letter (الشمس → ash-shams). Pointed text demands a
    /// shadda on the sun letter; unpointed lyrics accept an
    /// alif+lām prefix as proof of the article.
    private static func isAssimilatedArticleLam(
        _ scalars: [Unicode.Scalar],
        _ i: Int,
        _ points: ArabicPoints,
        hasAnyPoints: Bool
    ) -> Bool {
        let j = points.end
        guard scalars[i].value == 0x0644, points.haraka == nil, !points.shadda,
              j < scalars.count, isArabicBase(scalars[j].value),
              isSunLetter(scalars[j].value) else { return false }
        let pointedAssimilation = nextHasShadda(scalars, j)
        let articlePrefix = i > 0
            && scalars[i - 1].value == 0x0627
            && isFirstBase(scalars, i - 1)
        return pointedAssimilation || (!hasAnyPoints && articlePrefix)
    }

    /// Unpointed و / ي: consonant word-initially, vowel elsewhere.
    private static let arabicPositionalMatres: [UInt32: (initial: String, medial: String)] = [
        0x0648: ("w", "u"),
        0x064A: ("y", "i")
    ]

    /// The letter's sound and the vowel it carries.
    private static func arabicLetter(
        _ scalars: [Unicode.Scalar],
        _ i: Int,
        _ points: ArabicPoints
    ) -> (sound: String, haraka: String?) {
        let value = scalars[i].value
        var sound = arabicSound(value)
        var haraka = points.haraka

        // Word-final ta marbuta sounds "a"; alif carries a lengthening.
        if value == 0x0629 { sound = taMarbutaSound(scalars, after: points.end) }
        if value == 0x0622 { haraka = haraka ?? "" }    // already "aa"

        // Unpointed matres carry vowels: ا أ إ آ ى ٱ map to vowel strings
        // in arabicConsonants; و and ي inflect by position.
        if haraka == nil, !points.shadda, !arabicEndsVowel(sound),
           let forms = arabicPositionalMatres[value] {
            sound = isFirstBase(scalars, i) ? forms.initial : forms.medial
        }
        return (sound, haraka)
    }

    private static func taMarbutaSound(_ scalars: [Unicode.Scalar], after start: Int) -> String {
        var k = start
        while k < scalars.count, isArabicPoint(scalars[k].value) { k += 1 }
        return (k < scalars.count && (isArabicBase(scalars[k].value) || scalars[k].value == 0x0640)) ? "t" : "a"
    }

    /// Shadda doubles the consonant.
    private static func arabicPhoneme(_ sound: String, haraka: String?, shadda: Bool) -> Phoneme {
        let isVowel = haraka != nil || shadda || arabicEndsVowel(sound)
        let emitted = sound + (haraka ?? "")
        let doubled = shadda && !sound.isEmpty ? sound + emitted : emitted
        return (doubled, isVowel)
    }

    private static func arabicEndsVowel(_ sound: String) -> Bool {
        guard let last = sound.last else { return false }
        return "aeiou".contains(last)
    }

    /// Whether the base letter at `index` is the word's first — a preceding
    /// base would exist otherwise.
    private static func isFirstBase(_ scalars: [Unicode.Scalar], _ index: Int) -> Bool {
        guard index > 0 else { return true }
        var k = index - 1
        while k >= 0, isArabicPoint(scalars[k].value) { k -= 1 }
        return k < 0 || !isArabicBase(scalars[k].value)
    }

    private static func isArabicBase(_ value: UInt32) -> Bool {
        (0x0621...0x064A).contains(value) || value == 0x0671
    }

    private static func isArabicPoint(_ value: UInt32) -> Bool {
        (0x064B...0x065F).contains(value) || value == 0x0670
    }

    /// Whether the base letter at `baseIndex` carries a shadda.
    private static func nextHasShadda(_ scalars: [Unicode.Scalar], _ baseIndex: Int) -> Bool {
        var k = baseIndex + 1
        while k < scalars.count, isArabicPoint(scalars[k].value) {
            if scalars[k].value == 0x0651 { return true }
            k += 1
        }
        return false
    }

    /// The 14 sun letters assimilate the definite article's lām.
    private static func isSunLetter(_ value: UInt32) -> Bool {
        switch value {
        case 0x062A, 0x062B, 0x062F, 0x0630, 0x0631, 0x0632, 0x0633, 0x0634,
             0x0635, 0x0636, 0x0637, 0x0638, 0x0644, 0x0646:
            return true
        default:
            return false
        }
    }

        /// Letter sounds; matres and hamza carriers map to their vowel strings.
    private static let arabicSounds: [UInt32: String] = [
        0x0621: "'",                                  // ء
        0x0622: "aa",                                 // آ
        0x0623: "a",                                  // أ
        0x0624: "w",                                  // ؤ
        0x0625: "i",                                  // إ
        0x0626: "y",                                  // ئ
        0x0627: "a",                                  // ا
        0x0628: "b",
        0x0629: "h",                                  // ة
        0x062A: "t",
        0x062B: "th",
        0x062C: "j",
        0x062D: "h",                                  // ح
        0x062E: "kh",
        0x062F: "d",
        0x0630: "dh",
        0x0631: "r",
        0x0632: "z",
        0x0633: "s",
        0x0634: "sh",
        0x0635: "s",
        0x0636: "d",
        0x0637: "t",
        0x0638: "z",
        0x0639: "a",                                  // ع
        0x063A: "gh",
        0x0641: "f",
        0x0642: "q",
        0x0643: "k",
        0x0644: "l",
        0x0645: "m",
        0x0646: "n",
        0x0647: "h",
        0x0648: "w",
        0x0649: "a",
        0x064A: "y",
        0x0671: "a"                                   // ٮ alef wasla
    ]

    private static func arabicSound(_ value: UInt32) -> String {
        arabicSounds[value] ?? ""
    }
}
