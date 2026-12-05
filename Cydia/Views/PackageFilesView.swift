//
//  PackageFilesView.swift
//  Cydia
//

import SwiftUI

/// What a local .deb will install, grouped by the top-level folders its data
/// archive carries, read before the package joins the queue.
struct PackageFilesView: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss

    @State private var entries: [DebFileEntry] = []
    @State private var isLoading = true
    @State private var error: String?

    private struct FolderSection: Identifiable {
        var id: String
        var folder: String
        var files: [DebFileEntry]
    }

    private var sections: [FolderSection] {
        var order: [String] = []
        var map: [String: [DebFileEntry]] = [:]

        for entry in entries {
            let folder = entry.path.components(separatedBy: "/").first ?? entry.path
            if map[folder] == nil {
                order.append(folder)
            }
            map[folder, default: []].append(entry)
        }

        return order.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { folder in
            FolderSection(
                id: folder,
                folder: folder,
                files: (map[folder] ?? []).sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
            )
        }
    }

    var body: some View {
        CompatNavigationStack {
            List {
                if isLoading {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading the package…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.clear)
                    }
                }

                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !isLoading, error == nil {
                    if sections.isEmpty {
                        Section {
                            EmptyStateView(
                                symbol: "folder",
                                title: "No files listed",
                                message: "This package's data archive is empty or lists no regular files."
                            )
                            .listRowBackground(Color.clear)
                        }
                    } else {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.files) { entry in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Image(systemName: "doc.text")
                                            .font(.caption)
                                            .foregroundStyle(Theme.accent)
                                        Text(entry.path)
                                            .font(.caption.monospaced())
                                            .lineLimit(2)
                                        Spacer(minLength: 8)
                                        Text(Format.bytes(entry.size))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(section.folder)
                                        .font(.callout.weight(.medium))
                                        .textCase(nil)
                                    Spacer()
                                    Text("\(section.files.count) file\(section.files.count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .textCase(nil)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }

                        Section {
                            EmptyView()
                        } footer: {
                            Text("Read from the package; nothing has been installed yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Package Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await load()
            }
        }
    }

    private func load() async {
        isLoading = true
        error = nil
        do {
            let location = url
            let found = try await Task.detached(priority: .userInitiated) {
                try DebArchive.files(at: location)
            }.value
            entries = found
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}
