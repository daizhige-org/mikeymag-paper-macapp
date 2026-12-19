//
//  PaperApp.swift
//  Paper
//
//  Created by mike on 2026/6/27.
//

import SwiftUI

@main
struct PaperApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleCoordinator.self) private var appLifecycleCoordinator

    var body: some Scene {
        Window("Paper", id: "reader") {
            ContentView()
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .commands { ReaderFileCommands() }
    }
}
