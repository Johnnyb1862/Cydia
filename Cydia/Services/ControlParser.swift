//
//  ControlParser.swift
//  Cydia
//

import Foundation

/// Reads Debian control stanzas: `Field: value` lines, blank lines between
/// stanzas, and continuation lines that start with a space.
enum ControlParser {
    static func paragraphs(_ text: String) -> [[String: String]] {
        var result: [[String: String]] = []
        var current: [String: String] = [:]
        var lastKey: String?

        func flush() {
            if !current.isEmpty {
                result.append(current)
            }
            current = [:]
            lastKey = nil
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            if line.trimmed.isEmpty {
                flush()
                continue
            }
            if line.hasPrefix("#") {
                continue
            }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                if let key = lastKey {
                    let addition = line.trimmed
                    let existing = current[key] ?? ""
                    current[key] = existing.isEmpty ? addition : existing + "\n" + addition
                }
                continue
            }
            guard let colon = line.firstIndex(where: { $0 == ":" }) else { continue }
            let key = String(line.prefix(upTo: colon)).trimmed
            let value = String(line.suffix(from: line.index(after: colon))).trimmed
            guard !key.isEmpty else { continue }
            current[key] = value
            lastKey = key
        }

        flush()
        return result
    }
}
