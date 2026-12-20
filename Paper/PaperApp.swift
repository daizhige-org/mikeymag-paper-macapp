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

struct ReaderFileActions {
    let open: () -> Void
    let save: () -> Void
    let saveAs: () -> Void
    let canSave: Bool
}

private struct ReaderFileActionsKey: FocusedValueKey {
    typealias Value = ReaderFileActions
}

extension FocusedValues {
    var readerFileActions: ReaderFileActions? {
        get { self[ReaderFileActionsKey.self] }
        set { self[ReaderFileActionsKey.self] = newValue }
    }
}

private struct ReaderFileCommands: Commands {
    @FocusedValue(\.readerFileActions) private var actions

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("打开文件…") { actions?.open() }
                .keyboardShortcut("o")
                .disabled(actions == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("保存") { actions?.save() }
                .keyboardShortcut("s")
                .disabled(actions?.canSave != true)
            Button("另存为…") { actions?.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(actions?.canSave != true)
        }
    }
}
