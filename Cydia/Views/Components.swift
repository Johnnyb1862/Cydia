//
//  Components.swift
//  Cydia
//

import SwiftUI

/// A package or repository icon, falling back to a monogram tile while the image
/// loads or when the repository does not publish one.
struct PackageIcon: View {
    var url: URL?
    let name: String
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Monogram(name: name, size: size)
                    }
                }
            } else {
                Monogram(name: name, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}

struct Monogram: View {
    let name: String
    let size: CGFloat

    private var initial: String {
        let trimmed = name.trimmed
        return trimmed.isEmpty ? "?" : String(trimmed.prefix(1)).uppercased()
    }

    var body: some View {
        ZStack {
            Theme.tile(for: name)
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}

struct StatusPill: View {
    let environment: JailbreakEnvironment

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(environment.isJailbroken ? Theme.installed : Theme.warning)
                .frame(width: 7, height: 7)
            Text(environment.summary)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

struct PackageRow: View {
    let package: DebPackage
    var installedVersion: String?
    var sourceName: String?
    var fallbackIconURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            PackageIcon(
                url: package.iconURL.flatMap(URL.init(string:)) ?? fallbackIconURL,
                name: package.name,
                size: 40
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(package.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                if !package.summary.isEmpty {
                    Text(package.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(package.version)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    if let sourceName {
                        Text("· \(sourceName)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        Text("· \(package.displaySection)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            if let installedVersion {
                Image(systemName: installedVersion == package.version ? "checkmark.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.installed)
            }
        }
        .padding(.vertical, 2)
    }
}

struct InfoRow: View {
    let title: String
    let value: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            Text(value)
                .font(monospaced ? Font.callout.monospaced() : Font.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

struct ErrorCard: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}


/// One tappable filter chip: filled with the accent colour when it is the
/// current choice, a quiet capsule when it is not.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isSelected ? Theme.accent : Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A horizontal row of section chips with a first chip that clears the filter.
struct FilterChipsRow: View {
    let allTitle: String
    let options: [String]
    @Binding var selection: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: allTitle, isSelected: selection == nil) {
                    selection = nil
                }
                ForEach(options, id: \.self) { option in
                    FilterChip(title: option, isSelected: selection == option) {
                        selection = selection == option ? nil : option
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
        }
    }
}

/// The loaded sources as one chip each, plus a chip for every source.
struct SourceFilterChips: View {
    let sources: [RepoSource]
    @Binding var selection: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All sources", isSelected: selection == nil) {
                    selection = nil
                }
                ForEach(sources) { source in
                    FilterChip(title: source.name, isSelected: selection == source.id.uuidString) {
                        selection = selection == source.id.uuidString ? nil : source.id.uuidString
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
        }
    }
}

/// Installed state as three chips: any package, installed ones, or the rest.
struct InstalledFilterChips: View {
    @Binding var selection: InstalledFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(InstalledFilter.allCases, id: \.self) { option in
                    FilterChip(title: option.title, isSelected: selection == option) {
                        selection = option
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
        }
    }
}


/// A chip that opens the three sort choices and names the one in use.
struct SortChip: View {
    @Binding var sort: PackageSort

    var body: some View {
        Menu {
            ForEach(PackageSort.allCases, id: \.self) { option in
                Button {
                    sort = option
                } label: {
                    Label(option.title, systemImage: option == sort ? "checkmark" : option.symbol)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                Text(sort.title)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.accent.opacity(0.12), in: Capsule())
        }
        .accessibilityLabel("Sort packages, currently \(sort.title)")
    }
}
