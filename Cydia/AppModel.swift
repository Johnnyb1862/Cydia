//
//  AppModel.swift
//  Cydia
//

import Foundation
import SwiftUI

enum InstalledFilter: String, CaseIterable, Hashable {
    case all
    case installed
    case notInstalled

    var title: String {
        switch self {
        case .all:
            return "Any state"
        case .installed:
            return "Installed"
        case .notInstalled:
            return "Not installed"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var sources: [RepoSource] = []
    @Published private(set) var packages: [UUID: [DebPackage]] = [:]
    @Published private(set) var available: [String: DebPackage] = [:]
    @Published private(set) var installed: [InstalledPackage] = []
    @Published private(set) var changes: [PackageChange] = []
    @Published private(set) var queue: [PlannedAction] = [] {
        didSet {
            cache.saveQueue(queue)
        }
    }
    @Published private(set) var plan = InstallPlan()
    @Published private(set) var errors: [UUID: String] = [:]
    @Published private(set) var refreshing: Set<UUID> = []
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var installLog: [String] = []
    @Published private(set) var isInstalling = false
    @Published var isQueuePresented = false
    @Published var environment = JailbreakEnvironment.detect()

    /// Search filters, kept between visits. A source is stored by its id, so a
    /// refreshed name does not change which source is chosen.
    @Published var searchSource: String? = UserDefaults.standard.string(forKey: "searchSource") {
        didSet {
            if let searchSource {
                UserDefaults.standard.set(searchSource, forKey: "searchSource")
            } else {
                UserDefaults.standard.removeObject(forKey: "searchSource")
            }
        }
    }

    @Published var searchSection: String? = UserDefaults.standard.string(forKey: "searchSection") {
        didSet {
            if let searchSection {
                UserDefaults.standard.set(searchSection, forKey: "searchSection")
            } else {
                UserDefaults.standard.removeObject(forKey: "searchSection")
            }
        }
    }

    @Published var searchState: InstalledFilter = InstalledFilter(rawValue: UserDefaults.standard.string(forKey: "searchState") ?? "") ?? .all {
        didSet {
            UserDefaults.standard.set(searchState.rawValue, forKey: "searchState")
        }
    }

    /// The last five queries whose results were opened, kept between visits.
    @Published private(set) var recentSearches: [String] = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? [] {
        didSet {
            UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
        }
    }

    /// Whether the Installed list groups its rows by section; kept between visits.
    @Published var groupInstalledBySection: Bool = UserDefaults.standard.bool(forKey: "groupInstalledBySection") {
        didSet {
            UserDefaults.standard.set(groupInstalledBySection, forKey: "groupInstalledBySection")
        }
    }

    /// .deb files picked from the Files app, by package id, so the queue
    /// installs them instead of downloading them.
    @Published private(set) var localFiles: [String: URL] = [:]

    /// The version each held package is pinned at, by identifier, kept between
    /// visits so a waiting update can be named.
    @Published private(set) var held: [String: String] = UserDefaults.standard.dictionary(forKey: "heldPackages") as? [String: String] ?? [:] {
        didSet {
            UserDefaults.standard.set(held, forKey: "heldPackages")
        }
    }

    /// The .deb files Cydia has saved in its Downloads folder.
    @Published private(set) var savedFiles: [SavedDebFile] = []

    /// The error the last attempt at a queue entry reported, by package
    /// identifier, so the entry can be tried again.
    @Published private(set) var failures: [String: String] = [:]

    /// What Cydia has installed, upgraded and removed, newest first.
    @Published private(set) var activity: [ActivityEntry] = []

    /// Which changes the Activity list shows; kept between visits.
    @Published var activityFilter: ActivityFilter = ActivityFilter(rawValue: UserDefaults.standard.string(forKey: "activityFilter") ?? "") ?? .all {
        didSet {
            UserDefaults.standard.set(activityFilter.rawValue, forKey: "activityFilter")
        }
    }

    /// What was dropped from the queue when it was restored, until dismissed.
    @Published private(set) var queueNotice: String?

    /// Signed-in accounts on the repositories whose account API Cydia uses,
    /// by the repository's id, kept between visits.
    @Published private(set) var accounts: [String: RepoAccount] = [:]

    private let cache = RepoCache.shared
    private let installer = Installer.shared
    private let defaults = UserDefaults.standard
    private var didStart = false

    var isRefreshing: Bool { !refreshing.isEmpty }

    var allPackages: [DebPackage] {
        sources.flatMap { packages[$0.id] ?? [] }
    }

    var cacheDescription: String {
        Format.bytes(Int(cache.diskUsage()))
    }

    // MARK: - Lifecycle

    func start() async {
        guard !didStart else { return }
        didStart = true
        environment = JailbreakEnvironment.detect()
        let storedQueue = cache.loadQueue() ?? []

        if let cachedSources = cache.loadSources(), !cachedSources.isEmpty {
            sources = cachedSources
        } else {
            sources = RepoSource.defaults
            cache.saveSources(sources)
        }

        for source in sources {
            if let cachedPackages = cache.loadPackages(source.id) {
                packages[source.id] = cachedPackages
            }
        }

        changes = cache.loadChanges() ?? []
        activity = cache.loadActivity() ?? []
        accounts = cache.loadAccounts() ?? [:]
        rebuildAvailable()
        await reloadInstalled()
        reloadSavedFiles()

        if defaults.object(forKey: "refreshOnLaunch") == nil {
            defaults.set(true, forKey: "refreshOnLaunch")
        }
        let empty = packages.values.allSatisfy { $0.isEmpty }
        if defaults.bool(forKey: "refreshOnLaunch") || empty {
            await refreshAll()
        }

        restoreQueue(storedQueue)
    }

    /// Brings the queue back from the last visit, rebuilt against the sources
    /// and installed packages loaded now, dropping what is no longer available.
    private func restoreQueue(_ stored: [PlannedAction]) {
        guard !stored.isEmpty else { return }

        var rebuilt: [PlannedAction] = []
        var dropped: [String] = []

        for action in stored {
            if action.kind == .remove {
                if installedVersion(of: action.identifier) != nil {
                    rebuilt.append(PlannedAction(kind: .remove, identifier: action.identifier, package: nil, reason: "Requested"))
                } else {
                    dropped.append(action.identifier)
                }
                continue
            }

            guard let identifier = action.package?.identifier, !identifier.isEmpty else {
                dropped.append(action.identifier)
                continue
            }
            guard let package = available[identifier] else {
                dropped.append(identifier)
                continue
            }
            rebuilt.append(PlannedAction(kind: .install, identifier: package.identifier, package: package, reason: "Requested"))
        }

        queue = rebuilt
        rebuildPlan()

        if !dropped.isEmpty {
            let names = dropped.prefix(3).joined(separator: ", ")
            let rest = dropped.count > 3 ? " and \(dropped.count - 3) more" : ""
            queueNotice = "Dropped from the queue: \(names)\(rest). They are no longer available."
            installLog.append(queueNotice ?? "")
        }
    }

    func clearQueueNotice() {
        queueNotice = nil
    }

    // MARK: - Refreshing

    func refreshAll() async {
        let targets = sources
        await withTaskGroup(of: Void.self) { group in
            for source in targets {
                group.addTask { await self.refresh(source) }
            }
        }
        lastRefresh = Date()
    }

    func refresh(_ source: RepoSource) async {
        guard !refreshing.contains(source.id) else { return }
        refreshing.insert(source.id)
        errors[source.id] = nil
        defer { refreshing.remove(source.id) }

        guard let url = source.baseURL else {
            errors[source.id] = "That source has an invalid address."
            return
        }

        do {
            let snapshot = try await RepoService.load(url: url, existing: source)
            var updated = snapshot.source
            updated.id = source.id
            updated.lastRefresh = Date()
            updated.packageCount = snapshot.packages.count

            if let index = sources.firstIndex(where: { $0.id == source.id }) {
                sources[index] = updated
            } else {
                sources.append(updated)
            }

            packages[source.id] = snapshot.packages
            cache.saveSources(sources)
            cache.savePackages(snapshot.packages, for: source.id)
            detectChanges(newPackages: snapshot.packages, source: updated)
            rebuildAvailable()
            rebuildPlan()
            lastRefresh = Date()
        } catch {
            errors[source.id] = error.localizedDescription
        }
    }

    // MARK: - Sources

    @discardableResult
    func addSource(_ text: String) async throws -> RepoSource {
        guard let normalized = RepoSource.normalize(text), let url = URL(string: normalized) else {
            throw RepoServiceError.message("That is not a valid repository address.")
        }
        if sources.contains(where: { $0.url == normalized }) {
            throw RepoServiceError.message("That source is already in your list.")
        }

        let placeholder = RepoSource(url: normalized, name: url.host() ?? normalized)
        let snapshot = try await RepoService.load(url: url, existing: placeholder)
        let source = snapshot.source

        sources.append(source)
        packages[source.id] = snapshot.packages
        cache.saveSources(sources)
        cache.savePackages(snapshot.packages, for: source.id)
        rebuildAvailable()
        rebuildPlan()
        return source
    }

    func removeSources(at offsets: IndexSet) {
        let removed = offsets.compactMap { index in sources.indices.contains(index) ? sources[index] : nil }
        sources.remove(atOffsets: offsets)
        for source in removed {
            packages[source.id] = nil
            errors[source.id] = nil
            changes.removeAll { $0.sourceID == source.id }
        }
        cache.saveSources(sources)
        cache.saveChanges(changes)
        rebuildAvailable()
        rebuildPlan()
    }

    func resetSources() async {
        sources = RepoSource.defaults
        packages = [:]
        changes = []
        errors = [:]
        cache.saveSources(sources)
        cache.saveChanges(changes)
        rebuildAvailable()
        rebuildPlan()
        await refreshAll()
    }

    func clearCaches() {
        cache.clearIndexes()
        for source in sources {
            packages[source.id] = nil
        }
        rebuildAvailable()
        rebuildPlan()
    }

    // MARK: - Recent searches

    /// Puts a query at the front of the recent searches, without duplicates
    /// and never more than five of them.
    func rememberSearch(_ text: String) {
        let trimmed = text.trimmed
        guard trimmed.count >= 2 else { return }
        var list = recentSearches.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        recentSearches = Array(list.prefix(5))
    }

    func clearRecentSearches() {
        recentSearches = []
    }

    // MARK: - Lookups

    func packages(for id: UUID) -> [DebPackage] {
        packages[id] ?? []
    }

    /// One listing per package: where a list carries several versions, only the
    /// newest one is kept, so a tweak does not appear once per version.
    func newest(_ packages: [DebPackage]) -> [DebPackage] {
        var best: [String: DebPackage] = [:]
        var order: [String] = []

        for package in packages {
            if let existing = best[package.identifier] {
                if DebianVersion.compare(package.version, existing.version) > 0 {
                    best[package.identifier] = package
                }
            } else {
                order.append(package.identifier)
                best[package.identifier] = package
            }
        }

        return order.compactMap { best[$0] }
    }

    func source(for id: UUID) -> RepoSource? {
        sources.first { $0.id == id }
    }

    func cacheSize(for id: UUID) -> Int64 {
        cache.indexSize(for: id)
    }

    // MARK: - Saved files

    var savedFilesSize: String {
        Format.bytes(Int(savedFiles.reduce(0) { $0 + $1.size }))
    }

    func reloadSavedFiles() {
        savedFiles = installer.savedFiles()
    }

    /// Deletes one saved .deb, dropping its local file entry and any queued
    /// action that was waiting to install it.
    func deleteSaved(_ file: SavedDebFile) {
        let path = file.url.standardizedFileURL.path
        let affected = localFiles.filter { $0.value.standardizedFileURL.path == path }.map(\.key)

        installer.delete(file)

        for key in affected {
            localFiles.removeValue(forKey: key)
        }
        if !affected.isEmpty {
            queue.removeAll { action in
                guard let package = action.package else { return false }
                return affected.contains(package.id)
            }
            rebuildPlan()
        }

        reloadSavedFiles()
    }

    /// Deletes every saved .deb, along with the queue entries waiting on them.
    func deleteAllSavedFiles() {
        let files = savedFiles
        guard !files.isEmpty else { return }

        let paths = Set(files.map { $0.url.standardizedFileURL.path })
        let affected = localFiles.filter { paths.contains($0.value.standardizedFileURL.path) }.map(\.key)

        for file in files {
            installer.delete(file)
        }
        for key in affected {
            localFiles.removeValue(forKey: key)
        }
        if !affected.isEmpty {
            queue.removeAll { action in
                guard let package = action.package else { return false }
                return affected.contains(package.id)
            }
            rebuildPlan()
        }

        reloadSavedFiles()
    }

    func package(for identifier: String) -> DebPackage? {
        available[identifier]
    }

    /// A package's own picture, or the one its source publishes, so a listing
    /// shows the source's image where the package carries none.
    func iconURL(for package: DebPackage) -> URL? {
        if let icon = package.iconURL.flatMap(URL.init(string:)) {
            return icon
        }
        return source(for: package.sourceID)?.imageURL
    }

    // MARK: - Accounts

    func account(for sourceID: UUID) -> RepoAccount? {
        accounts[sourceID.uuidString]
    }

    @discardableResult
    func signIn(to source: RepoSource, username: String, password: String) async throws -> RepoAccount {
        let account = try await RepoAccountAPI.signIn(to: source, username: username, password: password)
        accounts[source.id.uuidString] = account
        cache.saveAccounts(accounts)
        installLog.append("Signed in to \(source.name).")
        return account
    }

    func signOut(of source: RepoSource) {
        accounts[source.id.uuidString] = nil
        cache.saveAccounts(accounts)
    }

    /// Keeps the cookies a web sign-in left on the repository's site, so the
    /// purchases made there need no account API.
    @discardableResult
    func signIn(to source: RepoSource, cookies: [String: String]) -> RepoAccount {
        let account = RepoAccount(
            sourceID: source.id,
            name: source.name,
            username: source.displayHost,
            token: "",
            refreshToken: nil,
            expiresAt: nil,
            signedInAt: Date(),
            cookies: cookies
        )
        accounts[source.id.uuidString] = account
        cache.saveAccounts(accounts)
        installLog.append("Signed in to \(source.name).")
        return account
    }

    /// Downloads a file the repository's site offered, sending the cookies the
    /// web sign-in left, and keeps it for the queue.
    @discardableResult
    func download(with cookies: [String: String], _ remote: URL, for package: DebPackage) async throws -> URL {
        let header = cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        let response = try await HTTPClient.shared.get(
            remote,
            timeout: 90,
            headers: header.isEmpty ? [:] : ["Cookie": header]
        )
        guard response.isSuccess else {
            throw HTTPError.badStatus(response.statusCode, remote)
        }

        var name = "\(package.identifier)_\(package.version).deb"
        name = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        let destination = installer.downloadsDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        try response.data.write(to: destination, options: .atomic)

        localFiles[package.id] = destination
        return destination
    }

    /// Buys a package through its repository's account API, saves the
    /// downloaded .deb and returns its address, ready for the queue.
    @discardableResult
    func purchase(_ package: DebPackage) async throws -> URL {
        guard let source = source(for: package.sourceID) else {
            throw RepoAccountError.unsupported(package.name)
        }
        guard let account = account(for: source.id) else {
            throw RepoAccountError.notSignedIn
        }

        installLog.append("Purchasing \(package.name)…")
        let remote = try await RepoAccountAPI.purchase(package, source: source, account: account)

        let response = try await HTTPClient.shared.get(remote, timeout: 90)
        guard response.isSuccess else {
            throw HTTPError.badStatus(response.statusCode, remote)
        }

        var name = "\(package.identifier)_\(package.version).deb"
        name = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        let destination = installer.downloadsDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        try response.data.write(to: destination, options: .atomic)

        localFiles[package.id] = destination
        installLog.append("Purchased \(package.name).")
        return destination
    }

    func installedVersion(of identifier: String) -> String? {
        if let match = installed.first(where: { $0.identifier == identifier }) {
            return match.version
        }
        if let provider = installed.first(where: { $0.provided.contains(identifier) }) {
            return provider.version
        }
        return nil
    }

    func isHeld(_ identifier: String) -> Bool {
        held[identifier] != nil
    }

    func heldVersion(of identifier: String) -> String? {
        held[identifier]
    }

    /// The version a held package could move to, when a loaded source has one.
    func newerVersion(for identifier: String) -> String? {
        guard let pinned = held[identifier], let candidate = available[identifier] else { return nil }
        guard DebianVersion.compare(pinned, candidate.version) < 0 else { return nil }
        return candidate.version
    }

    /// Pins an installed package at its current version, or releases it. A held
    /// package stays out of Upgrade All and out of the queue.
    func toggleHold(_ identifier: String) {
        if held[identifier] != nil {
            held[identifier] = nil
            return
        }
        guard let version = installedVersion(of: identifier) else { return }
        held[identifier] = version
        queue.removeAll { $0.identifier == identifier }
        rebuildPlan()
    }

    /// Installed packages whose loaded sources publish a newer version.
    var availableUpgrades: [DebPackage] {
        var result: [DebPackage] = []
        for item in installed {
            guard held[item.identifier] == nil else { continue }
            guard let candidate = available[item.identifier],
                  DebianVersion.compare(item.version, candidate.version) < 0 else {
                continue
            }
            result.append(candidate)
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Fills the queue with the newest version of every installed package that
    /// is behind, leaving the ones already up to date alone.
    func queueUpgrades() {
        let upgrades = availableUpgrades
        guard !upgrades.isEmpty else { return }

        for package in upgrades {
            if queue.contains(where: {
                $0.identifier == package.identifier && $0.kind != .remove && $0.package?.version == package.version
            }) {
                continue
            }
            let previous = installedVersion(of: package.identifier) ?? "installed"
            queue.removeAll { $0.identifier == package.identifier }
            queue.append(PlannedAction(
                kind: .upgrade,
                identifier: package.identifier,
                package: package,
                reason: "Update from \(previous)"
            ))
        }

        rebuildPlan()
        isQueuePresented = true
    }

    func reloadInstalled() async {
        var list = installer.readStatus(environment: environment)
        let local = cache.loadInstalled() ?? []
        for item in local where !list.contains(where: { $0.identifier == item.identifier }) {
            list.append(item)
        }
        installed = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if !list.isEmpty {
            let installedIDs = Set(list.map(\.identifier))
            held = held.filter { installedIDs.contains($0.key) }
        }
    }

    // MARK: - Changes

    private func detectChanges(newPackages: [DebPackage], source: RepoSource) {
        let known = cache.loadKnownVersions(source.id) ?? [:]
        var fresh: [PackageChange] = []
        for package in newPackages {
            if let old = known[package.identifier], old != package.version {
                fresh.append(PackageChange(
                    identifier: package.identifier,
                    name: package.name,
                    section: package.displaySection,
                    oldVersion: old,
                    newVersion: package.version,
                    sourceID: source.id,
                    sourceName: source.name,
                    detectedAt: Date()
                ))
            }
        }

        var combined = changes.filter { change in !fresh.contains(where: { $0.id == change.id }) }
        combined.insert(contentsOf: fresh, at: 0)
        changes = Array(combined.prefix(400))
        cache.saveChanges(changes)

        var versions: [String: String] = [:]
        for package in newPackages {
            versions[package.identifier] = package.version
        }
        cache.saveKnownVersions(versions, for: source.id)
    }

    // MARK: - Queue

    func queueInstall(_ package: DebPackage) {
        guard held[package.identifier] == nil else { return }
        failures[package.identifier] = nil
        if queue.contains(where: {
            $0.kind != .remove && $0.identifier == package.identifier && $0.package?.version == package.version
        }) {
            return
        }
        queue.removeAll { $0.identifier == package.identifier }
        queue.append(PlannedAction(kind: .install, identifier: package.identifier, package: package, reason: "Requested"))
        rebuildPlan()
        isQueuePresented = true
    }

    func queueRemoval(_ identifier: String) {
        guard installedVersion(of: identifier) != nil else { return }
        failures[identifier] = nil
        if queue.contains(where: { $0.kind == .remove && $0.identifier == identifier }) {
            return
        }
        queue.removeAll { $0.identifier == identifier }
        queue.append(PlannedAction(kind: .remove, identifier: identifier, package: nil, reason: "Requested"))
        rebuildPlan()
        isQueuePresented = true
    }

    func queueLocal(_ package: DebPackage) {
        guard held[package.identifier] == nil else { return }
        failures[package.identifier] = nil
        if queue.contains(where: {
            $0.identifier == package.identifier && $0.kind != .remove && $0.package?.version == package.version
        }) {
            return
        }
        queue.removeAll { $0.identifier == package.identifier }
        queue.append(PlannedAction(kind: .install, identifier: package.identifier, package: package, reason: "Local .deb"))
        rebuildPlan()
    }

    /// Reads a .deb picked in Files, keeps a copy so the helper can install it
    /// later, and returns the package its control file describes.
    func importLocalDeb(at url: URL) throws -> DebPackage {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let fields = try DebArchive.controlFields(at: url)
        guard let identifier = fields["Package"]?.trimmed, !identifier.isEmpty,
              let version = fields["Version"]?.trimmed, !version.isEmpty else {
            throw DebArchiveError.missingControl
        }

        var name = "\(identifier)_\(version).deb"
        name = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: " ", with: "_")

        let destination = installer.downloadsDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: url, to: destination)

        let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let package = try DebArchive.readPackage(at: destination, size: size)
        localFiles[package.id] = destination
        return package
    }

    func dequeue(_ action: PlannedAction) {
        queue.removeAll { $0.identifier == action.identifier }
        failures[action.identifier] = nil
        rebuildPlan()
    }

    func clearQueue() {
        queue = []
        plan = InstallPlan()
        failures = [:]
    }

    private func rebuildAvailable() {
        var index: [String: DebPackage] = [:]
        for source in sources {
            for package in packages[source.id] ?? [] {
                if let existing = index[package.identifier] {
                    if DebianVersion.compare(package.version, existing.version) > 0 {
                        index[package.identifier] = package
                    }
                } else {
                    index[package.identifier] = package
                }
            }
        }

        let snapshot = Array(index.values)
        for package in snapshot {
            for name in DependencyParser.leafNames(package.providesRaw) where index[name] == nil {
                index[name] = package
            }
        }
        available = index
    }

    private func rebuildPlan() {
        var installedMap: [String: String] = [:]
        for item in installed {
            installedMap[item.identifier] = item.version
            for provided in item.provided where installedMap[provided] == nil {
                installedMap[provided] = item.version
            }
        }

        let targets = queue.compactMap { $0.kind == .remove ? nil : $0.package }
        let removals = queue.filter { $0.kind == .remove }.map(\.identifier)
        plan = DependencyResolver.resolve(
            targets: targets,
            removals: removals,
            context: ResolutionContext(
                installed: installedMap,
                available: available,
                rootless: environment.isRootless
            )
        )
    }

    // MARK: - Installing

    func runQueue() async {
        guard !isInstalling, !plan.actions.isEmpty else { return }
        isInstalling = true
        defer { isInstalling = false }

        let actions = plan.actions
        var remaining: [PlannedAction] = []

        for action in actions {
            do {
                try await perform(action)
                queue.removeAll { $0.identifier == action.identifier }
                failures[action.identifier] = nil
            } catch {
                failures[action.identifier] = error.localizedDescription
                installLog.append("\(action.package?.name ?? action.identifier): \(error.localizedDescription)")
                remaining.append(action)
            }
        }

        await reloadInstalled()

        if remaining.isEmpty {
            queue = []
            plan = InstallPlan()
            installLog.append("Done.")
            isQueuePresented = false
        } else {
            rebuildPlan()
            installLog.append("\(remaining.count) entr\(remaining.count == 1 ? "y" : "ies") still need attention.")
        }
    }

    /// Runs one queue entry on its own again, through the same resolver,
    /// download and helper, and keeps it queued when it fails again.
    func retry(_ action: PlannedAction) async {
        guard !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }

        var installedMap: [String: String] = [:]
        for item in installed {
            installedMap[item.identifier] = item.version
            for provided in item.provided where installedMap[provided] == nil {
                installedMap[provided] = item.version
            }
        }

        let context = ResolutionContext(
            installed: installedMap,
            available: available,
            rootless: environment.isRootless
        )

        let retryPlan: InstallPlan
        if action.kind == .remove {
            retryPlan = DependencyResolver.resolve(targets: [], removals: [action.identifier], context: context)
        } else if let package = action.package {
            retryPlan = DependencyResolver.resolve(targets: [package], removals: [], context: context)
        } else {
            return
        }

        var remaining: [PlannedAction] = []
        for step in retryPlan.actions {
            do {
                try await perform(step)
                queue.removeAll { $0.identifier == step.identifier }
                failures[step.identifier] = nil
            } catch {
                failures[step.identifier] = error.localizedDescription
                installLog.append("\(step.package?.name ?? step.identifier): \(error.localizedDescription)")
                remaining.append(step)
            }
        }

        await reloadInstalled()

        if remaining.isEmpty {
            queue.removeAll { $0.identifier == action.identifier }
            failures[action.identifier] = nil
        }

        rebuildPlan()
        if queue.isEmpty {
            isQueuePresented = false
        }
    }

    /// One entry of the plan: removes one package, or downloads one .deb and
    /// installs it before the next entry is tried.
    private func perform(_ action: PlannedAction) async throws {
        if action.kind == .remove {
            installLog.append("Removing \(action.identifier)…")
            let output = try await installer.remove([action.identifier], environment: environment)
            if !output.trimmed.isEmpty {
                installLog.append(output)
            }
            clearRecord(action.identifier)
            return
        }

        guard let package = action.package else { return }

        let file: URL
        if let local = localFiles[package.id] {
            installLog.append("Using \(local.lastPathComponent)…")
            file = local
        } else {
            guard let base = source(for: package.sourceID)?.baseURL else {
                throw RepoServiceError.message("\(package.name)'s source is no longer loaded.")
            }
            installLog.append("Downloading \(package.name) \(package.version)…")
            file = try await installer.download(package, base: base)
        }

        installLog.append("Installing \(package.name) \(package.version)…")
        let output = try await installer.install([file], environment: environment)
        if !output.trimmed.isEmpty {
            installLog.append(output)
        }
        record(package)
    }

    private func record(_ package: DebPackage) {
        let previous = installedVersion(of: package.identifier)

        var local = cache.loadInstalled() ?? []
        local.removeAll { $0.identifier == package.identifier }
        local.append(InstalledPackage(
            identifier: package.identifier,
            name: package.name,
            version: package.version,
            section: package.displaySection,
            provided: DependencyParser.leafNames(package.providesRaw),
            installedAt: Date(),
            sourceName: package.sourceID == DebArchive.sourceID ? "Local .deb" : source(for: package.sourceID)?.name
        ))
        cache.saveInstalled(local)

        let action: ActivityEntry.Action
        var previousVersion: String?
        if let previous, DebianVersion.compare(previous, package.version) < 0 {
            action = .upgraded
            previousVersion = previous
        } else {
            action = .installed
        }

        log(ActivityEntry(
            identifier: package.identifier,
            name: package.name,
            version: package.version,
            previousVersion: previousVersion,
            action: action,
            date: Date(),
            section: package.displaySection
        ))
    }

    private func clearRecord(_ identifier: String) {
        if let item = installed.first(where: { $0.identifier == identifier }) {
            log(ActivityEntry(
                identifier: identifier,
                name: item.name,
                version: item.version,
                previousVersion: nil,
                action: .removed,
                date: Date(),
                section: item.section
            ))
        }

        var local = cache.loadInstalled() ?? []
        local.removeAll { $0.identifier == identifier }
        cache.saveInstalled(local)
        if held[identifier] != nil {
            held[identifier] = nil
        }
    }

    private func log(_ entry: ActivityEntry) {
        var list = activity
        list.insert(entry, at: 0)
        if list.count > 300 {
            list = Array(list.prefix(300))
        }
        activity = list
        cache.saveActivity(activity)
    }

    func reloadActivity() {
        activity = cache.loadActivity() ?? []
    }

    func downloadQueue() async {
        guard !isInstalling, !plan.installs.isEmpty else { return }
        isInstalling = true
        installLog = []
        defer { isInstalling = false }

        do {
            for action in plan.installs {
                guard let package = action.package else { continue }

                if let local = localFiles[package.id] {
                    installLog.append("\(local.lastPathComponent) is already saved.")
                    continue
                }

                guard let base = source(for: package.sourceID)?.baseURL else { continue }
                installLog.append("Downloading \(package.name) \(package.version)…")
                let file = try await installer.download(package, base: base)
                installLog.append("Saved \(file.lastPathComponent)")
            }
            installLog.append("The files are in the Files app under Cydia › Downloads.")
        } catch {
            installLog.append(error.localizedDescription)
        }
    }
}
