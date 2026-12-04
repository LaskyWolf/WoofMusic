//
//  LyricsRomanizer+Armenian.swift
//  Trop
//
//  Created by 686udjie on 24/08/2026.
//

import Foundation

/// Armenian → Latin, with word-initial ye-/vo- rules and the ու→u digraph
extension LyricsRomanizer {
    static func romanizeArmenian(_ text: String) -> String {
        let chars = Array(text.lowercased())
        var out = ""
        var atWordStart = true

        for (index, char) in chars.enumerated() {
            let key = String(char)
            guard let mapped = armenianMap[key] else {
                out.append(char)
                atWordStart = true
                continue
            }
            let next = index + 1 < chars.count ? chars[index + 1] : nil
            out += armenianLetter(key, mapped: mapped, next: next, atWordStart: atWordStart, after: out)
            atWordStart = false
        }
        return out
    }

    private static func armenianLetter(
        _ key: String,
        mapped: String,
        next: Character?,
        atWordStart: Bool,
        after out: String
    ) -> String {
        // ե and ո take ye-/vo- only at the start of a word;
        // ու is the digraph "u".
        if key == "ո", next == "ւ" { return atWordStart ? "vo" : "o" }
        if key == "ւ", out.hasSuffix("o") { return "u" }
        if key == "ե", atWordStart { return "ye" }
        return mapped
    }

    private static let armenianMap: [String: String] = [
        "ա": "a", "բ": "b", "գ": "g", "դ": "d", "ե": "e", "զ": "z",
        "է": "e", "ը": "y", "թ": "t", "ժ": "zh", "ի": "i", "լ": "l",
        "խ": "kh", "ծ": "ts", "կ": "k", "հ": "h", "ձ": "dz", "ղ": "gh",
        "ճ": "ch", "մ": "m", "յ": "y", "ն": "n", "շ": "sh", "ո": "o",
        "չ": "ch", "պ": "p", "ջ": "j", "ռ": "r", "ս": "s", "վ": "v",
        "տ": "t", "ր": "r", "ց": "ts", "ւ": "w", "փ": "p", "ք": "q",
        "օ": "o", "ֆ": "f", "և": "ev"
    ]
}
