//
//  CydiaApp.swift
//  Cydia
//

import SwiftUI

@main
struct CydiaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Theme.accent)
        }
    }
}
