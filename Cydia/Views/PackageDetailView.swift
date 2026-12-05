//
//  PackageDetailView.swift
//  Cydia
//

import SwiftUI

struct PackageDetailView: View {
    let package: DebPackage

    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL

    private struct DependencyStatus {
        var name: String
        var resolved: String?
    }

    private struct DepictionLink: Identifiable {
        var url: URL
        var id: String { url.absoluteString }
    }

    /// Pushes the source a package was published by, from its repository row.
    private struct RepositoryLink: Hashable {
        var source: RepoSource
    }

    @State private var depictionLink: DepictionLink?
    @State private var isPurchasing = false
    @State private var isShowingPurchase = false
    @State private var purchaseError: String?

    private var account: RepoAccount? {
        model.account(for: package.sourceID)
    }

    private var source: RepoSource? {
        model.source(for: package.sourceID)
    }

    private var installedVersion: String? {
        model.installedVersion(of: package.identifier)
    }

    private var isQueued: Bool {
        model.queue.contains { $0.identifier == package.identifier && $0.kind != .remove }
    }

    private var isHeld: Bool {
        model.isHeld(package.identifier)
    }

    private var heldVersion: String? {
        model.heldVersion(of: package.identifier)
    }

    private var newerVersion: String? {
        model.newerVersion(for: package.identifier)
    }

    private var failure: String? {
        model.failures[package.identifier]
    }

    private var failedAction: PlannedAction? {
        model.plan.actions.first { $0.identifier == package.identifier }
            ?? model.queue.first { $0.identifier == package.identifier }
    }

    private var dependencyRows: [DependencyStatus] {
        let groups = package.preDependencies + package.dependencies
        return groups.map { group in
            var resolved: String?
            for leaf in group.leaves {
                if let installed = model.installedVersion(of: leaf.name) {
                    resolved = "\(leaf.name) \(installed) is installed"
                    break
                }
                if let candidate = model.package(for: leaf.name) {
                    resolved = "\(leaf.name) \(candidate.version) will be installed"
                    break
                }
            }
            return DependencyStatus(name: group.raw, resolved: resolved)
        }
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
            }

            Section {
                actions
            } footer: {
                if isHeld {
                    Text("Release the hold to install an update.")
                }
            }

            if let account, let price = package.price?.trimmed, !price.isEmpty, installedVersion == nil {
                Section {
                    Button {
                        buy()
                    } label: {
                        if isPurchasing {
                            ProgressView()
                        } else {
                            Label("Buy for \(price)", systemImage: "cart")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isPurchasing)
                } footer: {
                    Text("Signed in to \(account.name). What you buy downloads and joins the queue.")
                }
            }

            if let purchaseError {
                Section {
                    Label(purchaseError, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let failure, let failedAction {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Task { await model.retry(failedAction) }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                } header: {
                    Text("Last Attempt")
                }
            }

            Section("Description") {
                Text(package.details.isEmpty ? package.summary : package.details)
                    .font(.callout)
                    .foregroundStyle(.primary)
            }

            if !dependencyRows.isEmpty {
                Section("Dependencies") {
                    ForEach(dependencyRows.indices, id: \.self) { index in
                        dependencyRow(dependencyRows[index])
                    }
                }
            }

            Section("Package") {
                InfoRow(title: "Identifier", value: package.identifier, monospaced: true)
                InfoRow(title: "Version", value: package.version, monospaced: true)
                InfoRow(title: "Architecture", value: package.architecture, monospaced: true)
                InfoRow(title: "Section", value: package.displaySection)
                if let size = package.size {
                    InfoRow(title: "Download", value: Format.bytes(size))
                }
                if let installedSize = package.installedSize {
                    InfoRow(title: "Installed Size", value: Format.bytes(installedSize))
                }
                if let maintainer = package.maintainer, !maintainer.trimmed.isEmpty {
                    InfoRow(title: "Maintainer", value: maintainer)
                }
                if let author = package.author, !author.trimmed.isEmpty, author != package.maintainer {
                    InfoRow(title: "Author", value: author)
                }
                if let source {
                    CompatNavigationLink(value: RepositoryLink(source: source)) {
                        HStack {
                            Text("Repository")
                            Spacer(minLength: 12)
                            Text(source.name)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } destination: {
                        SourceDetailView(source: source)
                    }
                } else {
                    InfoRow(title: "Repository", value: "No longer loaded")
                }
            }

            if let depiction = package.depictionURL.flatMap(URL.init(string:)) {
                Section {
                    Button {
                        depictionLink = DepictionLink(url: depiction)
                    } label: {
                        Label("View Depiction", systemImage: "doc.text")
                    }
                }
            }

            if let homepage = package.homepageURL.flatMap(URL.init(string:)) {
                Section {
                    Button {
                        openURL(homepage)
                    } label: {
                        Label("Open Homepage", systemImage: "link")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .compatDestination(for: RepositoryLink.self) { link in
            SourceDetailView(source: link.source)
        }
        .navigationTitle(package.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareButton(items: [package.identifier]) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share package identifier")
            }
        }
        .sheet(item: $depictionLink) { link in
            DepictionView(url: link.url)
        }
        .sheet(isPresented: $isShowingPurchase) {
            if let purchaseURL, let account {
                WebPurchaseView(url: purchaseURL, cookies: account.cookies) { remote in
                    handleDownload(remote)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            PackageIcon(url: model.iconURL(for: package), name: package.name, size: 64)

            VStack(alignment: .leading, spacing: 6) {
                Text(package.name)
                    .font(.title3.bold())
                Text(package.identifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Text(package.version)
                        .font(.caption.monospaced())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill), in: Capsule())

                    if let installed = installedVersion {
                        Text(installed == package.version ? "Installed" : "Installed \(installed)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.installed)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.installed.opacity(0.13), in: Capsule())
                    }
                }

                Text(package.displaySection)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let pinned = heldVersion {
                    Text(newerVersion.map { "Held at \(pinned) · \($0) is available" } ?? "Held at \(pinned)")
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                }
            }

            Spacer()

            if installedVersion != nil {
                Button {
                    model.toggleHold(package.identifier)
                } label: {
                    Image(systemName: isHeld ? "pin.fill" : "pin")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isHeld ? Theme.accent : Color.secondary)
                        .padding(8)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isHeld ? "Release the hold" : "Hold at the installed version")
            }
        }
        .padding(.vertical, 6)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                if isQueued {
                    model.isQueuePresented = true
                } else {
                    model.queueInstall(package)
                }
            } label: {
                Label(title, systemImage: isQueued ? "checkmark.circle" : "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isHeld)

            if installedVersion != nil {
                Button(role: .destructive) {
                    model.queueRemoval(package.identifier)
                } label: {
                    Label("Remove", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(.vertical, 2)
    }

    private var title: String {
        if isQueued { return "In Queue · Review" }
        if isHeld { return "Held at \(heldVersion ?? package.version)" }
        guard let installed = installedVersion else { return "Get" }
        if installed == package.version { return "Reinstall" }
        return "Update to \(package.version)"
    }

    private var purchaseURL: URL? {
        package.depictionURL.flatMap(URL.init(string:)) ?? source?.baseURL
    }

    private func buy() {
        purchaseError = nil
        guard let account else { return }

        if !account.cookies.isEmpty, purchaseURL != nil {
            isShowingPurchase = true
            return
        }

        isPurchasing = true
        Task {
            do {
                try await model.purchase(package)
                model.queueInstall(package)
            } catch {
                purchaseError = error.localizedDescription
            }
            isPurchasing = false
        }
    }

    private func handleDownload(_ remote: URL) {
        guard let account else { return }
        Task {
            do {
                try await model.download(with: account.cookies, remote, for: package)
                model.queueInstall(package)
            } catch {
                purchaseError = error.localizedDescription
            }
        }
    }

    private func dependencyRow(_ row: DependencyStatus) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: row.resolved == nil ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 15))
                .foregroundStyle(row.resolved == nil ? Theme.warning : Theme.installed)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.callout.monospaced())
                Text(row.resolved ?? "Not installed, and no loaded source provides it")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
