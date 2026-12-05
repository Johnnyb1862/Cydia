//
//  RootView.swift
//  Cydia
//

import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            CompatNavigationStack {
                SourcesView()
            }
            .tabItem {
                Label("Sources", systemImage: "shippingbox")
            }

            CompatNavigationStack {
                ChangesView()
            }
            .tabItem {
                Label("Changes", systemImage: "clock.arrow.circlepath")
            }

            CompatNavigationStack {
                SearchView()
            }
            .tabItem {
                Label("Search", systemImage: "magnifyingglass")
            }

            CompatNavigationStack {
                InstalledView()
            }
            .tabItem {
                Label("Installed", systemImage: "checkmark.seal")
            }
        }
        .sheet(isPresented: $model.isQueuePresented) {
            QueueView()
                .environmentObject(model)
        }
        .overlay(alignment: .bottom) {
            if !model.queue.isEmpty || model.queueNotice != nil, !model.isQueuePresented {
                queuePill
            }
        }
    }

    private var queuePill: some View {
        Button {
            model.isQueuePresented = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Theme.accent)
                Text(model.queue.isEmpty ? "Queue note" : "\(model.queue.count) queued")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("Review")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.quaternary))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 68)
    }
}
