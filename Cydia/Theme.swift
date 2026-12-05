//
//  Theme.swift
//  Cydia
//

import SwiftUI

enum Theme {
    static let accent = Color(red: 0.35, green: 0.30, blue: 0.86)
    static let installed = Color(red: 0.18, green: 0.55, blue: 0.35)
    static let warning = Color(red: 0.80, green: 0.44, blue: 0.12)
    static let danger = Color(red: 0.72, green: 0.20, blue: 0.20)

    private static let tiles: [Color] = [
        Color(red: 0.31, green: 0.35, blue: 0.62),
        Color(red: 0.44, green: 0.33, blue: 0.55),
        Color(red: 0.25, green: 0.45, blue: 0.52),
        Color(red: 0.52, green: 0.38, blue: 0.30),
        Color(red: 0.33, green: 0.46, blue: 0.38),
        Color(red: 0.50, green: 0.31, blue: 0.40)
    ]

    /// A stable, muted colour for a package or repository monogram.
    static func tile(for name: String) -> Color {
        var hash = 5381
        for byte in name.utf8 {
            hash = (hash &* 33) &+ Int(byte)
        }
        let index = Int(hash.magnitude % UInt(tiles.count))
        return tiles[index]
    }
}

enum Format {
    static func bytes(_ count: Int?) -> String {
        guard let count, count > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
