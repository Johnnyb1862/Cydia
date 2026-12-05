//
//  RepoSource.swift
//  Cydia
//

import Foundation

struct RepoSource: Codable, Hashable, Identifiable {
    var id = UUID()
    var url: String
    var name: String
    var origin: String?
    var label: String?
    var descriptionText: String?
    var iconURL: String?
    var lastRefresh: Date?
    var packageCount: Int = 0
    var isDefault: Bool = false

    var baseURL: URL? {
        URL(string: url)
    }

    /// The repository's own picture. Every APT repository may publish one named
    /// CydiaIcon.png at its root, which Cydia shows beside its packages.
    var imageURL: URL? {
        if let icon = iconURL.flatMap(URL.init(string:)) {
            return icon
        }
        guard let base = baseURL else { return nil }
        return URL(string: "CydiaIcon.png", relativeTo: base)
    }

    /// Where the repository answers its account API.
    var apiBaseURL: URL? {
        guard let base = baseURL else { return nil }
        return URL(string: "api/", relativeTo: base)
    }

    var displayHost: String {
        url.replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
    }

    static func normalize(_ text: String) -> String? {
        var value = text.trimmed
        guard !value.isEmpty else { return nil }
        if !value.lowercased().hasPrefix("http") {
            value = "https://" + value
        }
        value = value.replacingOccurrences(of: " ", with: "")
        for suffix in ["/dists/stable/Release", "/Release", "/release"] where value.hasSuffix(suffix) {
            value.removeLast(suffix.count)
        }
        if !value.hasSuffix("/") {
            value += "/"
        }
        guard let url = URL(string: value), !url.hostName.isEmpty else { return nil }
        return url.absoluteString
    }

    static var defaults: [RepoSource] {
        [
            RepoSource(url: "https://repo.chariz.com/", name: "Chariz", isDefault: true),
            RepoSource(url: "https://havoc.app/", name: "Havoc", isDefault: true),
            RepoSource(url: "https://ellekit.space/", name: "ElleKit", isDefault: true),
            RepoSource(url: "https://apt.thebigboss.org/repofiles/cydia/", name: "BigBoss", isDefault: true)
        ]
    }
}

struct InstalledPackage: Codable, Hashable, Identifiable {
    var identifier: String
    var name: String
    var version: String
    var section: String
    var provided: [String] = []
    var installedAt: Date? = nil
    var sourceName: String? = nil

    var id: String { identifier }
}

struct PackageChange: Codable, Hashable, Identifiable {
    var identifier: String
    var name: String
    var section: String
    var oldVersion: String
    var newVersion: String
    var sourceID: UUID
    var sourceName: String
    var detectedAt: Date

    var id: String { "\(sourceID.uuidString)-\(identifier)-\(newVersion)" }
}
