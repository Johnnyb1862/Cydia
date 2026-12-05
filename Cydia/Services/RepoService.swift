//
//  RepoService.swift
//  Cydia
//

import Foundation
import SWCompression

struct RepoSnapshot {
    var source: RepoSource
    var packages: [DebPackage]
}

enum RepoServiceError: LocalizedError {
    case unreachable(String)
    case noIndex(String)
    case unsupportedArchive(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .unreachable(let host):
            return "Could not reach \(host). Check the address and your connection."
        case .noIndex(let host):
            return "\(host) does not publish a package index Cydia can read."
        case .unsupportedArchive(let name):
            return "The index at \(name) is compressed in a format Cydia cannot open."
        case .message(let message):
            return message
        }
    }
}

/// Reads an APT repository: its Release file, then the package index it lists.
enum RepoService {
    static func load(url: URL, existing: RepoSource? = nil) async throws -> RepoSnapshot {
        let base = ensureSlash(url)
        let release = await fetchRelease(base: base)

        var source = existing ?? RepoSource(url: base.absoluteString, name: base.host() ?? base.absoluteString)
        source.url = base.absoluteString
        var fields: [String: String] = [:]
        var entries: [IndexEntry] = []

        if let release {
            fields = release.fields
            entries = release.entries
            if let name = (fields["Label"] ?? fields["Origin"])?.trimmed, !name.isEmpty {
                source.name = name
            }
            source.origin = fields["Origin"]?.trimmed
            source.label = fields["Label"]?.trimmed
            source.descriptionText = fields["Description"]?.trimmed
        }

        source.iconURL = URL(string: "CydiaIcon.png", relativeTo: base)?.absoluteString

        var candidates = ranked(entries)
        if candidates.isEmpty {
            candidates = fallbackEntries(for: base)
        }
        guard !candidates.isEmpty else {
            throw RepoServiceError.noIndex(base.host() ?? base.absoluteString)
        }

        var lastError: Error?
        for candidate in candidates {
            do {
                let response: HTTPResponse
                do {
                    response = try await HTTPClient.shared.get(candidate.url, timeout: 75)
                } catch {
                    lastError = error
                    continue
                }
                guard response.isSuccess else {
                    lastError = HTTPError.badStatus(response.statusCode, candidate.url)
                    continue
                }
                let data = try decompress(response.data, path: candidate.url.path)
                guard let text = String(data: data, encoding: .utf8) else {
                    lastError = RepoServiceError.noIndex(base.host() ?? base.absoluteString)
                    continue
                }

                var packages: [DebPackage] = []
                for paragraph in ControlParser.paragraphs(text) {
                    if let package = DebPackage.make(from: paragraph, sourceID: source.id, base: base) {
                        packages.append(package)
                    }
                }
                guard !packages.isEmpty else {
                    lastError = RepoServiceError.noIndex(base.host() ?? base.absoluteString)
                    continue
                }

                packages.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                source.packageCount = packages.count
                source.lastRefresh = Date()
                return RepoSnapshot(source: source, packages: packages)
            } catch {
                lastError = error
            }
        }

        throw lastError ?? RepoServiceError.unreachable(base.host() ?? base.absoluteString)
    }

    // MARK: - Release file

    private struct ReleaseFile {
        var fields: [String: String]
        var entries: [IndexEntry]
    }

    private struct IndexEntry {
        var url: URL
        var path: String
        var score: Int
    }

    private static func fetchRelease(base: URL) async -> ReleaseFile? {
        let candidates = [
            base.appendingPathComponent("Release"),
            base.appendingPathComponent("dists/stable/Release"),
            base.appendingPathComponent("dists/./Release"),
            base.appendingPathComponent("dists/Release")
        ]

        for url in candidates {
            guard let response = try? await HTTPClient.shared.get(url, timeout: 20), response.isSuccess,
                  let text = String(data: response.data, encoding: .utf8) else {
                continue
            }
            guard let fields = ControlParser.paragraphs(text).first, !fields.isEmpty,
                  text.contains("Packages") || fields["Suite"] != nil else {
                continue
            }

            let directory = url.deletingLastPathComponent()
            var entries: [IndexEntry] = []
            for key in ["SHA256", "SHA512", "MD5Sum"] {
                guard let block = fields[key] else { continue }
                for line in block.components(separatedBy: .newlines) {
                    let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
                    guard parts.count == 3 else { continue }
                    let path = String(parts[2]).trimmed
                    guard !path.isEmpty, !path.contains("/by-hash/") else { continue }
                    guard (path as NSString).lastPathComponent.hasPrefix("Packages") else { continue }
                    guard entries.contains(where: { $0.path == path }) else {
                        guard let url = URL(string: path, relativeTo: directory)?.absoluteURL else { continue }
                        entries.append(IndexEntry(url: url, path: path, score: score(for: path)))
                        continue
                    }
                }
            }
            return ReleaseFile(fields: fields, entries: entries)
        }

        return nil
    }

    private static func score(for path: String) -> Int {
        var score = 0
        if path.contains("binary-iphoneos-arm64") {
            score += 60
        } else if path.contains("binary-iphoneos-arm") {
            score += 50
        } else if path.contains("binary-all") {
            score += 40
        } else {
            score += 30
        }

        let lower = path.lowercased()
        if lower.hasSuffix(".gz") {
            score += 8
        } else if lower.hasSuffix(".xz") {
            score += 6
        } else if lower.hasSuffix(".bz2") {
            score += 4
        } else if lower.hasSuffix(".lzma") {
            score += 1
        } else {
            score += 10
        }
        return score
    }

    private static func ranked(_ entries: [IndexEntry]) -> [IndexEntry] {
        var seen = Set<String>()
        var result: [IndexEntry] = []
        for entry in entries.sorted(by: { $0.score > $1.score }) {
            if seen.contains(entry.path) { continue }
            seen.insert(entry.path)
            result.append(entry)
        }
        return result
    }

    private static func fallbackEntries(for base: URL) -> [IndexEntry] {
        let paths = [
            "Packages",
            "Packages.gz",
            "Packages.xz",
            "dists/stable/main/binary-iphoneos-arm64/Packages",
            "dists/stable/main/binary-iphoneos-arm64/Packages.gz",
            "dists/stable/main/binary-iphoneos-arm64/Packages.xz",
            "dists/stable/main/binary-iphoneos-arm/Packages",
            "dists/stable/main/binary-iphoneos-arm/Packages.gz",
            "dists/stable/main/binary-iphoneos-arm/Packages.xz"
        ]
        return paths.compactMap { path in
            guard let url = URL(string: path, relativeTo: base)?.absoluteURL else { return nil }
            return IndexEntry(url: url, path: path, score: 0)
        }
    }

    private static func decompress(_ data: Data, path: String) throws -> Data {
        let lower = path.lowercased()
        if lower.hasSuffix(".gz") {
            return try GzipArchive.unarchive(archive: data)
        }
        if lower.hasSuffix(".xz") {
            return try XZArchive.unarchive(archive: data)
        }
        if lower.hasSuffix(".bz2") || lower.hasSuffix(".lzma") {
            throw RepoServiceError.unsupportedArchive(path)
        }
        return data
    }

    private static func ensureSlash(_ url: URL) -> URL {
        var text = url.absoluteString
        if !text.hasSuffix("/") {
            text += "/"
        }
        return URL(string: text) ?? url
    }
}
