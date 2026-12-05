//
//  InstalledView.swift
//  Cydia
//

import SwiftUI

struct InstalledView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var isShowingActivity = false

    private struct InstalledSection: Identifiable {
        var id: String
        var section: String
        var packages: [InstalledPackage]
    }

    private var filtered: [InstalledPackage] {
        let needle = query.trimmed.lowercased()
        guard !needle.isEmpty else { return model.installed }
        return model.installed.filter {
            $0.name.lowercased().contains(needle) || $0.identifier.lowercased().contains(needle)
        }
    }

    private var groups: [InstalledSection] {
        var order: [String] = []
        var map: [String: [InstalledPackage]] = [:]
        for item in filtered {
            if map[item.section] == nil {
                order.append(item.section)
            }
            map[item.section, default: []].append(item)
        }
        let sections = order.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return sections.map { section in
            InstalledSection(id: section, section: section, packages: map[section] ?? [])
        }
    }

    var body: some View {
        List {
            if model.installed.isEmpty {
                Section {
                    EmptyStateView(
                        symbol: "checkmark.seal",
                        title: "Nothing installed",
                        message: model.environment.isJailbroken
                            ? "Cydia could not read the package database at \(model.environment.statusPath ?? "/var/lib/dpkg/status")."
                            : "Cydia is sandboxed, so it cannot read the package database. Install its .deb on a jailbroken device to list installed packages."
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    updatesRow
                } header: {
                    Text("Updates")
                }

                if model.groupInstalledBySection {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.packages) { item in
                                InstalledRow(item: item)
                            }
                        } header: {
                            HStack {
                                Text(group.section)
                                Spacer()
                                Text("\(group.packages.count)")
                                    .monospacedDigit()
                            }
                        }
                    }
                } else {
                    Section {
                        ForEach(filtered) { item in
                            InstalledRow(item: item)
                        }
                    } header: {
                        Text("\(filtered.count) package\(filtered.count == 1 ? "" : "s")")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Installed")
        .searchable(text: $query, prompt: "Filter installed packages")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Menu {
                    Button {
                        model.groupInstalledBySection = false
                    } label: {
                        Label("Flat list by name", systemImage: model.groupInstalledBySection ? "list.bullet" : "checkmark")
                    }
                    Button {
                        model.groupInstalledBySection = true
                    } label: {
                        Label("Group by section", systemImage: model.groupInstalledBySection ? "checkmark" : "square.grid.2x2")
                    }
                } label: {
                    Image(systemName: model.groupInstalledBySection ? "square.grid.2x2" : "list.bullet")
                }
                .accessibilityLabel("Layout of installed packages")
            }

            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    isShowingActivity = true
                } label: {
                    Image(systemName: "notebook")
                }
                .accessibilityLabel("Activity")

                Button {
                    Task { await model.reloadInstalled() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload installed packages")
            }
        }
        .refreshable {
            await model.reloadInstalled()
        }
        .sheet(isPresented: $isShowingActivity) {
            ActivityView()
                .environmentObject(model)
        }
    }

    private var updatesRow: some View {
        let upgrades = model.availableUpgrades

        return Group {
            if upgrades.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(Theme.installed)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Everything is up to date")
                            .font(.callout.weight(.medium))
                        Text("Every installed package matches the newest version in your sources.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(.vertical, 2)
            } else {
                Button {
                    model.queueUpgrades()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundStyle(Theme.accent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Upgrade All")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(upgrades.count == 1
                                 ? "1 package is behind the newest version"
                                 : "\(upgrades.count) packages are behind the newest version")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text("\(upgrades.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.accent.opacity(0.13), in: Capsule())
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct InstalledRow: View {
    let item: InstalledPackage

    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            PackageIcon(url: nil, name: item.name, size: 36)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.body.weight(.medium))
                Text(item.identifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("\(item.version) · \(item.section)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let pinned = model.heldVersion(of: item.identifier) {
                    Text(model.newerVersion(for: item.identifier).map { "Held at \(pinned) · \($0) is available" } ?? "Held at \(pinned)")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
            }

            Spacer()

            Button {
                model.toggleHold(item.identifier)
            } label: {
                Image(systemName: model.isHeld(item.identifier) ? "pin.fill" : "pin")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(model.isHeld(item.identifier) ? Theme.accent : Color.secondary)
                    .padding(7)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isHeld(item.identifier)
                                 ? "Release the hold on \(item.name)"
                                 : "Hold \(item.name) at \(item.version)")
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                model.queueRemoval(item.identifier)
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
    }
}
