//
//  SourceDetailView.swift
//  Cydia
//

import SwiftUI

struct SourceDetailView: View {
    let source: RepoSource

    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var sectionFilter: String?
    @State private var sort: PackageSort = .name
    @State private var isShowingAccount = false

    private var current: RepoSource {
        model.source(for: source.id) ?? source
    }

    private var allPackages: [DebPackage] {
        model.newest(model.packages(for: source.id))
    }

    private var sections: [String] {
        Array(Set(allPackages.map(\.displaySection))).sorted()
    }

    private var filtered: [DebPackage] {
        var list = allPackages
        if let sectionFilter {
            list = list.filter { $0.displaySection == sectionFilter }
        }
        let needle = search.trimmed.lowercased()
        if !needle.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(needle)
                    || $0.identifier.lowercased().contains(needle)
                    || $0.summary.lowercased().contains(needle)
            }
        }
        return list.sorted(by: sort)
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
            }

            if let error = model.errors[source.id] {
                Section {
                    ErrorCard(message: error)
                }
            }

            if filtered.isEmpty {
                Section {
                    EmptyStateView(
                        symbol: "tray",
                        title: allPackages.isEmpty ? "Nothing loaded yet" : "No packages to show",
                        message: allPackages.isEmpty
                            ? "Pull down to read this repository's index."
                            : "Nothing matches “\(search.trimmed)” with the current filter."
                    )
                }
            } else {
                Section {
                    ForEach(filtered) { package in
                        CompatNavigationLink(value: package) {
                            PackageRow(
                                package: package,
                                installedVersion: model.installedVersion(of: package.identifier),
                                fallbackIconURL: current.imageURL
                            )
                        } destination: {
                            PackageDetailView(package: package)
                        }
                    }
                } header: {
                    Text("\(filtered.count) package\(filtered.count == 1 ? "" : "s")")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search this source")
        .compatDestination(for: DebPackage.self) { package in
            PackageDetailView(package: package)
        }
        .safeAreaInset(edge: .top) {
            if !sections.isEmpty {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        FilterChipsRow(allTitle: "All sections", options: sections, selection: $sectionFilter)
                        SortChip(sort: $sort)
                            .padding(.trailing, 16)
                    }
                    Divider()
                }
                .background(.bar)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    isShowingAccount = true
                } label: {
                    Image(systemName: model.account(for: current.id) == nil
                          ? "person.crop.circle"
                          : "person.crop.circle.fill")
                }
                .accessibilityLabel("Account on this source")

                if model.isRefreshing {
                    ProgressView()
                } else {
                    Button {
                        Task { await model.refresh(current) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh this source")
                }
            }
        }
        .sheet(isPresented: $isShowingAccount) {
            SourceAccountView(source: current)
                .environmentObject(model)
        }
        .refreshable {
            await model.refresh(current)
        }
        .task {
            if allPackages.isEmpty {
                await model.refresh(current)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            PackageIcon(url: current.imageURL, name: current.name, size: 56)

            VStack(alignment: .leading, spacing: 4) {
                Text(current.name)
                    .font(.headline)
                Text(current.displayHost)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(allPackages.count) packages · updated \(Format.relative(current.lastRefresh))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let description = current.descriptionText, !description.trimmed.isEmpty {
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .padding(.top, 2)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}
