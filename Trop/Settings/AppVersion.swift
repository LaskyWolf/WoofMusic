//
//  AppVersion.swift
//  Trop
//

import Foundation

enum AppVersion {
    /// "1.10" is newer than "1.9", and "1.5" equals "1.5.0".
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let parts = { (version: String) in version.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(candidate), b = parts(installed)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
