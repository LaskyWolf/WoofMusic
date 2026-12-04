//
//  SyncState.swift
//  Trop
//
//  Merges the synced settings, and encrypts everything that syncs. `docs/settings-sync.md` explains the rules.
//  `scripts/check_settings_sync.py` and `check_play_sync.py` run this file, so it can only use Foundation and CryptoKit.
//

import CryptoKit
import Foundation

/// A JSON value. Numbers are equal when their values are (6 and 6.0), and `true` is never 1.
enum SyncValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case text(String)
    case list([SyncValue])
    case object([String: SyncValue])

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let text = try? value.decode(String.self) {
            self = .text(text)
        } else if let list = try? value.decode([SyncValue].self) {
            self = .list(list)
        } else {
            self = .object(try value.decode([String: SyncValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let bool): try value.encode(bool)
        case .number(let number): try value.encode(number)
        case .text(let text): try value.encode(text)
        case .list(let list): try value.encode(list)
        case .object(let object): try value.encode(object)
        }
    }
}

/// A value and when it changed, in milliseconds since 1970.
struct SyncEntry: Codable, Equatable, Sendable {
    var v: SyncValue
    var t: Int
}

typealias SyncValues = [String: SyncValue]
typealias SyncEntries = [String: SyncEntry]

/// What this iPhone remembers between syncs with one code.
struct SyncState: Codable, Equatable, Sendable {
    static let autoMix = "settings.autoMixEnabled"
    static let crossfade = "settings.crossfadeEnabled"

    /// This iPhone's copy of the account's values. Nil until the first `capture`.
    private(set) var entries: SyncEntries?
    /// Each setting's value at the last `capture`. Only a setting that's different now was changed here.
    /// Comparing with `entries` instead would overwrite the values this app can't apply.
    private(set) var seen: SyncValues = [:]

    /// Records the settings changed here, and returns everything to sync.
    @discardableResult
    mutating func capture(_ settings: SyncValues, defaults: SyncValues, now: Int) -> SyncEntries {
        var local: SyncValues = [:]
        for (key, value) in settings {
            let before: SyncValue?
            if entries?[key] == nil {
                before = defaults[key]
            } else if let known = seen[key] {
                before = known
            } else {
                // Saved before this app had the setting: `finish` applies it.
                continue
            }
            if value != before { local[key] = value }
            seen[key] = value
        }
        let captured = Self.capture(local, into: entries, now: now)
        entries = captured
        return captured
    }

    /// Ends a sync. `changes` are the settings to change on this iPhone; save them before this state.
    /// `needsSync` is true when this iPhone has newer values than `merged`.
    mutating func finish(
        _ settings: SyncValues, defaults: SyncValues, merged: SyncEntries, now: Int, canApply: (String, SyncValue) -> Bool
    ) -> (changes: SyncValues, needsSync: Bool) {
        let before = capture(settings, defaults: defaults, now: now)
        let result = Self.merge(before, merged)
        var new = settings
        for (key, entry) in result where settings[key] != nil {
            if seen[key] == nil || before[key]?.v != entry.v, canApply(key, entry.v) { new[key] = entry.v }
        }
        seen = new
        entries = result
        if new[Self.autoMix] == .bool(true), new[Self.crossfade] == .bool(true) {
            let keepsCrossfade = (result[Self.crossfade]?.t ?? 0) > (result[Self.autoMix]?.t ?? 0)
            // `seen` still has both on, so this counts as a change made here.
            new[keepsCrossfade ? Self.autoMix : Self.crossfade] = .bool(false)
        }
        let needsSync = capture(new, defaults: defaults, now: now) != merged
        return (new.filter { $0.value != settings[$0.key] }, needsSync)
    }

    static func capture(_ local: SyncValues, into entries: SyncEntries?, now: Int) -> SyncEntries {
        var result = entries ?? [:]
        for (key, value) in local {
            if entries == nil {
                result[key] = SyncEntry(v: value, t: 0)
            } else if let old = result[key] {
                guard old.v != value else { continue }
                result[key] = SyncEntry(v: value, t: max(now, old.t == .max ? old.t : old.t + 1))
            } else {
                result[key] = SyncEntry(v: value, t: now)
            }
        }
        return result
    }

    /// For each key, the newer entry. When both are from the same time, it's `remote`.
    static func merge(_ entries: SyncEntries, _ remote: SyncEntries) -> SyncEntries {
        entries.merging(remote) { mine, theirs in mine.t > theirs.t ? mine : theirs }
    }
}

/// What's inside the encrypted data.
struct SyncContent: Codable {
    static let currentFormat = 1

    var format = SyncContent.currentFormat
    var values: SyncEntries
}

/// Encrypts what goes to Woof Cloud, the same way in every Woof app: woof-cloud's `scripts/sync-crypto.mjs` is the reference.
enum SyncBox {
    struct CannotOpen: Error {}

    /// The blob key is part of the seal, so a box copied to another key doesn't open.
    static func seal(_ data: Data, code: String, blobKey: String, nonce: AES.GCM.Nonce = AES.GCM.Nonce()) throws -> String {
        let box = try AES.GCM.seal(data, using: key(code), nonce: nonce, authenticating: Data(blobKey.utf8))
        // Nil only for a nonce that isn't 12 bytes.
        guard let combined = box.combined else { throw CannotOpen() }
        return combined.base64EncodedString()
    }

    static func open(_ box: String, code: String, blobKey: String) throws -> Data {
        guard let combined = Data(base64Encoded: box),
              let sealed = try? AES.GCM.SealedBox(combined: combined),
              let data = try? AES.GCM.open(sealed, using: key(code), authenticating: Data(blobKey.utf8))
        else { throw CannotOpen() }
        return data
    }

    /// Tells codes apart in saved files. It doesn't lead back to the code.
    static func name(of code: String) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data("woofmusic state v1".utf8), using: key(code))).base64EncodedString()
    }

    /// Names a Google account in the plays' blob keys, which aren't encrypted. It doesn't lead back to the account.
    static func accountName(_ id: String, code: String) -> String {
        let name = HMAC<SHA256>.authenticationCode(for: Data(id.lowercased().utf8), using: key(code, for: "woofmusic accounts v1"))
        return Data(name).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func key(_ code: String, for use: String = "aes-256-gcm v1") -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(code.filter { $0 != "-" }.utf8)),
            salt: Data("woof-cloud-sync".utf8),
            info: Data(use.utf8),
            outputByteCount: 32
        )
    }
}

enum SyncCode {
    private static let length = 16

    /// Woof Cloud's own clean-up: any spacing and case, and O, I and L read as 0, 1 and 1. Nil unless 16 characters are left.
    static func normalized(_ typed: String) -> String? {
        let characters = Array(typed.uppercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            .replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1"))
        guard characters.count == length else { return nil }
        return stride(from: 0, to: length, by: 4)
            .map { String(characters[$0..<($0 + 4)]) }
            .joined(separator: "-")
    }

    /// Two groups on each line, for showing it large.
    static func onTwoLines(_ code: String) -> String { "\(code.prefix(9))\n\(code.suffix(9))" }

    /// Read out one character at a time.
    static func spoken(_ code: String) -> String {
        "Sync code, " + code.filter { $0 != "-" }.map(String.init).joined(separator: " ")
    }
}
