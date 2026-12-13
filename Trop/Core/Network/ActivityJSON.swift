//
//  ActivityJSON.swift
//  Trop
//

import Foundation

/// Reading what YouTube answers, which nests the same few shapes at different depths.
enum ActivityJSON {
    static func text(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String { return simple }
        let runs = dict["runs"] as? [[String: Any]]
        return runs.map { $0.compactMap { $0["text"] as? String }.joined() }
    }

    static func lastThumbnail(_ node: Any?) -> String? {
        let thumbnails = (node as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return thumbnails?.last?["url"] as? String
    }

    /// The first value stored under `key`, at any depth.
    static func first(_ key: String, in node: Any?) -> Any? {
        if let dict = node as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values { if let found = first(key, in: value) { return found } }
        } else if let array = node as? [Any] {
            for value in array { if let found = first(key, in: value) { return found } }
        }
        return nil
    }

    /// Every object stored under `key`, at any depth.
    static func nodes(_ key: String, in node: Any?) -> [[String: Any]] {
        if let dict = node as? [String: Any] {
            if let match = dict[key] as? [String: Any] { return [match] }
            return dict.values.flatMap { nodes(key, in: $0) }
        }
        if let array = node as? [Any] { return array.flatMap { nodes(key, in: $0) } }
        return []
    }

    /// The next page's token, in either shape YouTube Music sends.
    static func nextPageToken(in json: Any) -> String? {
        (first("nextContinuationData", in: json) as? [String: Any])?["continuation"] as? String
            ?? (first("continuationCommand", in: json) as? [String: Any])?["token"] as? String
    }
}
