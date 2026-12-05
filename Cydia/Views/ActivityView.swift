//
//  ActivityView.swift
//  Cydia
//

import SwiftUI

/// What Cydia has done to packages, grouped by the day it happened and newest
/// first, read from the log the app keeps itself.
struct ActivityView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private struct DaySection: Identifiable {
        var id: Date
        var title: String
        var entries: [ActivityEntry]
    }

    private var entries: [ActivityEntry] {
        model.activity.filter { model.activityFilter.matches($0) }
    }

    private var days: [DaySection] {
        let calendar = Calendar.current
        var order: [Date] = []
        var map: [Date: [ActivityEntry]] = [:]

        for entry in entries {
            let day = calendar.startOfDay(for: entry.date)
            if map[day] == nil {
                order.append(day)
            }
            map[day, default: []].append(entry)
        }

        return order.sorted(by: >).map { day in
            DaySection(
                id: day,
                title: title(for: day),
                entries: (map[day] ?? []).sorted { $0.date > $1.date }
            )
        }
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    ActivityFilterChips(selection: $model.activityFilter)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if days.isEmpty {
                    Section {
                        EmptyStateView(
                            symbol: "notebook",
                            title: model.activity.isEmpty ? "No activity yet" : "No matching changes",
                            message: model.activity.isEmpty
                                ? "Installs, upgrades and removals Cydia makes appear here."
                                : "Nothing matches the chosen action."
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.entries) { entry in
                                ActivityRow(entry: entry)
                            }
                        } header: {
                            HStack {
                                Text(day.title)
                                    .font(.callout.weight(.medium))
                                    .textCase(nil)
                                Spacer()
                                Text("\(day.entries.count) change\(day.entries.count == 1 ? "" : "s")")
                                    .font(.caption)
                                    .textCase(nil)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        EmptyView()
                    } footer: {
                        Text("Only changes Cydia made are recorded here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
                }
            }
            .task {
                model.reloadActivity()
            }
        }
    }

    private func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) {
            return "Today"
        }
        if calendar.isDateInYesterday(day) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: day)
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry

    private var actionColour: Color {
        entry.action == .removed ? Theme.warning : Theme.installed
    }

    private var glyph: String {
        let lower = entry.section.lowercased()
        if lower.contains("tweak") {
            return "wrench.and.screwdriver.fill"
        }
        if lower.contains("theme") {
            return "paintbrush.fill"
        }
        if lower.contains("util") {
            return "gearshape.fill"
        }
        if lower.contains("addon") || lower.contains("widget") {
            return "list.bullet"
        }
        return "shippingbox.fill"
    }

    private var versionText: String {
        if entry.action == .upgraded, let previous = entry.previousVersion {
            return "\(previous) → \(entry.version)"
        }
        return entry.version
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.tile(for: entry.name))
                Image(systemName: glyph)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(entry.identifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text(entry.action.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(actionColour)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(actionColour.opacity(0.15), in: Capsule())

                Text(versionText)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}


/// The action chips above the Activity list, filled for the chosen one.
private struct ActivityFilterChips: View {
    @Binding var selection: ActivityFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ActivityFilter.allCases, id: \.self) { filter in
                    FilterChip(title: filter.title, isSelected: selection == filter) {
                        selection = filter
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
        }
    }
}
