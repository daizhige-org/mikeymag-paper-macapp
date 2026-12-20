import AppKit

@main struct ReaderWindowCloseRegression {
    final class OriginalDelegate: NSObject, NSWindowDelegate {
        var didClose = false
        var shouldZoomCalls = 0

        func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
            shouldZoomCalls += 1
            return false
        }

        func windowWillClose(_ notification: Notification) { didClose = true }
    }

    static func main() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 400, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let original = OriginalDelegate()
        window.delegate = original
        let closeGuard = ReaderWindowCloseGuard()
        closeGuard.install(on: window)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        window.orderFront(nil)
        precondition(window.delegate?.windowShouldZoom?(window, toFrame: window.frame) == false)
        precondition(original.shouldZoomCalls == 1, "Existing window delegate methods must be forwarded")

        var closeRequests = 0
        var allowClose = false
        closeGuard.requestClose = {
            closeRequests += 1
            precondition(window.isVisible, "The reader must remain open until save checks finish")
            if allowClose { window.close() }
        }
        precondition(!closeGuard.windowShouldClose(window) && !closeGuard.windowShouldClose(window))
        precondition(window.isVisible && closeRequests == 0, "Close must be deferred until the next event loop")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        precondition(window.isVisible && closeRequests == 1 && !original.didClose,
                     "Repeated close events must coalesce and allow cancellation")
        allowClose = true
        window.performClose(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        precondition(!window.isVisible && closeRequests == 2 && original.didClose,
                     "AppKit's close action must take the same route: \(closeRequests) close requests")
        closeGuard.uninstall()
        precondition(window.delegate === original)
        print("PASS: red close waits for the save decision, can retry, and preserves window delegate callbacks")
    }
}
