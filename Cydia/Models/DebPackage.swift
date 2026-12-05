//
//  DebPackage.swift
//  Cydia
//

import Foundation

struct DependencyLeaf: Codable, Hashable {
    var name: String
    var relation: String?
    var version: String?
}

struct DependencyGroup: Codable, Hashable {
    var leaves: [DependencyLeaf]
    var raw: String
}

struct DebPackage: Codable, Hashable, Identifiable {
    var sourceID: UUID
    var identifier: String
    var name: String
    var version: String
    var architecture: String
    var section: String
    var summary: String
    var details: String
    var dependsRaw: String
    var preDependsRaw: String
    var conflictsRaw: String
    var providesRaw: String
    var replacesRaw: String
    var depictionURL: String?
    var homepageURL: String?
    var iconURL: String?
    var filename: String?
    var size: Int?
    var installedSize: Int?
    var maintainer: String?
    var author: String?
    var sha256: String?
    var price: String?

    var id: String { "\(sourceID.uuidString)/\(identifier)/\(version)" }

    var dependencies: [DependencyGroup] { DependencyParser.groups(dependsRaw) }
    var preDependencies: [DependencyGroup] { DependencyParser.groups(preDependsRaw) }
    var conflicts: [DependencyGroup] { DependencyParser.groups(conflictsRaw) }

    var displaySection: String {
        section.trimmed.isEmpty ? "Packages" : section.components(separatedBy: ",").first?.trimmed ?? section
    }

    var isRootfulOnly: Bool {
        architecture == "iphoneos-arm"
    }

    func downloadURL(base: URL) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        var path = filename.trimmed
        while path.hasPrefix("./") { path.removeFirst(2) }
        while path.hasPrefix("/") { path.removeFirst() }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    static func make(from fields: [String: String], sourceID: UUID, base: URL) -> DebPackage? {
        guard let identifier = fields["Package"]?.trimmed, !identifier.isEmpty,
              let version = fields["Version"]?.trimmed, !version.isEmpty else {
            return nil
        }

        let description = fields["Description"] ?? ""
        var summary = description
        var details = ""
        if let newline = description.range(of: "\n") {
            summary = String(description[description.startIndex..<newline.lowerBound]).trimmed
            details = String(description[newline.upperBound...]).trimmed
        }

        let name = fields["Name"]?.trimmed ?? prettyName(identifier)

        var icon = fields["Icon"].flatMap { resolve($0, base: base) }
        if icon == nil {
            icon = URL(string: "CydiaIcon.png", relativeTo: base)?.absoluteString
        }

        let depiction = fields["Depiction"] ?? fields["SileoDepiction"] ?? fields["Sileodepiction"]
        let homepage = fields["Homepage"] ?? fields["Support"]

        return DebPackage(
            sourceID: sourceID,
            identifier: identifier,
            name: name,
            version: version,
            architecture: (fields["Architecture"] ?? "all").trimmed,
            section: (fields["Section"] ?? "Packages").trimmed,
            summary: summary,
            details: details,
            dependsRaw: fields["Depends"] ?? "",
            preDependsRaw: fields["Pre-Depends"] ?? "",
            conflictsRaw: fields["Conflicts"] ?? "",
            providesRaw: fields["Provides"] ?? "",
            replacesRaw: fields["Replaces"] ?? "",
            depictionURL: depiction.flatMap { resolve($0, base: base) },
            homepageURL: homepage.flatMap { resolve($0, base: base) },
            iconURL: icon,
            filename: fields["Filename"],
            size: fields["Size"].flatMap { Int($0.trimmed) },
            installedSize: fields["Installed-Size"].flatMap { Int($0.trimmed) },
            maintainer: fields["Maintainer"],
            author: fields["Author"],
            sha256: fields["SHA256"],
            price: (fields["Price"] ?? fields["SileoPrice"])?.trimmed
        )
    }

    private static func resolve(_ value: String, base: URL) -> String? {
        let trimmed = value.trimmed
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http") {
            return trimmed
        }
        return URL(string: trimmed, relativeTo: base)?.absoluteURL.absoluteString
    }

    private static func prettyName(_ identifier: String) -> String {
        let trimmed = identifier.trimmed
        let pieces = trimmed.components(separatedBy: ".")
        let last = pieces.last ?? trimmed
        return last
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }
}

enum DependencyParser {
    static func groups(_ raw: String) -> [DependencyGroup] {
        guard !raw.trimmed.isEmpty else { return [] }
        var result: [DependencyGroup] = []
        for groupText in raw.split(separator: ",") {
            let leaves = groupText.split(separator: "|").compactMap { leaf(String($0)) }
            if leaves.isEmpty { continue }
            result.append(DependencyGroup(leaves: leaves, raw: String(groupText).trimmed))
        }
        return result
    }

    static func leafNames(_ raw: String) -> [String] {
        groups(raw).flatMap { $0.leaves.map(\.name) }
    }

    static func leaf(_ text: String) -> DependencyLeaf? {
        var part = text.trimmed
        guard !part.isEmpty else { return nil }

        if let restriction = part.firstIndex(where: { $0 == "[" || $0 == "<" }) {
            part = String(part[part.startIndex..<restriction]).trimmed
        }

        var name = part
        var relation: String?
        var version: String?

        if let open = part.firstIndex(of: "("), let close = part.lastIndex(of: ")"), open < close {
            name = String(part[part.startIndex..<open]).trimmed
            let inner = String(part[part.index(after: open)..<close]).trimmed
            for token in [">=", "<=", ">>", "<<", "=", ">", "<"] where inner.hasPrefix(token) {
                relation = token
                version = String(inner.dropFirst(token.count)).trimmed
                break
            }
            if relation == nil, !inner.isEmpty {
                relation = "="
                version = inner
            }
        }

        name = name.replacingOccurrences(of: ":any", with: "").trimmed
        guard !name.isEmpty else { return nil }
        return DependencyLeaf(name: name, relation: relation, version: version)
    }
}


/// How a list of packages is ordered: by name, by the newest version each one
/// carries, or by the smallest download first.
enum PackageSort: String, CaseIterable, Hashable {
    case name
    case newest
    case smallest

    var title: String {
        switch self {
        case .name:
            return "Name"
        case .newest:
            return "Newest version"
        case .smallest:
            return "Smallest download"
        }
    }

    var symbol: String {
        switch self {
        case .name:
            return "textformat"
        case .newest:
            return "clock"
        case .smallest:
            return "arrow.down.circle"
        }
    }
}

extension Array where Element == DebPackage {
    func sorted(by sort: PackageSort) -> [DebPackage] {
        switch sort {
        case .name:
            return sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .newest:
            return sorted { left, right in
                let comparison = DebianVersion.compare(left.version, right.version)
                if comparison != 0 {
                    return comparison > 0
                }
                return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            }
        case .smallest:
            return sorted { left, right in
                let leftSize = left.size ?? Int.max
                let rightSize = right.size ?? Int.max
                if leftSize != rightSize {
                    return leftSize < rightSize
                }
                return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            }
        }
    }
}
