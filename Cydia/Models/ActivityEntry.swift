//
//  ActivityEntry.swift
//  Cydia
//

import Foundation

/// One change Cydia made to a package: installed it, upgraded it or removed it,
/// with the version it happened at.
struct ActivityEntry: Codable, Hashable, Identifiable {
    enum Action: String, Codable, CaseIterable {
        case installed
        case upgraded
        case removed

        var title: String {
            switch self {
            case .installed:
                return "Installed"
            case .upgraded:
                return "Upgraded"
            case .removed:
                return "Removed"
            }
        }
    }

    var identifier: String
    var name: String
    var version: String
    var previousVersion: String?
    var action: Action
    var date: Date
    var section: String

    var id: String {
        "\(identifier)/\(action.rawValue)/\(date.timeIntervalSince1970)"
    }
}

/// Which changes the Activity list shows.
enum ActivityFilter: String, CaseIterable, Hashable {
    case all
    case installed
    case upgraded
    case removed

    var title: String {
        switch self {
        case .all:
            return "Every change"
        case .installed:
            return "Installed"
        case .upgraded:
            return "Upgraded"
        case .removed:
            return "Removed"
        }
    }

    func matches(_ entry: ActivityEntry) -> Bool {
        switch self {
        case .all:
            return true
        case .installed:
            return entry.action == .installed
        case .upgraded:
            return entry.action == .upgraded
        case .removed:
            return entry.action == .removed
        }
    }
}
