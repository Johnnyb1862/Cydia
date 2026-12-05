//
//  ChangesView.swift
//  Cydia
//

import SwiftUI

struct ChangesView: View {
    @EnvironmentObject private var model: AppModel

    private struct ChangeGroup: Identifiable {
        var id: String
        var name: String
        var changes: [PackageChange]
    }

    private var grouped: [ChangeGroup] {
        var order: [String] = []
        var map: [String: [PackageChange]] = [:]
        for change in model.changes {
            if map[change.sourceName] == nil {
                order.append(change.sourceName)
            }
            map[change.sourceName, default: []].append(change)
        }
        return order.map { name in
            ChangeGroup(id: name, name: name, changes: map[name] ?? [])
        }
    }

    var body: some View {
        List {
            if model.changes.isEmpty {
                Section {
                    EmptyStateView(
                        symbol: "clock",
                        title: "No changes yet",
                        message: "Once a source has been refreshed twice, new versions of its packages appear here."
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(grouped) { group in
                    Section {
                        ForEach(group.changes) { change in
                            CompatNavigationLink(value: change.identifier) {
                                ChangeRow(change: change)
                            } destination: {
                                if let package = model.package(for: change.identifier) {
                                    PackageDetailView(package: package)
                                } else {
                                    EmptyStateView(
                                        symbol: "questionmark.circle",
                                        title: "Package unavailable",
                                        message: "\(change.identifier) is no longer published by its source."
                                    )
                                }
                            }
                        }
                    } header: {
                        Text(group.name)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Changes")
        .compatDestination(for: String.self) { identifier in
            if let package = model.package(for: identifier) {
                PackageDetailView(package: package)
            } else {
                EmptyStateView(
                    symbol: "questionmark.circle",
                    title: "Package unavailable",
                    message: "\(identifier) is no longer published by its source."
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Refresh every source")
            }
        }
        .refreshable {
            await model.refreshAll()
        }
    }
}

struct ChangeRow: View {
    let change: PackageChange

    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PackageIcon(
                url: model.source(for: change.sourceID)?.imageURL,
                name: change.name,
                size: 34
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(change.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(change.section)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(change.oldVersion) → \(change.newVersion)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                Text("Seen \(Format.relative(change.detectedAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}
