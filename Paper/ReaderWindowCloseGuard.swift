import AppKit
import SwiftUI

/// Asks before the close button closes the reader window. Closing it also quits the app, and by then
/// it is too late to ask about unsaved changes, because the window and its tabs are already gone.
///
/// This takes over the button, not the window's delegate: SwiftUI finds its windows through its own
/// delegate, and with another one in place, opening a file from Finder quits the app.
struct ReaderWindowCloseGuard: NSViewRepresentable {
    let shouldClose: () -> Bool

    func makeNSView(context: Context) -> GuardView { GuardView(shouldClose: shouldClose) }

    func updateNSView(_ view: GuardView, context: Context) {
        view.shouldClose = shouldClose
        view.install()
    }

    final class GuardView: NSView {
        var shouldClose: () -> Bool
        private weak var button: NSButton?
        private weak var originalTarget: AnyObject?
        private var originalAction: Selector?

        init(shouldClose: @escaping () -> Bool) {
            self.shouldClose = shouldClose
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didUpdateNotification, object: nil)
            if let button, button.target === self {
                button.target = originalTarget
                button.action = originalAction
            }
            button = nil
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            install()
            // AppKit may replace the button, for example when the window's style changes.
            NotificationCenter.default.addObserver(self, selector: #selector(install),
                                                   name: NSWindow.didUpdateNotification, object: window)
        }

        @objc func install() {
            guard let current = window?.standardWindowButton(.closeButton), current.target !== self else { return }
            button = current
            originalTarget = current.target
            originalAction = current.action
            current.target = self
            current.action = #selector(closeWindow)
        }

        @objc private func closeWindow(_ sender: Any?) {
            guard shouldClose(), let originalAction else { return }
            NSApp.sendAction(originalAction, to: originalTarget, from: sender)
        }
    }
}
