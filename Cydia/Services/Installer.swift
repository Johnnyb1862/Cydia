//
//  Installer.swift
//  Cydia
//

import Foundation

/// What the app can see of the jailbreak it runs on. A sandboxed copy (an IPA
/// installed with a signer) can browse and download but cannot touch dpkg.
struct JailbreakEnvironment {
    var isJailbroken: Bool
    var isRootless: Bool
    var rootPrefix: String
    var dpkgPath: String?
    var aptPath: String?
    var helperPath: String?
    var helperAvailable: Bool
    var statusPath: String?
    var iosVersion: String
    var deviceModel: String

    var summary: String {
        guard isJailbroken else { return "Sandboxed" }
        return isRootless ? "Rootless" : "Rootful"
    }

    var environmentDescription: String {
        isJailbroken ? "\(summary) · iOS \(iosVersion)" : "No jailbreak detected · iOS \(iosVersion)"
    }

    static func detect() -> JailbreakEnvironment {
        let fileManager = FileManager.default
        let rootless = fileManager.fileExists(atPath: "/var/jb")
        let prefixes = rootless ? ["/var/jb", ""] : ["", "/var/jb"]

        var dpkg: String?
        var apt: String?
        var status: String?

        for prefix in prefixes {
            if dpkg == nil {
                let candidate = prefix + "/usr/bin/dpkg"
                if fileManager.isExecutableFile(atPath: candidate) {
                    dpkg = candidate
                }
            }
            if apt == nil {
                let candidate = prefix + "/usr/bin/apt"
                if fileManager.isExecutableFile(atPath: candidate) {
                    apt = candidate
                }
            }
            if status == nil {
                for candidate in [prefix + "/Library/dpkg/status", prefix + "/var/lib/dpkg/status"]
                where fileManager.fileExists(atPath: candidate) {
                    status = candidate
                    break
                }
            }
        }

        let prefix = rootless ? "/var/jb" : ""
        let helper = prefix + "/usr/libexec/cydia-helper"
        let helperAvailable = fileManager.isExecutableFile(atPath: helper)
        let version = ProcessInfo.processInfo.operatingSystemVersion

        return JailbreakEnvironment(
            isJailbroken: rootless || dpkg != nil,
            isRootless: rootless,
            rootPrefix: prefix,
            dpkgPath: dpkg,
            aptPath: apt,
            helperPath: helperAvailable ? helper : nil,
            helperAvailable: helperAvailable,
            statusPath: status,
            iosVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            deviceModel: machineIdentifier()
        )
    }

    private static func machineIdentifier() -> String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 0 else {
            return "iPhone"
        }
        var machine = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &machine, &size, nil, 0) == 0 else {
            return "iPhone"
        }
        return String(cString: machine)
    }
}

enum InstallerError: LocalizedError {
    case notJailbroken
    case noDownloadURL(String)
    case missingHelper
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .notJailbroken:
            return "Cydia is running sandboxed. Install its .deb inside a rootless jailbreak such as Dopamine to let it install packages."
        case .noDownloadURL(let name):
            return "\(name) has no downloadable file listed by its repository."
        case .missingHelper:
            return "The cydia-helper daemon is not running, so Cydia cannot write to the package database."
        case .commandFailed(let output):
            return output.trimmed.isEmpty ? "The installer reported an error." : output
        }
    }
}

/// A .deb sitting in Cydia's Downloads folder, whether it was downloaded or
/// picked in Files.
struct SavedDebFile: Identifiable, Hashable {
    var url: URL
    var name: String
    var size: Int

    var id: String { url.path }
}

final class Installer {
    static let shared = Installer()

    private let fileManager = FileManager.default

    var downloadsDirectory: URL {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let url = documents.appendingPathComponent("Downloads", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func download(_ package: DebPackage, base: URL) async throws -> URL {
        guard let remote = package.downloadURL(base: base) else {
            throw InstallerError.noDownloadURL(package.name)
        }
        let response = try await HTTPClient.shared.get(remote, timeout: 90)
        guard response.isSuccess else {
            throw HTTPError.badStatus(response.statusCode, remote)
        }

        var name = "\(package.identifier)_\(package.version)_\(package.architecture).deb"
        name = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: " ", with: "_")

        let destination = downloadsDirectory.appendingPathComponent(name)
        try? fileManager.removeItem(at: destination)
        try response.data.write(to: destination, options: .atomic)
        return destination
    }

    func install(_ files: [URL], environment: JailbreakEnvironment) async throws -> String {
        guard environment.isJailbroken else { throw InstallerError.notJailbroken }
        guard environment.helperAvailable else { throw InstallerError.missingHelper }
        return try await HelperClient(environment: environment).run(operation: "install", files: files.map(\.path))
    }

    func remove(_ identifiers: [String], environment: JailbreakEnvironment) async throws -> String {
        guard environment.isJailbroken else { throw InstallerError.notJailbroken }
        guard environment.helperAvailable else { throw InstallerError.missingHelper }
        return try await HelperClient(environment: environment).run(operation: "remove", identifiers: identifiers)
    }

    func readStatus(environment: JailbreakEnvironment) -> [InstalledPackage] {
        guard let path = environment.statusPath,
              let data = fileManager.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else {
            return []
        }

        var result: [InstalledPackage] = []
        for fields in ControlParser.paragraphs(text) {
            guard let identifier = fields["Package"], !identifier.isEmpty,
                  let version = fields["Version"], !version.isEmpty else {
                continue
            }
            result.append(InstalledPackage(
                identifier: identifier,
                name: fields["Name"] ?? identifier,
                version: version,
                section: fields["Section"] ?? "Packages",
                provided: DependencyParser.leafNames(fields["Provides"] ?? "")
            ))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Saved files

    func savedFiles() -> [SavedDebFile] {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: downloadsDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else {
            return []
        }

        var result: [SavedDebFile] = []
        for url in contents where url.pathExtension.lowercased() == "deb" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == false {
                continue
            }
            result.append(SavedDebFile(url: url, name: url.lastPathComponent, size: values?.fileSize ?? 0))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func delete(_ file: SavedDebFile) {
        try? fileManager.removeItem(at: file.url)
    }
}

/// Talks to cydia-helper, the root daemon installed with the .deb. Requests are
/// plain text files it picks up; it answers with a log file named after them.
final class HelperClient {
    private let environment: JailbreakEnvironment
    private let fileManager = FileManager.default

    init(environment: JailbreakEnvironment) {
        self.environment = environment
    }

    private var queueRoot: URL {
        URL(fileURLWithPath: environment.rootPrefix + "/var/mobile/Library/Cydia", isDirectory: true)
    }

    private var requests: URL { queueRoot.appendingPathComponent("requests", isDirectory: true) }
    private var results: URL { queueRoot.appendingPathComponent("results", isDirectory: true) }

    func run(operation: String, files: [String] = [], identifiers: [String] = []) async throws -> String {
        let requestID = UUID().uuidString

        var lines = ["operation=\(operation)"]
        for file in files {
            lines.append("file=\(file)")
        }
        for identifier in identifiers {
            lines.append("package=\(identifier)")
        }
        lines.append("id=\(requestID)")
        let payload = lines.joined(separator: "\n") + "\n"

        let requestURL = requests.appendingPathComponent("\(requestID).txt")
        let resultURL = results.appendingPathComponent("\(requestID).log")

        do {
            try payload.write(to: requestURL, atomically: true, encoding: .utf8)
        } catch {
            throw InstallerError.missingHelper
        }

        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if let data = try? Data(contentsOf: resultURL),
               let text = String(data: data, encoding: .utf8) {
                try? fileManager.removeItem(at: resultURL)
                try? fileManager.removeItem(at: requestURL)
                if text.contains("status=0") {
                    return text
                }
                throw InstallerError.commandFailed(text)
            }
        }

        try? fileManager.removeItem(at: requestURL)
        throw InstallerError.commandFailed("cydia-helper did not answer in time.")
    }
}
