//
//  SettingsView.swift
//  Cydia
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var cacheSize = "—"
    @State private var confirmReset = false
    @State private var isImportingSources = false
    @State private var importSummary: String?
    @State private var shareItems: [Any] = []

    var body: some View {
        CompatNavigationStack {
            List {
                Section("Environment") {
                    InfoRow(title: "Status", value: model.environment.environmentDescription)
                    InfoRow(title: "Root prefix", value: model.environment.isRootless ? "/var/jb" : "/")
                    InfoRow(title: "dpkg", value: model.environment.dpkgPath ?? "Not found", monospaced: true)
                    InfoRow(title: "Install helper", value: model.environment.helperAvailable ? "Running" : "Not installed")
                    InfoRow(title: "Package database", value: model.environment.statusPath ?? "Not readable", monospaced: true)
                    InfoRow(title: "Device", value: model.environment.deviceModel, monospaced: true)
                }

                Section("Sources") {
                    Button {
                        shareSources()
                    } label: {
                        Label("Share Source List", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        isImportingSources = true
                    } label: {
                        Label("Add Sources from a File…", systemImage: "square.and.arrow.down")
                    }

                    Button("Refresh All Sources") {
                        Task { await model.refreshAll() }
                    }
                    Button("Reset to Default Sources", role: .destructive) {
                        confirmReset = true
                    }
                }

                Section("Storage") {
                    InfoRow(title: "Index cache", value: cacheSize)
                    Button("Clear Caches", role: .destructive) {
                        model.clearCaches()
                        cacheSize = model.cacheDescription
                    }
                }

                Section {
                    if model.savedFiles.isEmpty {
                        Text("No saved .deb files")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.savedFiles) { file in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(file.name)
                                    .font(.caption.monospaced())
                                    .lineLimit(2)
                                Spacer(minLength: 8)
                                Text(Format.bytes(file.size))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.deleteSaved(file)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }

                        Button("Delete All Downloads", role: .destructive) {
                            model.deleteAllSavedFiles()
                        }
                    }
                } header: {
                    Text("Downloads")
                } footer: {
                    Text(model.savedFiles.isEmpty
                         ? "Packages you pick in Files are saved here so the installer can reach them."
                         : "\(model.savedFiles.count) file\(model.savedFiles.count == 1 ? "" : "s") taking \(model.savedFilesSize). Deleting one also takes it out of the queue.")
                }

                Section("Compatibility") {
                    Text("Cydia installs at /var/jb/Applications/Cydia.app with the bundle identifier com.saurik.Cydia and the cydia:// URL scheme. Its package provides sileo and zebra, so anything built for either installer installs alongside it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    InfoRow(title: "Version", value: "1.0 (1)")
                    InfoRow(title: "Engine", value: "APT indexes · Debian control")
                    Link("APT Repository Format", destination: URL(string: "https://wiki.debian.org/DebianRepository/Format")!)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                cacheSize = model.cacheDescription
                model.reloadSavedFiles()
            }
            .confirmationDialog("Reset sources?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Sources", role: .destructive) {
                    Task { await model.resetSources() }
                }
            } message: {
                Text("Restores the four default repositories and reloads them.")
            }
            .fileImporter(
                isPresented: $isImportingSources,
                allowedContentTypes: [.plainText],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .sheet(isPresented: isShowingShareSheet) {
                ShareSheet(items: shareItems)
            }
            .alert("Sources", isPresented: isShowingImportSummary) {
                Button("OK", role: .cancel) {
                    importSummary = nil
                }
            } message: {
                Text(importSummary ?? "")
            }
        }
    }

    private var isShowingShareSheet: Binding<Bool> {
        Binding(
            get: { !shareItems.isEmpty },
            set: { newValue in
                if !newValue {
                    shareItems = []
                }
            }
        )
    }

    private var isShowingImportSummary: Binding<Bool> {
        Binding(
            get: { importSummary != nil },
            set: { newValue in
                if !newValue {
                    importSummary = nil
                }
            }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                importSummary = "Cydia could not read that file."
                return
            }
            Task {
                await importSources(from: text)
            }
        case .failure(let error):
            importSummary = error.localizedDescription
        }
    }

    private func importSources(from text: String) async {        let addresses = text.components(separatedBy: .newlines)
            .map { $0.trimmed }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        guard !addresses.isEmpty else {
            importSummary = "That file has no repository addresses."
            return
        }

        var added = 0
        var skipped = 0
        for address in addresses {
            do {
                _ = try await model.addSource(address)
                added += 1
            } catch {
                skipped += 1
            }
        }

        if added == 0 {
            importSummary = skipped == 1
                ? "The one address in that file is already loaded or could not be read."
                : "None of the \(skipped) addresses could be added; each is already loaded or could not be read."
        } else if skipped == 0 {
            importSummary = "Added \(added) source\(added == 1 ? "" : "s")."
        } else {
            importSummary = "Added \(added) source\(added == 1 ? "" : "s"); skipped \(skipped) that \(skipped == 1 ? "is" : "are") already loaded or unreadable."
        }
    }

    /// Writes the loaded sources to a plain text file, one address per line,
    /// and hands it to the system share sheet.
    private func shareSources() {
        let text = model.sources.map(\.url).joined(separator: "\n") + "\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Cydia Sources.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            shareItems = [url]
        } catch {
            importSummary = "Cydia could not write its source list."
        }
    }
}
