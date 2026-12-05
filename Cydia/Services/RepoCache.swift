//
//  RepoCache.swift
//  Cydia
//

import Foundation

/// Keeps the last good index for every source on disk, so the app opens with
/// something to show before the network answers.
final class RepoCache {
    static let shared = RepoCache()

    private let fileManager = FileManager.default
    private let root: URL

    private init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        root = base.appendingPathComponent("Cydia", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private var sourcesURL: URL { root.appendingPathComponent("sources.json") }
    private var changesURL: URL { root.appendingPathComponent("changes.json") }
    private var installedURL: URL { root.appendingPathComponent("installed.json") }
    private var activityURL: URL { root.appendingPathComponent("activity.json") }
    private var queueURL: URL { root.appendingPathComponent("queue.json") }
    private var accountsURL: URL { root.appendingPathComponent("accounts.json") }

    private func indexURL(_ id: UUID) -> URL {
        root.appendingPathComponent("index-\(id.uuidString).json")
    }

    private func knownURL(_ id: UUID) -> URL {
        root.appendingPathComponent("known-\(id.uuidString).json")
    }

    // MARK: - Sources

    func loadSources() -> [RepoSource]? { decode([RepoSource].self, from: sourcesURL) }
    func saveSources(_ sources: [RepoSource]) { encode(sources, to: sourcesURL) }

    // MARK: - Indexes

    func loadPackages(_ id: UUID) -> [DebPackage]? { decode([DebPackage].self, from: indexURL(id)) }
    func savePackages(_ packages: [DebPackage], for id: UUID) { encode(packages, to: indexURL(id)) }

    /// What one source's cached index and its remembered versions take.
    func indexSize(for id: UUID) -> Int64 {
        var total: Int64 = 0
        for url in [indexURL(id), knownURL(id)] {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    func loadKnownVersions(_ id: UUID) -> [String: String]? { decode([String: String].self, from: knownURL(id)) }
    func saveKnownVersions(_ versions: [String: String], for id: UUID) { encode(versions, to: knownURL(id)) }

    // MARK: - Changes and installs

    func loadChanges() -> [PackageChange]? { decode([PackageChange].self, from: changesURL) }
    func saveChanges(_ changes: [PackageChange]) { encode(changes, to: changesURL) }

    func loadInstalled() -> [InstalledPackage]? { decode([InstalledPackage].self, from: installedURL) }
    func saveInstalled(_ installed: [InstalledPackage]) { encode(installed, to: installedURL) }

    func loadActivity() -> [ActivityEntry]? { decode([ActivityEntry].self, from: activityURL) }
    func saveActivity(_ activity: [ActivityEntry]) { encode(activity, to: activityURL) }

    func loadQueue() -> [PlannedAction]? { decode([PlannedAction].self, from: queueURL) }
    func saveQueue(_ queue: [PlannedAction]) { encode(queue, to: queueURL) }

    func loadAccounts() -> [String: RepoAccount]? { decode([String: RepoAccount].self, from: accountsURL) }
    func saveAccounts(_ accounts: [String: RepoAccount]) { encode(accounts, to: accountsURL) }

    // MARK: - Housekeeping

    func diskUsage() -> Int64 {
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    func clearIndexes() {
        guard let contents = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return
        }
        for url in contents {
            let name = url.lastPathComponent
            if name.hasPrefix("index-") || name.hasPrefix("known-") {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    func clear() {
        guard let contents = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return
        }
        for url in contents {
            try? fileManager.removeItem(at: url)
        }
    }

    // MARK: - Encoding

    private func encode<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }
}
