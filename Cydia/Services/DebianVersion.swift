//
//  DebianVersion.swift
//  Cydia
//

import Foundation

/// Compares versions the way dpkg does: `[epoch:]upstream[-revision]`, where `~`
/// sorts before everything, runs of digits compare numerically, and letters
/// compare before punctuation.
enum DebianVersion {
    static func compare(_ lhs: String, _ rhs: String) -> Int {
        let left = decompose(lhs)
        let right = decompose(rhs)
        if left.epoch != right.epoch {
            return left.epoch < right.epoch ? -1 : 1
        }
        let upstream = verrevcmp(left.upstream, right.upstream)
        if upstream != 0 {
            return upstream
        }
        return verrevcmp(left.revision, right.revision)
    }

    static func satisfies(_ version: String, _ relation: String, _ reference: String) -> Bool {
        let result = compare(version, reference)
        switch relation {
        case "=", "==":
            return result == 0
        case ">=":
            return result >= 0
        case ">", ">>":
            return result > 0
        case "<=":
            return result <= 0
        case "<", "<<":
            return result < 0
        default:
            return result >= 0
        }
    }

    private static func decompose(_ version: String) -> (epoch: Int, upstream: String, revision: String) {
        var rest = version.trimmed
        var epoch = 0
        if let colon = rest.firstIndex(of: ":"), let value = Int(rest[rest.startIndex..<colon]) {
            epoch = value
            rest = String(rest[rest.index(after: colon)...])
        }
        if let dash = rest.lastIndex(of: "-") {
            return (epoch, String(rest[rest.startIndex..<dash]), String(rest[rest.index(after: dash)...]))
        }
        return (epoch, rest, "")
    }

    private static func order(_ character: Character) -> Int {
        if character == "~" {
            return -1
        }
        if character.isLetter {
            return Int(character.asciiValue ?? 0)
        }
        return Int(character.unicodeScalars.first?.value ?? 0) + 256
    }

    private static func verrevcmp(_ lhs: String, _ rhs: String) -> Int {
        let left = Array(lhs)
        let right = Array(rhs)
        var i = 0
        var j = 0

        while i < left.count || j < right.count {
            while (i < left.count && !left[i].isNumber) || (j < right.count && !right[j].isNumber) {
                let leftOrder = i < left.count ? order(left[i]) : 0
                let rightOrder = j < right.count ? order(right[j]) : 0
                if leftOrder != rightOrder {
                    return leftOrder < rightOrder ? -1 : 1
                }
                i += 1
                j += 1
            }

            while i < left.count && left[i] == "0" { i += 1 }
            while j < right.count && right[j] == "0" { j += 1 }

            var difference = 0
            while i < left.count && left[i].isNumber && j < right.count && right[j].isNumber {
                if difference == 0 {
                    difference = Int(String(left[i]))! - Int(String(right[j]))!
                }
                i += 1
                j += 1
            }

            if i < left.count && left[i].isNumber {
                return 1
            }
            if j < right.count && right[j].isNumber {
                return -1
            }
            if difference != 0 {
                return difference < 0 ? -1 : 1
            }
        }

        return 0
    }
}
