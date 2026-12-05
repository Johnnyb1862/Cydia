//
//  LocalDebView.swift
//  Cydia
//

import SwiftUI

/// A .deb the user picked in Files, shown before it joins the queue: what its
/// control file says, and whether its dependencies can be resolved.
struct LocalDebView: View {
    let package: DebPackage
    var onQueue: () -> Void = {}

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingFiles = false

    private struct DependencyStatus {
        var name: String
        var resolved: String?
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

    private var unresolvedCount: Int {
        dependencyRows.filter { $0.resolved == nil }.count
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    header
                        .listRowBackground(Color.clear)
                }

                if model.localFiles[package.id] != nil {
                    Section {
                        Button {
                            isShowingFiles = true
                        } label: {
                            Label("View Files", systemImage: "folder")
                        }
                    } footer: {
                        Text("Lists what this package will install, read from its data archive.")
                    }
                }

                Section {
                    Button {
                        model.queueLocal(package)
                        onQueue()
                        dismiss()
                    } label: {
                        Label("Add to Queue", systemImage: "arrow.down.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } footer: {
                    Text(unresolvedCount == 0
                         ? "The queue resolves this file's dependencies against your loaded sources, then installs it with the rest."
                         : "\(unresolvedCount) dependenc\(unresolvedCount == 1 ? "y is" : "ies are") not in your loaded sources, so the queue will warn about it.")
                }

                Section("Description") {
                    Text(package.details.isEmpty ? package.summary : package.details)
                        .font(.callout)
                }

                if !dependencyRows.isEmpty {
                    Section("Dependencies") {
                        ForEach(dependencyRows.indices, id: \.self) { index in
                            let row = dependencyRows[index]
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
                }

                Section("Package") {
                    InfoRow(title: "Identifier", value: package.identifier, monospaced: true)
                    InfoRow(title: "Version", value: package.version, monospaced: true)
                    InfoRow(title: "Architecture", value: package.architecture, monospaced: true)
                    InfoRow(title: "Section", value: package.displaySection)
                    InfoRow(title: "File", value: "Picked in Files")
                    if let size = package.size {
                        InfoRow(title: "Size", value: Format.bytes(size))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Local Package")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $isShowingFiles) {
                if let url = model.localFiles[package.id] {
                    PackageFilesView(url: url)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            PackageIcon(url: nil, name: package.name, size: 64)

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
                    Text("Local .deb")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent.opacity(0.13), in: Capsule())
                }

                Text(package.displaySection)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 6)
    }
}
