//
//  SourceHealthView.swift
//  Cydia
//

import SwiftUI

/// The state of every repository Cydia has loaded: when it last answered, how
/// many packages it carries, what its index takes on disk and what went wrong.
struct SourceHealthView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CompatNavigationStack {
            List {
                if model.sources.isEmpty {
                    Section {
                        EmptyStateView(
                            symbol: "shippingbox",
                            title: "No repositories",
                            message: "Add a source on the Sources screen and it is checked here."
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        ForEach(model.sources) { source in
                            SourceHealthRow(source: source)
                        }
                    } footer: {
                        Text("Every repository you added is checked here; refresh after changing networks.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Source Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                refreshBar
            }
        }
    }

    private var refreshBar: some View {
        Button {
            Task { await model.refreshAll() }
        } label: {
            HStack {
                if model.isRefreshing {
                    ProgressView()
                        .tint(.white)
                }
                Text(model.isRefreshing ? "Refreshing…" : "Refresh All Sources")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(model.isRefreshing || model.sources.isEmpty)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct SourceHealthRow: View {
    let source: RepoSource

    @EnvironmentObject private var model: AppModel

    private var current: RepoSource {
        model.source(for: source.id) ?? source
    }

    private var isRefreshing: Bool {
        model.refreshing.contains(source.id)
    }

    private var isStale: Bool {
        guard current.packageCount > 0, let last = current.lastRefresh else { return false }
        return Date().timeIntervalSince(last) > 24 * 60 * 60
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PackageIcon(url: current.imageURL, name: current.name, size: 34)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(current.name)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)

                        if isStale {
                            Text("Stale")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                    }

                    Text(current.displayHost)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    Task { await model.refresh(current) }
                } label: {
                    if isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .padding(7)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .accessibilityLabel("Refresh \(current.name)")
            }

            HStack(alignment: .top, spacing: 18) {
                metric(value: "\(current.packageCount)", label: "packages")
                metric(value: Format.bytes(Int(model.cacheSize(for: current.id))), label: "cached")
                metric(value: Format.relative(current.lastRefresh), label: "updated")
                Spacer()
            }

            if let error = model.errors[source.id] {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.caption.monospacedDigit())
                .lineLimit(1)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
