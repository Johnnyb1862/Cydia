//
//  QueueView.swift
//  Cydia
//

import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    summary
                        .listRowBackground(Color.clear)
                }

                if let notice = model.queueNotice {
                    Section("Notice") {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)

                        Button("Dismiss") {
                            model.clearQueueNotice()
                        }
                        .font(.footnote.weight(.medium))
                    }
                }

                if !model.plan.removals.isEmpty {
                    Section("Remove") {
                        ForEach(model.plan.removals) { action in
                            actionRow(action)
                        }
                    }
                }

                if !model.plan.installs.isEmpty {
                    Section("Install") {
                        ForEach(model.plan.installs) { action in
                            actionRow(action)
                        }
                    }
                }

                if !model.plan.warnings.isEmpty {
                    Section("Warnings") {
                        ForEach(model.plan.warnings.indices, id: \.self) { index in
                            Label(model.plan.warnings[index], systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Theme.warning)
                        }
                    }
                }

                if !model.installLog.isEmpty {
                    Section("Activity") {
                        ForEach(model.installLog.indices, id: \.self) { index in
                            Text(model.installLog[index])
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Install Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !model.queue.isEmpty {
                        Button("Clear") { model.clearQueue() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                actionBar
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.plan.installs.isEmpty
                 ? "Nothing queued"
                 : "\(model.plan.installs.count) to install")
                .font(.headline)

            Text("\(Format.bytes(model.plan.totalSize)) to download · \(model.plan.removals.count) to remove")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(model.environment.environmentDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func actionRow(_ action: PlannedAction) -> some View {
        HStack(spacing: 10) {
            PackageIcon(
                url: action.package.flatMap { model.iconURL(for: $0) },
                name: action.package?.name ?? action.identifier,
                size: 30
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(action.package?.name ?? action.identifier)
                    .font(.callout.weight(.medium))

                if let package = action.package {
                    Text(package.sourceID == DebArchive.sourceID
                         ? "\(package.version) · Local .deb"
                         : "\(package.version) · \(package.displaySection)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Installed package")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !action.reason.isEmpty {
                    Text(action.reason)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                if let failure = model.failures[action.identifier] {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .font(.caption2)
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Task { await model.retry(action) }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 1)
                }
            }

            Spacer()

            if let size = action.package?.size {
                Text(Format.bytes(size))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .swipeActions {
            Button(role: .destructive) {
                model.dequeue(action)
            } label: {
                Label("Remove", systemImage: "xmark.circle")
            }
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            if model.environment.isJailbroken {
                Button {
                    Task { await model.runQueue() }
                } label: {
                    HStack {
                        if model.isInstalling {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(model.isInstalling
                             ? "Installing…"
                             : "Install \(model.plan.installs.count) Package\(model.plan.installs.count == 1 ? "" : "s")")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.isInstalling || model.plan.actions.isEmpty)
            } else {
                VStack(spacing: 8) {
                    Button {
                        Task { await model.downloadQueue() }
                    } label: {
                        Label("Download .deb Files", systemImage: "arrow.down.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.isInstalling)

                    Text("Downloads land in Files under Cydia › Downloads. Installation needs Cydia's .deb inside a rootless jailbreak such as Dopamine.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
