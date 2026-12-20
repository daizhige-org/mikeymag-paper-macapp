import AppKit
import SwiftUI

// The close button may only close the reader window when the unsaved changes check allows it.
// The window keeps its own delegate, which SwiftUI needs to find the window again.
@main
struct ReaderWindowCloseRegression {
    final class Original: NSObject, NSWindowDelegate {
        var closed = 0, allowsClosing = true
        func windowWillClose(_ notification: Notification) { closed += 1 }
        func windowShouldClose(_ sender: NSWindow) -> Bool { allowsClosing }
    }

    static func main() {
        _ = NSApplication.shared
        let original = Original()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = original
        let button = window.standardWindowButton(.closeButton)!
        let target = button.target, action = button.action
        var asked = 0, allowed = false
        let view = ReaderWindowCloseGuard.GuardView { asked += 1; return allowed }
        window.contentView!.addSubview(view)
        window.orderFront(nil)
        precondition(window.delegate === original)

        button.performClick(nil)
        precondition(asked == 1 && window.isVisible && original.closed == 0, "unsaved changes keep the window open")

        allowed = true
        original.allowsClosing = false
        button.performClick(nil)
        precondition(asked == 2 && window.isVisible, "the window's delegate can still refuse")

        // If AppKit resets the button, the guard comes back.
        button.target = target
        button.action = action
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)

        original.allowsClosing = true
        button.performClick(nil)
        precondition(asked == 3 && !window.isVisible && original.closed == 1)

        view.removeFromSuperview()
        precondition(button.target === target && button.action == action, "leaving the window restores its button")
        print("PASS reader window asks before closing")
    }
}
