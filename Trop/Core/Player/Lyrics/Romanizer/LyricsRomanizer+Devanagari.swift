//
//  LyricsRomanizer+Devanagari.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Devanagari → Latin (Hindi / Marathi / Nepali): matras, virama conjuncts
/// nukta variants, inherent-"a" with word-final deletion
extension LyricsRomanizer {
    static func romanizeDevanagari(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = ""
        var i = 0

        while i < scalars.count {
            let value = scalars[i].value

            if isDevanagariConsonant(value) {
                let syllable = devanagariSyllable(scalars, at: i)
                out += syllable.text
                i = syllable.end
                continue
            }

            if let vowel = devanagariIndependentVowels[value] {
                out += vowel
            } else {
                out.unicodeScalars.append(scalars[i])
            }
            i += 1
        }
        return out
    }

    /// The consonant at `start` with its signs and any trailing anusvara/visarga, and the
    /// index of the first scalar after them.
    private static func devanagariSyllable(_ scalars: [Unicode.Scalar], at start: Int) -> (text: String, end: Int) {
        let signs = devanagariSigns(scalars, from: start + 1)
        var end = signs.end
        var text = devanagariConsonant(scalars[start].value, hasNukta: signs.hasNukta)
        text += devanagariVowel(signs, before: end < scalars.count ? scalars[end].value : nil)
        // Trailing anusvara/visarga after the vowel.
        while end < scalars.count, (0x0900...0x0903).contains(scalars[end].value) {
            text += scalars[end].value == 0x0903 ? "h" : "n"
            end += 1
        }
        return (text, end)
    }

    /// The signs attached to a consonant: nukta, virama, first matra.
    private struct DevanagariSigns {
        /// Index of the first scalar after the signs.
        var end: Int
        var hasNukta = false
        var hasVirama = false
        var matra: String?
    }

    private static func devanagariSigns(_ scalars: [Unicode.Scalar], from start: Int) -> DevanagariSigns {
        var signs = DevanagariSigns(end: start)
        while signs.end < scalars.count, isDevanagariSign(scalars[signs.end].value) {
            let point = scalars[signs.end].value
            if point == 0x093C {
                signs.hasNukta = true
            } else if point == 0x094D {
                signs.hasVirama = true
                signs.end += 1
                break
            } else if let m = devanagariMatraVowels[point], signs.matra == nil {
                signs.matra = m
            } else if point == 0x0901 || point == 0x0902 || point == 0x0900 {
                break
            }
            signs.end += 1
        }
        return signs
    }

    /// The vowel sounded after a consonant; `next` is the scalar after its signs.
    private static func devanagariVowel(_ signs: DevanagariSigns, before next: UInt32?) -> String {
        // Conjunct: no inherent vowel.
        if signs.hasVirama { return "" }
        if let matra = signs.matra { return matra }
        // Inherent "a", dropped word-finally.
        guard let next, isDevanagariLetterish(next) else { return "" }
        return "a"
    }

    private static func isDevanagariLetterish(_ value: UInt32) -> Bool {
        isDevanagariConsonant(value)
            || devanagariIndependentVowels[value] != nil
            || (0x0900...0x094D).contains(value)
    }

    private static func isDevanagariConsonant(_ value: UInt32) -> Bool {
        (0x0915...0x0939).contains(value)
    }

    private static let devanagariConsonants: [UInt32: String] = [
        0x0915: "k", 0x0916: "kh", 0x0917: "g", 0x0918: "gh", 0x0919: "ng",
        0x091A: "ch", 0x091B: "chh", 0x091C: "j", 0x091D: "jh", 0x091E: "ny",
        0x091F: "t", 0x0920: "th", 0x0921: "d", 0x0922: "dh", 0x0923: "n",
        0x0924: "t", 0x0925: "th", 0x0926: "d", 0x0927: "dh", 0x0928: "n",
        0x092A: "p", 0x092B: "ph", 0x092C: "b", 0x092D: "bh", 0x092E: "m",
        0x092F: "y", 0x0930: "r", 0x0932: "l", 0x0933: "l", 0x0935: "v",
        0x0936: "sh", 0x0937: "sh", 0x0938: "s", 0x0939: "h"
    ]

    /// Nukta variants (क़ ज़ ड़ फ़ …).
    private static let devanagariNuktaOverrides: [UInt32: String] = [
        0x0915: "q",
        0x091C: "z",
        0x0921: "r",
        0x092B: "f"
    ]

    private static func devanagariConsonant(_ value: UInt32, hasNukta: Bool) -> String {
        if hasNukta, let overridden = devanagariNuktaOverrides[value] {
            return overridden
        }
        return devanagariConsonants[value] ?? ""
    }

    private static let devanagariMatraVowels: [UInt32: String] = [
        0x093E: "aa", 0x093F: "i", 0x0940: "ii", 0x0941: "u", 0x0942: "uu",
        0x0943: "ri", 0x0944: "rii", 0x0945: "e", 0x0946: "e", 0x0947: "e",
        0x0948: "ai", 0x0949: "o", 0x094A: "o", 0x094B: "au", 0x094C: "au"
    ]

    private static let devanagariIndependentVowels: [UInt32: String] = [
        0x0905: "a", 0x0906: "aa", 0x0907: "i", 0x0908: "ii", 0x0909: "u",
        0x090A: "uu", 0x090B: "ri", 0x090C: "lri", 0x090D: "e", 0x090F: "e",
        0x090E: "ai", 0x0910: "ai", 0x0911: "o", 0x0912: "o", 0x0913: "au",
        0x0914: "au"
    ]

    private static func isDevanagariSign(_ value: UInt32) -> Bool {
        // Independent vowels terminate a consonant's point run — they are
        // syllables of their own, never attachments.
        guard !(0x0904...0x0914).contains(value) else { return false }
        return (0x0900...0x094D).contains(value) && !isDevanagariConsonant(value)
    }
}
