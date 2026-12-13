//
//  LyricsRomanizer+Greek.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Greek → Latin (modern), with common digraphs and accented formms
extension LyricsRomanizer {
    static func romanizeGreek(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = ""
        var i = 0
        var atWordStart = true

        while i < scalars.count {
            let char = Character(scalars[i])
            let lower = char.lowercased()

            // Common digraphs first.
            if i + 1 < scalars.count,
               let latin = greekDigraph(lower + String(Character(scalars[i + 1])).lowercased(), atWordStart: atWordStart) {
                out += char.isUppercase ? greekUppercased(digraph: latin) : latin
                atWordStart = false
                i += 2
                continue
            }

            let mapped = greekMap[lower]
            if let mapped {
                out += char.isUppercase ? mapped.capitalized : mapped
            } else {
                out.append(char)
            }
            atWordStart = mapped == nil
            i += 1
        }
        return out
    }

    private static let greekDigraphs: [String: String] = [
        "ου": "ou", "αυ": "av", "ευ": "ev", "μπ": "b", "ντ": "d",
        // Double gamma is always the nasal [ŋɡ].
        "γγ": "ng",
        "γχ": "nch", "γξ": "nx"
    ]

    private static func greekDigraph(_ pair: String, atWordStart: Bool) -> String? {
        // Hard g word-initially, nasal cluster medially.
        if pair == "γκ" { return atWordStart ? "g" : "ng" }
        return greekDigraphs[pair]
    }

    /// ου is written all caps ("OU"); every other digraph is capitalized.
    private static func greekUppercased(digraph latin: String) -> String {
        latin == "ou" ? "OU" : latin.capitalized
    }

    private static let greekMap: [String: String] = [
        "α": "a", "β": "v", "γ": "g", "δ": "d", "ε": "e", "ζ": "z",
        "η": "i", "θ": "th", "ι": "i", "κ": "k", "λ": "l", "μ": "m",
        "ν": "n", "ξ": "x", "ο": "o", "π": "p", "ρ": "r", "σ": "s",
        "ς": "s", "τ": "t", "υ": "i", "φ": "f", "χ": "ch", "ψ": "ps",
        "ω": "o",
        // Accented / diaeresis forms
        "ά": "a", "έ": "e", "ή": "i", "ί": "i", "ό": "o", "ύ": "i",
        "ώ": "o", "ϊ": "i", "ϋ": "i", "ΐ": "i", "ΰ": "i"
    ]
}
