import AppKit
import PDFKit

// A drawing tool's cursor (for example the pen's red dot) may only show while the pointer is over
// the PDF. The window only pretends to be focused, so the test leaves the real focus and mouse alone.
@main struct ReaderCursorRegression {
    final class FocusedWindow: NSWindow {
        var focused = true
        var pointer = CGPoint.zero
        override var isKeyWindow: Bool { focused }
        // Stay off screen, where no other app's window can cover this one.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
    }

    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()

        let window = FocusedWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 700),
                                   styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 900, height: 700))
        window.contentView = content
        let view = TrackingPDFView(frame: CGRect(x: 200, y: 0, width: 700, height: 600))
        view.document = PDFDocument(data: data as Data)!
        content.addSubview(view)
        let cover = NSButton(frame: CGRect(x: 600, y: 100, width: 100, height: 60))
        content.addSubview(cover)
        window.orderFront(nil)
        view.layoutSubtreeIfNeeded()

        var failures: [String] = []
        func check(_ name: String, _ expected: Bool, _ action: () -> Void) {
            NSCursor.arrow.set()
            action()
            if (NSCursor.current !== NSCursor.arrow) != expected { failures.append(name) }
        }
        func move(_ point: CGPoint) {
            window.pointer = point
            view.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 0, pressure: 0)!)
        }
        let inside = CGPoint(x: 400, y: 300)
        let outside = ["sidebar": CGPoint(x: 100, y: 300), "toolbar": CGPoint(x: 400, y: 650),
                       "outside the window": CGPoint(x: -50, y: 300), "covering button": CGPoint(x: 650, y: 130)]

        for tool in [AnnotationTool.pen, .highlighter, .eraser, .textBox, .areaSnapshot] {
            view.selectedAnnotationTool = .browse
            window.pointer = inside
            check("\(tool): chosen over the PDF", true) { view.selectedAnnotationTool = tool }
            check("\(tool): moving over the PDF", true) { move(inside) }
            for (place, point) in outside {
                check("\(tool): moving over \(place)", false) { move(point) }
                view.selectedAnnotationTool = .browse
                check("\(tool): chosen over \(place)", false) { view.selectedAnnotationTool = tool }
            }
            window.focused = false
            check("\(tool): window without focus", false) { move(inside) }
            window.focused = true
            move(inside)
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
            if NSCursor.current !== NSCursor.arrow { failures.append("\(tool): after losing focus") }
        }
        view.selectedAnnotationTool = .pen
        window.pointer = outside["toolbar"]!
        check("pen colour changed from the toolbar", false) {
            view.penStyle = AnnotationStyle(color: .systemBlue, lineWidth: view.penStyle.lineWidth + 1)
        }
        precondition(failures.isEmpty, "Wrong cursor:\n" + failures.joined(separator: "\n"))
        print("PASS tool cursors only show over the PDF")
    }
}
