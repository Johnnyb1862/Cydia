//
//  DebArchive.swift
//  Cydia
//

import Foundation
import SWCompression

enum DebArchiveError: LocalizedError {
    case notADeb(String)
    case missingControl
    case missingData
    case unsupportedCompression(String)
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .notADeb(let name):
            return "\(name) is not a Debian package."
        case .missingControl:
            return "This package has no readable control file, so Cydia cannot tell what it is."
        case .missingData:
            return "This package has no data archive, so Cydia cannot list what it installs."
        case .unsupportedCompression(let format):
            return "This package's files are compressed with \(format), which Cydia cannot open yet."
        case .unreadable(let name):
            return "Cydia could not read \(name) from this package."
        }
    }
}

/// One regular file inside a .deb's data archive.
struct DebFileEntry: Hashable, Identifiable {
    var path: String
    var size: Int

    var id: String { path }
}

/// Reads the control file out of a .deb picked from Files: the file is an `ar`
/// archive holding `control.tar.*`, which holds `control`.
enum DebArchive {
    /// Packages picked from Files stand in for a source of their own.
    static let sourceID = UUID(uuidString: "00000000-0000-4000-8000-00000000DEB0")!

    static func readPackage(at url: URL, size: Int) throws -> DebPackage {
        let fields = try controlFields(at: url)
        guard var package = DebPackage.make(from: fields, sourceID: sourceID, base: URL(fileURLWithPath: "/")) else {
            throw DebArchiveError.missingControl
        }
        package.iconURL = httpURL(fields["Icon"])
        package.depictionURL = httpURL(fields["Depiction"] ?? fields["SileoDepiction"] ?? fields["Sileodepiction"])
        package.homepageURL = httpURL(fields["Homepage"] ?? fields["Support"])
        package.size = size > 0 ? size : nil
        package.filename = nil
        return package
    }

    static func controlFields(at url: URL) throws -> [String: String] {
        let data = try Data(contentsOf: url)
        let members = try arMembers(in: data, name: url.lastPathComponent)

        guard let control = members.first(where: { $0.name.hasPrefix("control.tar") }) else {
            throw DebArchiveError.missingControl
        }

        let archiveName = control.name.lowercased()
        let tarData: Data
        if archiveName.hasSuffix(".gz") {
            tarData = try GzipArchive.unarchive(archive: control.data)
        } else if archiveName.hasSuffix(".xz") {
            tarData = try XZArchive.unarchive(archive: control.data)
        } else if archiveName.hasSuffix(".zst") || archiveName.hasSuffix(".zstd") {
            throw DebArchiveError.unsupportedCompression("zstd")
        } else if archiveName.hasSuffix(".bz2") {
            throw DebArchiveError.unsupportedCompression("bzip2")
        } else {
            tarData = control.data
        }

        guard let controlData = try tarEntry(named: "control", in: tarData),
              let text = String(data: controlData, encoding: .utf8),
              let fields = ControlParser.paragraphs(text).first,
              !fields.isEmpty else {
            throw DebArchiveError.missingControl
        }

        return fields
    }

    // MARK: - ar container

    private struct Member {
        var name: String
        var data: Data
    }

    private static func arMembers(in data: Data, name: String) throws -> [Member] {
        let bytes = [UInt8](data)
        guard bytes.count > 8,
              String(bytes: bytes[0..<8], encoding: .ascii) == "!<arch>\n" else {
            throw DebArchiveError.notADeb(name)
        }

        var offset = 8
        var members: [Member] = []
        while offset + 60 <= bytes.count {
            let header = [UInt8](bytes[offset..<(offset + 60)])
            let namePart = String(bytes: header[0..<16], encoding: .ascii) ?? ""
            let sizePart = String(bytes: header[48..<58], encoding: .ascii) ?? ""
            guard let size = Int(sizePart.trimmed), size >= 0 else { break }

            let memberName = namePart.trimmed.replacingOccurrences(of: "/", with: "")
            offset += 60
            guard offset + size <= bytes.count else { break }

            members.append(Member(name: memberName, data: Data(bytes[offset..<(offset + size)])))
            offset += size
            if offset % 2 == 1 {
                offset += 1
            }
        }

        guard !members.isEmpty else { throw DebArchiveError.notADeb(name) }
        return members
    }

    // MARK: - tar container

    // MARK: - data archive

    /// The regular files the package will install, read from its data archive.
    static func files(at url: URL) throws -> [DebFileEntry] {
        let data = try Data(contentsOf: url)
        let members = try arMembers(in: data, name: url.lastPathComponent)

        guard let archive = members.first(where: { $0.name.hasPrefix("data.tar") }) else {
            throw DebArchiveError.missingData
        }

        let archiveName = archive.name.lowercased()
        let tarData: Data
        if archiveName.hasSuffix(".gz") {
            tarData = try GzipArchive.unarchive(archive: archive.data)
        } else if archiveName.hasSuffix(".xz") {
            tarData = try XZArchive.unarchive(archive: archive.data)
        } else if archiveName.hasSuffix(".zst") || archiveName.hasSuffix(".zstd") {
            throw DebArchiveError.unsupportedCompression("zstd")
        } else if archiveName.hasSuffix(".bz2") {
            throw DebArchiveError.unsupportedCompression("bzip2")
        } else if archiveName.hasSuffix(".lzma") {
            throw DebArchiveError.unsupportedCompression("lzma")
        } else {
            tarData = archive.data
        }

        return tarEntries(in: tarData)
    }

    private static func tarEntries(in data: Data) -> [DebFileEntry] {
        let bytes = [UInt8](data)
        var offset = 0
        var entries: [DebFileEntry] = []

        while offset + 512 <= bytes.count {
            let header = [UInt8](bytes[offset..<(offset + 512)])
            if header.allSatisfy({ $0 == 0 }) { break }

            let name = text(header[0..<100])
            let prefix = text(header[257..<263])
            let fullName = prefix.isEmpty ? name : prefix + "/" + name
            let size = Int(text(header[124..<136]).trimmed, radix: 8) ?? 0
            let type = header[156]
            let bodyStart = offset + 512
            guard bodyStart + size <= bytes.count else { break }

            var path = fullName
            while path.hasPrefix("./") { path.removeFirst(2) }
            while path.hasPrefix("/") { path.removeFirst() }

            if (type == 0 || type == 48), !path.isEmpty {
                entries.append(DebFileEntry(path: path, size: size))
            }

            offset = bodyStart + ((size + 511) / 512) * 512
        }

        return entries
    }

    private static func tarEntry(named target: String, in data: Data) throws -> Data? {
        let bytes = [UInt8](data)
        var offset = 0

        while offset + 512 <= bytes.count {
            let header = [UInt8](bytes[offset..<(offset + 512)])
            if header.allSatisfy({ $0 == 0 }) { break }

            let name = text(header[0..<100])
            let prefix = text(header[257..<263])
            let fullName = prefix.isEmpty ? name : prefix + "/" + name
            let size = Int(text(header[124..<136]).trimmed, radix: 8) ?? 0
            let type = header[156]
            let bodyStart = offset + 512
            guard bodyStart + size <= bytes.count else { break }

            if type == 0 || type == 48 {
                let trimmed = fullName.hasPrefix("./") ? String(fullName.dropFirst(2)) : fullName
                if trimmed == target {
                    return Data(bytes[bodyStart..<(bodyStart + size)])
                }
            }

            offset = bodyStart + ((size + 511) / 512) * 512
        }

        return nil
    }

    private static func text(_ slice: ArraySlice<UInt8>) -> String {
        var bytes = [UInt8](slice)
        if let zero = bytes.firstIndex(of: 0) {
            bytes = Array(bytes[0..<zero])
        }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }

    private static func httpURL(_ value: String?) -> String? {
        guard let value = value?.trimmed, value.lowercased().hasPrefix("http") else {
            return nil
        }
        return value
    }
}
