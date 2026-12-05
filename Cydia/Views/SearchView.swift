//
//  SearchView.swift
//  Cydia
//

import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var sort: PackageSort = .name

    private var hasFilters: Bool {
        model.searchSource != nil || model.searchSection != nil || model.searchState != .all
    }

    private var isSearching: Bool {
        !query.trimmed.isEmpty || hasFilters
    }

    private var sections: [String] {
        let base: [DebPackage]
        if let id = model.searchSource, let uuid = UUID(uuidString: id) {
            base = model.packages(for: uuid)
        } else {
            base = model.allPackages
        }
        return Array(Set(base.map(\.displaySection))).sorted()
    }

    private var results: [DebPackage] {
        guard isSearching else { return [] }
        let needle = query.trimmed.lowercased()

        var candidates: [DebPackage] = []
        for package in model.allPackages {
            if !needle.isEmpty {
                guard package.name.lowercased().contains(needle)
                        || package.identifier.lowercased().contains(needle)
                        || package.summary.lowercased().contains(needle) else {
                    continue
                }
            }
            if let id = model.searchSource, package.sourceID.uuidString != id {
                continue
            }
            if let section = model.searchSection, package.displaySection != section {
                continue
            }
            let isInstalled = model.installedVersion(of: package.identifier) != nil
            switch model.searchState {
            case .all:
                break
            case .installed:
                guard isInstalled else { continue }
            case .notInstalled:
                guard !isInstalled else { continue }
            }

            candidates.append(package)
        }

        return Array(model.newest(candidates).sorted(by: sort).prefix(250))
    }

    var body: some View {
        List {
            if !model.recentSearches.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.recentSearches, id: \.self) { recent in
                                FilterChip(
                                    title: recent,
                                    isSelected: query.trimmed.caseInsensitiveCompare(recent) == .orderedSame
                                ) {
                                    query = recent
                                }
                            }

                            Button {
                                model.clearRecentSearches()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                    Text("Clear")
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear recent searches")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Recent searches")
                }
            }

            Section {
                SourceFilterChips(sources: model.sources, selection: $model.searchSource)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                FilterChipsRow(allTitle: "All sections", options: sections, selection: $model.searchSection)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                InstalledFilterChips(selection: $model.searchState)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                HStack(spacing: 8) {
                    Text("Sort")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SortChip(sort: $sort)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Filters")
            } footer: {
                if hasFilters {
                    Text("Filters narrow the query, and stay set between visits.")
                }
            }

            if !isSearching {
                Section {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: "Search \(model.allPackages.count) packages",
                        message: "Find tweaks, themes and utilities across every loaded source, or pick a source, section or state above."
                    )
                    .listRowBackground(Color.clear)
                }
            } else if results.isEmpty {
                Section {
                    EmptyStateView(
                        symbol: "questionmark.circle",
                        title: "No matches",
                        message: query.trimmed.isEmpty
                            ? "No package matches the chosen filters."
                            : "Nothing matches “\(query.trimmed)” with the chosen filters."
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(results) { package in
                        CompatNavigationLink(value: package) {
                            PackageRow(
                                package: package,
                                installedVersion: model.installedVersion(of: package.identifier),
                                sourceName: model.source(for: package.sourceID)?.name,
                                fallbackIconURL: model.source(for: package.sourceID)?.imageURL
                            )
                        } destination: {
                            PackageDetailView(package: package)
                        }
                    }
                } header: {
                    Text("\(results.count) result\(results.count == 1 ? "" : "s")")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Search")
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Tweaks, packages, identifiers"
        )
        .compatDestination(for: DebPackage.self) { package in
            PackageDetailView(package: package)
                .onAppear {
                    model.rememberSearch(query)
                }
        }
        .onChange(of: model.sources) { sources in
            if let id = model.searchSource, !sources.contains(where: { $0.id.uuidString == id }) {
                model.searchSource = nil
            }
            if let section = model.searchSection, !sections.contains(section) {
                model.searchSection = nil
            }
        }
        .onChange(of: model.searchSource) { _ in
            if let section = model.searchSection, !sections.contains(section) {
                model.searchSection = nil
            }
        }
    }
}
