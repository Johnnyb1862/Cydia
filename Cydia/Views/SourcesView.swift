//
//  SourcesView.swift
//  Cydia
//

import SwiftUI
import UniformTypeIdentifiers

struct SourcesView: View {
    @EnvironmentObject private var model: AppModel

    @State private var activeSheet: ActiveSheet?
    @State private var isPickingDeb = false
    @State private var importError: String?
    @State private var openQueueAfterSheet = false

    private enum ActiveSheet: Identifiable {
        case addSource
        case settings
        case sourceHealth
        case localPackage(DebPackage)

        var id: String {
            switch self {
            case .addSource:
                return "add-source"
            case .settings:
                return "settings"
            case .sourceHealth:
                return "source-health"
            case .localPackage(let package):
                return "local-\(package.id)"
            }
        }
    }

    private var debType: UTType {
        UTType(filenameExtension: "deb") ?? .data
    }

    private var isShowingImportError: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { newValue in
                if !newValue {
                    importError = nil
                }
            }
        )
    }

    var body: some View {
        List {
            Section {
                SourceSummaryCard(onOpenHealth: {
                    activeSheet = .sourceHealth
                })
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section {
                if model.sources.isEmpty {
                    EmptyStateView(
                        symbol: "shippingbox",
                        title: "No sources yet",
                        message: "Add an APT repository to browse the packages it publishes."
                    )
                } else {
                    ForEach(model.sources) { source in
                        CompatNavigationLink(value: source) {
                            SourceRow(source: source)
                        } destination: {
                            SourceDetailView(source: source)
                        }
                    }
                    .onDelete { offsets in
                        model.removeSources(at: offsets)
                    }
                }
            } header: {
                Text("Repositories")
            } footer: {
                Text("Pull to refresh every source. Swipe a repository to remove it.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Cydia")
        .compatDestination(for: RepoSource.self) { source in
            SourceDetailView(source: source)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    activeSheet = .settings
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }

            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if model.isRefreshing {
                    ProgressView()
                } else {
                    Button {
                        Task { await model.refreshAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh every source")
                }

                Menu {
                    Button {
                        activeSheet = .addSource
                    } label: {
                        Label("Add Repository…", systemImage: "link")
                    }
                    Button {
                        isPickingDeb = true
                    } label: {
                        Label("Install a .deb File…", systemImage: "doc.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add a repository or a local package")
            }
        }
        .refreshable {
            await model.refreshAll()
        }
        .sheet(item: $activeSheet, onDismiss: {
            if openQueueAfterSheet {
                openQueueAfterSheet = false
                model.isQueuePresented = true
            }
        }) { sheet in
            switch sheet {
            case .addSource:
                AddSourceView()
                    .environmentObject(model)
            case .settings:
                SettingsView()
                    .environmentObject(model)
            case .sourceHealth:
                SourceHealthView()
                    .environmentObject(model)
            case .localPackage(let package):
                LocalDebView(package: package, onQueue: {
                    openQueueAfterSheet = true
                })
                .environmentObject(model)
            }
        }
        .fileImporter(
            isPresented: $isPickingDeb,
            allowedContentTypes: [debType],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert("Could not read that .deb", isPresented: isShowingImportError) {
            Button("OK", role: .cancel) {
                importError = nil
            }
        } message: {
            Text(importError ?? "")
        }
        .task {
            await model.start()
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                activeSheet = .localPackage(try model.importLocalDeb(at: url))
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }
}

struct SourceSummaryCard: View {
    @EnvironmentObject private var model: AppModel
    var onOpenHealth: () -> Void = {}

    private var totalPackages: Int {
        model.sources.reduce(0) { $0 + model.packages(for: $1.id).count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Package Manager")
                        .font(.title3.bold())
                    Text("APT repositories · dependency aware")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(environment: model.environment)
            }

            HStack(spacing: 22) {
                metric(value: "\(model.sources.count)", label: "sources")
                metric(value: "\(totalPackages)", label: "packages")
                metric(value: "\(model.installed.count)", label: "installed")
                Spacer()
            }

            if let last = model.lastRefresh {
                Text("Updated \(Format.relative(last))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.isRefreshing {
                Text("Refreshing sources…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button(action: onOpenHealth) {
                HStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 13, weight: .medium))
                    Text("Source Health")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .foregroundStyle(Theme.accent)
                .padding(.top, 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Source health")
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct SourceRow: View {
    let source: RepoSource

    var body: some View {
        HStack(spacing: 12) {
            PackageIcon(url: source.imageURL, name: source.name, size: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text(source.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(source.displayHost)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if source.packageCount > 0 {
                Text("\(source.packageCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
