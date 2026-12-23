//
//  NormalEndings.swift
//  Trop
//

import Foundation

/// The songs AutoMix lets play to their end because the next one is too hard to mix.
/// At most `limit` in a row: then the next pair is mixed, however hard. Tested by `MixPlannerTests`.
struct NormalEndings {
    static let limit = 2
    /// A song heard to within this many seconds of its end was not skipped.
    static let endedWithin: Double = 2

    private var count = 0
    private var pair: (from: String, to: String)?
    /// Seconds the playing song had left when last heard.
    private var left: Double?

    var allowsAnother: Bool { count < Self.limit }

    /// `from` plays to its end, as long as `to` comes next.
    mutating func end(_ from: String, before to: String) {
        pair = (from, to)
    }

    func ends(_ from: String, before to: String) -> Bool {
        pair.map { $0.from == from && $0.to == to } ?? false
    }

    mutating func heard(secondsLeft: Double) {
        left = secondsLeft
    }

    /// Another song plays. The one before counts when it played to its end with AutoMix on.
    mutating func songChanged(autoMix: Bool) {
        if autoMix, let left, left <= Self.endedWithin { count += 1 }
        left = nil
        pair = nil
    }

    /// Two songs were mixed: the count starts over.
    mutating func mixed() {
        count = 0
        left = nil
    }
}
