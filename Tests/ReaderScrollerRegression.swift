import AppKit
import PDFKit

// The reader takes clicks for its tools. The scroll bar must still work with every tool.
@main
struct ReaderScrollerRegression {
    static func main() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 60, y: 60, width: 500, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: window.contentView!.bounds)
        window.contentView = view
        view.document = document()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        window.orderFront(nil)
        let tools: [(String, AnnotationTool)] = [("browse", .browse), ("pen", .pen), ("highlighter", .highlighter), ("eraser", .eraser),
                                                 ("text box", .textBox), ("area snapshot", .areaSnapshot)]
        var failures: [String] = []
        for style in [NSScroller.Style.legacy, .overlay] {
            for (name, tool) in tools {
                view.selectedAnnotationTool = tool
                view.go(to: view.document!.page(at: 0)!)
                let scroll = view.documentView!.enclosingScrollView!
                scroll.scrollerStyle = style
                scroll.flashScrollers()
                settle(0.3)
                let bar = scroll.verticalScroller!, knob = bar.rect(for: .knob)
                let start = bar.convert(CGPoint(x: knob.midX, y: knob.midY), to: nil)
                let hit = view.superview!.hitTest(view.superview!.convert(start, from: nil))
                let before = scroll.contentView.bounds.origin.y
                // The scroller follows the mouse in its own loop, so its events must be waiting already.
                for step in 1...5 { NSApp.postEvent(mouse(.leftMouseDragged, CGPoint(x: start.x, y: start.y - CGFloat(step) * 30), window), atStart: false) }
                NSApp.postEvent(mouse(.leftMouseUp, CGPoint(x: start.x, y: start.y - 150), window), atStart: false)
                window.sendEvent(mouse(.leftMouseDown, start, window))
                while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .default, dequeue: true) { window.sendEvent(event) }
                settle(0.1)
                let moved = abs(scroll.contentView.bounds.origin.y - before)
                print(style == .legacy ? "legacy " : "overlay", name, "hit", hit.map { "\(type(of: $0))" } ?? "nil", "scrolled", Int(moved))
                if moved < 500 { failures.append("\(style == .legacy ? "legacy" : "overlay") \(name)") }
                let marks = (0..<view.document!.pageCount).flatMap { view.document!.page(at: $0)!.annotations }
                if !marks.isEmpty { failures.append("\(name) drew while scrolling") }
            }
        }
        precondition(failures.isEmpty, "the scroll bar does not work: \(failures.joined(separator: ", "))")
        print("PASS the scroll bar can be dragged with every tool")
    }

    static func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }

    static func settle(_ seconds: Double) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    }

    static func document() -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 400, height: 500)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<20 { context.beginPDFPage(nil); context.endPDFPage() }
        context.closePDF()
        return PDFDocument(data: data as Data)!
    }
}
