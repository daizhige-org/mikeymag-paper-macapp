import Combine
import SwiftUI

/// Connects the File menu to the reader window. It is shared rather than a focused value, because
/// focused values can reach the menu late, and Command-W must never act on an outdated state.
final class ReaderFileMenu: ObservableObject {
    struct State: Equatable {
        var isBusy = false
        var hasTab = false
        var isDjVu = false
        var isLivePreview = false
        var recentFiles: [RecentFileStore.Entry] = []
    }

    struct Actions {
        let open: () -> Void
        let openRecent: (RecentFileStore.Entry) -> Void
        let clearRecent: () -> Void
        let closeTabOrWindow: () -> Void
        let save: () -> Void
        let saveAs: () -> Void
        let rename: () -> Void
        let revealInFinder: () -> Void
    }

    static let shared = ReaderFileMenu()
    @Published var state = State()
    /// Nil when there is no reader window.
    @Published var actions: Actions?
}

struct ReaderFileCommands: Commands {
    @ObservedObject private var menu = ReaderFileMenu.shared

    private var actions: ReaderFileMenu.Actions? { menu.actions }
    private var canOpen: Bool { actions != nil && !menu.state.isBusy }
    private var canUseTab: Bool { canOpen && menu.state.hasTab }
    private var isLivePreview: Bool { menu.state.isLivePreview }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开…") { actions?.open() }
                .keyboardShortcut("o")
                .disabled(!canOpen)
            Menu("打开最近使用") {
                let files = menu.state.recentFiles
                ForEach(files, id: \.path) { file in
                    Button(file.url.lastPathComponent) { actions?.openRecent(file) }
                }
                if !files.isEmpty { Divider() }
                Button("清除菜单") { actions?.clearRecent() }
                    .disabled(files.isEmpty)
            }
            .disabled(!canOpen)
        }
        CommandGroup(replacing: .saveItem) {
            Button(menu.state.hasTab ? "关闭标签" : "关闭窗口") {
                if let actions { actions.closeTabOrWindow() } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
            .disabled(menu.state.isBusy)
            Divider()
            Button("保存") { actions?.save() }
                .keyboardShortcut("s")
                .disabled(!canUseTab || isLivePreview)
            Button(menu.state.isDjVu ? "另存为 PDF…" : "另存为…") { actions?.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!canUseTab)
            Divider()
            Button("重命名…") { actions?.rename() }
                .disabled(!canUseTab || isLivePreview)
            Button("在访达中显示") { actions?.revealInFinder() }
                .disabled(!canUseTab || isLivePreview)
        }
    }
}
