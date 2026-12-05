//
//  DependencyResolver.swift
//  Cydia
//

import Foundation

struct PlannedAction: Identifiable, Hashable, Codable {
    enum Kind: String, Codable {
        case install
        case upgrade
        case remove
    }

    var kind: Kind
    var identifier: String
    var package: DebPackage?
    var reason: String

    var id: String { "\(kind.rawValue)-\(identifier)" }
}

struct InstallPlan {
    var actions: [PlannedAction] = []
    var warnings: [String] = []

    var installs: [PlannedAction] { actions.filter { $0.kind != .remove } }
    var removals: [PlannedAction] { actions.filter { $0.kind == .remove } }
    var isEmpty: Bool { actions.isEmpty }
    var totalSize: Int { installs.reduce(0) { $0 + ($1.package?.size ?? 0) } }
}

struct ResolutionContext {
    var installed: [String: String]
    var available: [String: DebPackage]
    var rootless: Bool
}

/// Works out everything that has to be installed or removed for a request to
/// succeed: dependencies first, then the packages themselves, flagging anything
/// that cannot be satisfied instead of guessing.
enum DependencyResolver {
    static func resolve(targets: [DebPackage], removals: [String], context: ResolutionContext) -> InstallPlan {
        var resolver = Resolver(context: context)
        for target in targets {
            let reason = target.sourceID == DebArchive.sourceID ? "Local .deb" : "Requested"
            _ = resolver.resolve(target, reason: reason, force: true)
        }

        var plan = InstallPlan()
        for package in resolver.order {
            var kind = PlannedAction.Kind.install
            var previous: String?
            if let installedVersion = context.installed[package.identifier],
               DebianVersion.compare(installedVersion, package.version) < 0 {
                kind = .upgrade
                previous = installedVersion
            }
            let reason = resolver.reasons[package.identifier]
                ?? previous.map { "Update from \($0)" }
                ?? ""
            plan.actions.append(PlannedAction(
                kind: kind,
                identifier: package.identifier,
                package: package,
                reason: reason
            ))
        }

        for identifier in removals {
            plan.actions.append(PlannedAction(kind: .remove, identifier: identifier, package: nil, reason: "Requested"))
            let dependents = context.available.values.filter { package in
                guard context.installed[package.identifier] != nil, package.identifier != identifier else { return false }
                return (package.preDependencies + package.dependencies).contains { group in
                    group.leaves.contains { $0.name == identifier }
                }
            }
            for dependent in dependents {
                resolver.note("Removing \(identifier) may break \(dependent.name).")
            }
        }

        let selected = Set(plan.installs.map(\.identifier))
        for action in plan.installs {
            guard let package = action.package else { continue }
            if context.rootless, package.isRootfulOnly {
                resolver.note("\(package.name) is built for rootful jailbreaks and may not run on a rootless device.")
            }
            for group in package.conflicts {
                for leaf in group.leaves where leaf.name != package.identifier {
                    if selected.contains(leaf.name) || context.installed[leaf.name] != nil {
                        resolver.note("\(package.name) conflicts with \(leaf.name).")
                    }
                }
            }
        }

        plan.warnings = Array(resolver.warnings.prefix(8))
        return plan
    }

    static func satisfies(_ leaf: DependencyLeaf, _ version: String) -> Bool {
        guard let relation = leaf.relation, let required = leaf.version, !required.isEmpty else {
            return true
        }
        return DebianVersion.satisfies(version, relation, required)
    }

    static func describe(_ leaf: DependencyLeaf) -> String {
        if let relation = leaf.relation, let version = leaf.version, !version.isEmpty {
            return "\(leaf.name) (\(relation) \(version))"
        }
        return leaf.name
    }

    private struct Resolver {
        var context: ResolutionContext
        var selected: [String: DebPackage] = [:]
        var order: [DebPackage] = []
        var reasons: [String: String] = [:]
        var warnings: [String] = []
        var visiting: Set<String> = []

        mutating func note(_ message: String) {
            if !warnings.contains(message) {
                warnings.append(message)
            }
        }

        mutating func resolve(_ package: DebPackage, reason: String? = nil, force: Bool = false) -> Bool {
            if selected[package.identifier] != nil { return true }
            if !force, let installedVersion = context.installed[package.identifier],
               DebianVersion.compare(installedVersion, package.version) >= 0 {
                return true
            }
            if visiting.contains(package.identifier) { return true }

            visiting.insert(package.identifier)
            var ready = true
            for group in package.preDependencies + package.dependencies {
                if !require(group, parent: package) {
                    ready = false
                }
            }
            visiting.remove(package.identifier)

            guard ready else { return false }
            selected[package.identifier] = package
            if let reason, !reason.isEmpty {
                reasons[package.identifier] = reason
            }
            order.append(package)
            return true
        }

        mutating func require(_ group: DependencyGroup, parent: DebPackage) -> Bool {
            var missing: [String] = []
            for leaf in group.leaves {
                if let installedVersion = context.installed[leaf.name],
                   DependencyResolver.satisfies(leaf, installedVersion) {
                    return true
                }
                if let candidate = selected[leaf.name],
                   DependencyResolver.satisfies(leaf, candidate.version) {
                    return true
                }
                if visiting.contains(leaf.name) {
                    return true
                }
                if let candidate = context.available[leaf.name],
                   DependencyResolver.satisfies(leaf, candidate.version) {
                    if resolve(candidate, reason: "Required by \(parent.name)") {
                        return true
                    }
                }
                missing.append(DependencyResolver.describe(leaf))
            }

            note("\(parent.name) needs \(missing.joined(separator: " or ")), which no source provides.")
            return false
        }
    }
}
