//
//  CrateDigRound.swift
//  Trop
//

/// The rules of one round of Crate Dig, without its drawing: find the record each clue comes from.
/// Records go back in their place, so remembering where they are makes the round easier.
struct CrateDigRound {
    static let recordCount = 12
    static let seconds: Double = 45
    /// Seconds a wrong record costs.
    static let penalty: Double = 3

    /// Off with VoiceOver. The round then ends after `recordCount` clues.
    let isTimed: Bool
    /// The record the clue comes from.
    private(set) var target: Int
    private(set) var found = 0
    private(set) var timeLeft = CrateDigRound.seconds
    /// The records whose covers make good clues.
    private let clues: [Int]

    /// `plain` says which records have a cover too plain for a clue.
    init(plain: [Bool], isTimed: Bool) {
        let good = plain.indices.filter { !plain[$0] }
        // The same clue never comes twice in a row, so it takes two.
        let clues = good.count > 1 ? good : Array(plain.indices)
        self.clues = clues
        self.isTimed = isTimed
        // Not the record in front at the start.
        target = clues.filter { $0 != 0 }.randomElement() ?? 0
    }

    var isOver: Bool { isTimed ? timeLeft <= 0 : found >= Self.recordCount }

    mutating func spend(_ seconds: Double) {
        if isTimed { timeLeft = max(0, timeLeft - seconds) }
    }

    /// Whether it's the right record. That brings the next clue, and a wrong one costs time.
    mutating func pull(_ record: Int) -> Bool {
        guard !isOver else { return false }
        guard record == target else {
            spend(Self.penalty)
            return false
        }
        found += 1
        target = clues.filter { $0 != record }.randomElement() ?? record
        return true
    }
}

/// Compares covers by a small copy of their pixels, with 4 bytes for each: red, green, blue and one that isn't used.
enum CoverSample {
    /// How many pixels wide and high the copy is.
    static let side = 16
    /// Average differences, out of 255. Two saved copies of one cover differ a little.
    private static let sameLimit: Double = 10
    private static let plainLimit: Double = 8

    static func isSame(_ first: [UInt8], _ second: [UInt8]) -> Bool {
        guard first.count == second.count, !first.isEmpty else { return false }
        var difference = 0
        for index in first.indices where index % 4 != 3 {
            difference += abs(Int(first[index]) - Int(second[index]))
        }
        return Double(difference) / Double(first.count / 4 * 3) < sameLimit
    }

    /// Nearly one colour.
    static func isPlain(_ sample: [UInt8]) -> Bool {
        let pixels = sample.count / 4
        guard pixels > 0 else { return true }
        var difference: Double = 0
        for channel in 0..<3 {
            let values = (0..<pixels).map { Double(sample[$0 * 4 + channel]) }
            let average = values.reduce(0, +) / Double(pixels)
            for value in values { difference += abs(value - average) }
        }
        return difference / Double(pixels * 3) < plainLimit
    }
}
