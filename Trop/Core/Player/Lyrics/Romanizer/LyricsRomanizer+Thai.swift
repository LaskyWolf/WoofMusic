//
//  LyricsRomanizer+Thai.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Thai → Latin, RTGS-style with syllable-aware parsing: implicit vowels,
/// initial vs final consonant forms, consonant clusters (คร ปล …), preposed
/// vowels and compounds (เ-า, เ-ีย, โ-ะ), carrier อ, and the silencing ์.
extension LyricsRomanizer {
    static func romanizeThai(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = ""
        var lastConsonantRange: Range<String.Index>?
        var i = 0
        /// Previous syllable ended on an open vowel sound, so a following
        /// vowel-less consonant closes it instead of starting a new one.
        var openVowelPending = false

        while i < scalars.count {
            let value = scalars[i].value

            // Tone marks and diacritics carry no sound; ๆ repeats the
            // previous word and is skipped.
            if isThaiSkippable(value) || value == 0x0E4F {
                i += 1
                continue
            }
            // ์ removes the preceding consonant.
            if value == 0x0E4C {
                if let range = lastConsonantRange { out.removeSubrange(range) }
                lastConsonantRange = nil
                openVowelPending = false
                i += 1
                continue
            }

            guard let (syllable, tracked) = thaiSyllable(scalars, at: i, openVowelPending: openVowelPending) else {
                out.unicodeScalars.append(scalars[i])
                lastConsonantRange = nil
                openVowelPending = false
                i += 1
                continue
            }
            let start = out.endIndex
            out += syllable.text
            lastConsonantRange = tracked ? start..<out.endIndex : nil
            openVowelPending = syllable.endsOpen
            i = syllable.next
        }
        return out
    }

    /// Romanized syllable text, index after it, and whether it ends on an
    /// open vowel.
    private typealias ThaiSyllable = (text: String, next: Int, endsOpen: Bool)

    /// The syllable starting at `i`, and whether its text is a consonant
    /// that ์ may silence; nil for characters outside the Thai letters.
    private static func thaiSyllable(
        _ scalars: [Unicode.Scalar],
        at i: Int,
        openVowelPending: Bool
    ) -> (syllable: ThaiSyllable, tracked: Bool)? {
        let value = scalars[i].value
        // Standalone following vowel (after a finished syllable).
        if let v = thaiFollowingVowels[value] { return ((v, i + 1, true), false) }
        // Preposed vowels open their syllable: consonant first, then the
        // vowel sound (ไทย → thai, เขา → khao).
        if let base = thaiPreVowels[value] { return preposedSyllable(scalars, i: i + 1, base: base) }
        guard let initial = thaiInitials[value] else { return nil }
        return (thaiConsonantSyllable(scalars, at: i, initial: initial, openVowelPending: openVowelPending), true)
    }

    /// The syllable opened by the consonant at `i`.
    private static func thaiConsonantSyllable(
        _ scalars: [Unicode.Scalar],
        at i: Int,
        initial: String,
        openVowelPending: Bool
    ) -> ThaiSyllable {
        let (vowel, j) = thaiVowelSigns(scalars, from: i + 1)

        // Locate the next significant token after the vowel.
        var k = j
        while k < scalars.count, isThaiSkippable(scalars[k].value) { k += 1 }

        if scalars[i].value == 0x0E2D { // อ carries vowels silently
            // อ with its own vowel is silent; alone it reads "o".
            return (vowel.isEmpty ? "o" : vowel, j, true)
        }
        if !vowel.isEmpty {
            return thaiVowelledSyllable(scalars, initial: initial, vowel: vowel, end: j, nextIndex: k)
        }
        // No written vowel on this consonant.
        if k < scalars.count, thaiInitials[scalars[k].value] != nil {
            return thaiConsonantBeforeConsonant(
                scalars, at: i, initial: initial, nextIndex: k, openVowelPending: openVowelPending
            )
        }
        // Trailing bare consonant takes its final form (ไทย → thai).
        return (thaiFinals[scalars[i].value] ?? initial, j, false)
    }

    /// Collects the vowel signs after a consonant, skipping tone marks.
    private static func thaiVowelSigns(_ scalars: [Unicode.Scalar], from start: Int) -> (vowel: String, end: Int) {
        var j = start
        var vowel = ""
        while j < scalars.count {
            let v = scalars[j].value
            if isThaiSkippable(v) { j += 1; continue }
            guard let vv = thaiFollowingVowels[v] else { break }
            vowel += vv
            j += 1
        }
        return (vowel, j)
    }

    /// A consonant with a written vowel; `k` is the next significant token.
    private static func thaiVowelledSyllable(
        _ scalars: [Unicode.Scalar],
        initial: String,
        vowel: String,
        end j: Int,
        nextIndex k: Int
    ) -> ThaiSyllable {
        if k < scalars.count, thaiInitials[scalars[k].value] != nil, !consonantHasOwnVowel(scalars, k + 1) {
            // Explicit vowel + closing consonant (วัส → wat).
            return (initial + vowel + (thaiFinals[scalars[k].value] ?? ""), k + 1, false)
        }
        // Word-final long "i" reads "ee" (ดี → dee).
        let atEnd = k >= scalars.count || !isThaiLetterish(scalars[k].value)
        let rendered = (atEnd && vowel == "i") ? "ee" : vowel
        return (initial + rendered, j, true)
    }

    /// A vowel-less consonant followed by consonant `k`.
    private static func thaiConsonantBeforeConsonant(
        _ scalars: [Unicode.Scalar],
        at i: Int,
        initial: String,
        nextIndex k: Int,
        openVowelPending: Bool
    ) -> ThaiSyllable {
        let value = scalars[i].value
        let follow = scalars[k].value
        if openVowelPending {
            // Closes the previous open syllable (ขอบ → khop).
            return (thaiFinals[value] ?? "", i + 1, false)
        }
        if consonantHasOwnVowel(scalars, k + 1) {
            // Cluster lead: ครับ → kh-…
            if isThaiClusterLead(value, follow) { return (initial, k, false) }
            // Isolated leading syllable with implicit "a" (สวัสดี → sa-…).
            return (initial + "a", k, false)
        }
        // Consonant pair closing a word: implicit "o" between them
        // (ผม → phom, คน → khon). A carrier-อ second letter keeps
        // the syllable open so the next consonant closes it (ขอบ → khop).
        let secondIsCarrier = follow == 0x0E2D
        return (initial + "o" + (secondIsCarrier ? "" : (thaiFinals[follow] ?? "")), k + 1, secondIsCarrier)
    }

    /// Consonant + vowel for preposed-vowel syllables, folding
    /// compounds: เ-า → ao, เ-ีย → ia, เ-C-ย → oe, โ-ะ → o.
    private static func preposedSyllable(
        _ scalars: [Unicode.Scalar],
        i: Int,
        base: String
    ) -> (syllable: ThaiSyllable, tracked: Bool) {
        guard i < scalars.count, let initial = thaiInitials[scalars[i].value] else {
            return ((base, i, true), false)
        }

        let (extra, j) = thaiVowelSigns(scalars, from: i + 1)
        let tail = j < scalars.count ? scalars[j].value : nil
        let tailIsSaraA = tail == 0x0E30
        let tailIsYod = tail == 0x0E22

        if base == "e", extra == "aa" { // เ-C-า
            return ((initial + "ao", j + 1, false), true)
        }
        if base == "e", tailIsYod {
            return ((initial + (extra.contains("i") ? "ia" : "oe"), j + 1, false), true)
        }
        if base == "o", tailIsSaraA { // โ-C-ะ
            return ((initial + "o", j + 1, false), true)
        }
        if base == "ai", tailIsYod { // ไ/ใ-C-ย: yod already inside the diphthong
            return ((initial + "ai", j + 1, false), true)
        }
        return ((initial + base + extra, j, true), true)
    }

    private static func isThaiClusterLead(_ lead: UInt32, _ follow: UInt32) -> Bool {
        let leads: Set<UInt32> = [0x0E01, 0x0E02, 0x0E03, 0x0E04, 0x0E15, 0x0E17, 0x0E1B, 0x0E1C, 0x0E1E]
        let follows: Set<UInt32> = [0x0E23, 0x0E25, 0x0E27]
        return leads.contains(lead) && follows.contains(follow)
    }

    private static func isThaiLetterish(_ value: UInt32) -> Bool {
        thaiInitials[value] != nil || thaiFollowingVowels[value] != nil || isThaiSkippable(value)
    }

    private static func isThaiSkippable(_ value: UInt32) -> Bool {
        thaiSkippable.contains(value)
    }

    private static let thaiSkippable: Set<UInt32> = [0x0E48, 0x0E49, 0x0E4A, 0x0E4B, 0x0E47, 0x0E4D, 0x0E3A]

    /// Whether the consonant at `index` carries its own vowel (sign or
    /// preposed vowel opening its syllable).
    private static func consonantHasOwnVowel(_ scalars: [Unicode.Scalar], _ index: Int) -> Bool {
        var k = index
        while k < scalars.count, isThaiSkippable(scalars[k].value) { k += 1 }
        guard k < scalars.count else { return false }
        let value = scalars[k].value
        return thaiFollowingVowels[value] != nil || thaiPreVowels[value] != nil
    }

    private static let thaiFollowingVowels: [UInt32: String] = [
        0x0E30: "a", 0x0E32: "aa", 0x0E33: "am", 0x0E31: "a", 0x0E35: "i",
        0x0E36: "ue", 0x0E37: "ue", 0x0E38: "u", 0x0E39: "uu"
    ]

    private static let thaiPreVowels: [UInt32: String] = [
        0x0E40: "e", 0x0E41: "ae", 0x0E42: "o", 0x0E43: "ai", 0x0E44: "ai"
    ]

    private static let thaiInitials: [UInt32: String] = [
        0x0E01: "k", 0x0E02: "kh", 0x0E03: "kh", 0x0E04: "kh", 0x0E05: "ng",
        0x0E06: "ch", 0x0E07: "ch", 0x0E08: "ch", 0x0E09: "s", 0x0E0A: "ch",
        0x0E0B: "s", 0x0E0C: "t", 0x0E0D: "y", 0x0E0E: "d", 0x0E0F: "t",
        0x0E10: "th", 0x0E11: "th", 0x0E12: "th", 0x0E13: "n", 0x0E14: "d",
        0x0E15: "t", 0x0E16: "th", 0x0E17: "th", 0x0E18: "th", 0x0E19: "n",
        0x0E1A: "b", 0x0E1B: "p", 0x0E1C: "ph", 0x0E1D: "f", 0x0E1E: "ph",
        0x0E1F: "f", 0x0E20: "ph", 0x0E21: "m", 0x0E22: "y", 0x0E23: "r",
        0x0E25: "l", 0x0E26: "l", 0x0E27: "w", 0x0E28: "s", 0x0E29: "s",
        0x0E2A: "s", 0x0E2B: "h", 0x0E2D: "o", 0x0E2E: "h"
    ]

    private static let thaiFinals: [UInt32: String] = [
        0x0E01: "k", 0x0E02: "k", 0x0E03: "k", 0x0E04: "k", 0x0E05: "ng",
        0x0E06: "t", 0x0E07: "t", 0x0E08: "t", 0x0E09: "t", 0x0E0A: "t",
        0x0E0B: "t", 0x0E0C: "t", 0x0E0D: "i", 0x0E0E: "t", 0x0E0F: "t",
        0x0E10: "t", 0x0E11: "t", 0x0E12: "t", 0x0E13: "n", 0x0E14: "t",
        0x0E15: "t", 0x0E16: "t", 0x0E17: "t", 0x0E18: "t", 0x0E19: "n",
        0x0E1A: "p", 0x0E1B: "p", 0x0E1C: "t", 0x0E1D: "t", 0x0E1E: "p",
        0x0E1F: "t", 0x0E20: "p", 0x0E21: "m", 0x0E22: "i", 0x0E23: "n",
        0x0E25: "n", 0x0E26: "n", 0x0E27: "o", 0x0E28: "t", 0x0E29: "t",
        0x0E2A: "t", 0x0E2B: "", 0x0E2D: "", 0x0E2E: ""
    ]
}
