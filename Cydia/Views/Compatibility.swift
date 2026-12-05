//
//  Compatibility.swift
//  Cydia
//

import SwiftUI
import UIKit

/// The stack the app's screens live in: NavigationStack where the iOS
/// provides it, NavigationView on iOS 15 and earlier, which has no
/// NavigationStack (and no CoreTransferable framework to launch with).
struct CompatNavigationStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content() }
        } else {
            NavigationView { content() }
        }
    }
}

/// A push link that carries its destination too, for iOS 15, where a link
/// with a value and a navigation destination do not exist.
struct CompatNavigationLink<Value: Hashable, Label: View, Destination: View>: View {
    let value: Value
    @ViewBuilder let label: () -> Label
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationLink(value: value) { label() }
        } else {
            NavigationLink(destination: destination()) { label() }
        }
    }
}

/// Registers a destination for value links where iOS supports it, and does
/// nothing on iOS 15, where each link carries its destination itself.
extension View {
    @ViewBuilder
    func compatDestination<Value: Hashable, Destination: View>(
        for value: Value.Type,
        @ViewBuilder destination: @escaping (Value) -> Destination
    ) -> some View {
        if #available(iOS 16.0, *) {
            navigationDestination(for: value, destination: destination)
        } else {
            self
        }
    }
}

/// Shares the items the system share sheet takes, which every iOS this app
/// supports has (ShareLink needs iOS 16).
struct ShareButton<Label: View>: View {
    let items: [Any]
    @ViewBuilder let label: () -> Label

    @State private var isShowingShareSheet = false

    var body: some View {
        Button {
            isShowingShareSheet = true
        } label: {
            label()
        }
        .sheet(isPresented: $isShowingShareSheet) {
            ShareSheet(items: items)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension URL {
    /// The host of an address, on every iOS this app supports: URL.host()
    /// needs iOS 16.
    var hostName: String {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.host ?? absoluteString
    }
}
