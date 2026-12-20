import SwiftUI
import AppKit

/// Preserve SwiftUI's window delegate while routing user-initiated close through
/// the same save/discard checks as Quit, before the reader view is dismantled.
final class ReaderWindowCloseGuard: NSObject, NSWindowDelegate {
    private weak var window: NSWindow?
    private weak var original: (any NSWindowDelegate)?
    var requestClose: () -> Void = {}
    private var closeScheduled = false

    func install(on window: NSWindow?) {
        if self.window === window, window?.delegate === self { return }
        uninstall()
        self.window = window
        original = window?.delegate
        window?.delegate = self
    }

    func uninstall() {
        if window?.delegate === self { window?.delegate = original }
        window = nil
        original = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !closeScheduled else { return false }
        closeScheduled = true
        DispatchQueue.main.async { [weak self, weak sender] in
            guard let self else { return }
            self.closeScheduled = false
            guard let sender, self.window === sender else { return }
            self.requestClose()
        }
        return false
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        if let original, original.responds(to: selector) { return original }
        return super.forwardingTarget(for: selector)
    }
}

struct ReaderWindowCloseBridge: NSViewRepresentable {
    let requestClose: () -> Void

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ anchor: Anchor, context: Context) {
        anchor.closeGuard.requestClose = requestClose
        anchor.installWhenReady()
    }

    static func dismantleNSView(_ anchor: Anchor, coordinator: ()) {
        anchor.closeGuard.uninstall()
    }

    final class Anchor: NSView {
        let closeGuard = ReaderWindowCloseGuard()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { closeGuard.uninstall() }
            else { installWhenReady() }
        }

        func installWhenReady() {
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.closeGuard.install(on: window)
            }
        }
    }
}
