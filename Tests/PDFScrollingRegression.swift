import AppKit
import CoreText
import PDFKit

@main struct PDFScrollingRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for index in 0..<4 {
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 60, y: 720)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
                string: "Scrolling page \(index + 1)", attributes: [.font: NSFont.systemFont(ofSize: 18)])), context)
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 1)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        window.contentView = view
        view.document = document
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.scaleFactor = 1.15
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12)) }
        settle()
        func scrollView(in parent: NSView) -> NSScrollView? {
            if let scroll = parent as? NSScrollView { return scroll }
            for child in parent.subviews { if let scroll = scrollView(in: child) { return scroll } }
            return nil
        }
        let scroll = scrollView(in: view)!
        let clip = scroll.contentView
        func reset() {
            view.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: 740)))
            settle()
        }
        func wheel(_ delta: Int32) -> NSEvent {
            let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                             wheelCount: 2, wheel1: delta, wheel2: 0, wheel3: 0)!
            cg.location = window.convertPoint(toScreen: CGPoint(x: 450, y: 300))
            return NSEvent(cgEvent: cg)!
        }
        func checkScroll(_ receiver: NSResponder, name: String) {
            let before = clip.bounds.origin
            receiver.scrollWheel(with: wheel(-120))
            settle()
            let after = clip.bounds.origin
            precondition(abs(after.y - before.y) >= 30, "Wheel scrolling failed in \(name): \(before) -> \(after)")
            receiver.scrollWheel(with: wheel(120))
            settle()
            precondition(abs(clip.bounds.origin.y - after.y) >= 30, "Reverse wheel scrolling failed in \(name)")
        }
        var changes = 0
        view.onDocumentModified = { changes += 1 }
        for tool in [AnnotationTool.browse, .pen, .eraser, .highlighter, .textBox, .areaSnapshot] {
            view.selectedAnnotationTool = tool
            reset()
            let point = CGPoint(x: 450, y: 300)
            let receiver = view.hitTest(view.convert(point, to: view.superview))!
            checkScroll(receiver, name: "\(tool), blank-page hit routing")
            checkScroll(view, name: "\(tool), reader event routing")
        }
        for mode in [PenMode.freehand, .textUnderline, .geometricShape, .laserPointer] {
            view.selectedAnnotationTool = .pen
            view.penMode = mode
            reset()
            checkScroll(view, name: "pen \(mode)")
        }
        for mode in [PenMode.freehand, .textUnderline] {
            view.selectedAnnotationTool = .highlighter
            view.highlighterMode = mode
            reset()
            checkScroll(view, name: "highlighter \(mode)")
        }
        precondition(changes == 0 && (0..<document.pageCount).allSatisfy { document.page(at: $0)!.annotations.isEmpty },
                     "Scrolling must never modify the PDF")
        view.selectedAnnotationTool = .textBox
        reset()
        let point = view.convert(view.convert(CGPoint(x: 100, y: 580), from: page), to: nil)
        view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 2, pressure: 1)!)
        let editor = window.firstResponder as! NSTextView
        editor.insertText("Keep editing while scrolling 中文", replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.setSelectedRange(NSRange(location: 5, length: 7))
        let editingSelection = editor.selectedRange()
        let editingText = editor.attributedString()
        let beforeEditingScroll = changes
        checkScroll(editor, name: "inside the active text editor")
        precondition(window.firstResponder === editor && editor.isEditable && editor.selectedRange() == editingSelection)
        precondition(editor.attributedString().isEqual(to: editingText) && changes == beforeEditingScroll,
                     "Scrolling must preserve the active text, selection and edit session")
        view.finishTextAnnotationEditing()
        let annotation = page.annotations.last!
        reset()
        for tool in [AnnotationTool.browse, .textBox] {
            view.selectedAnnotationTool = tool
            let paragraphPoint = view.convert(CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY), from: page)
            let receiver = view.hitTest(view.convert(paragraphPoint, to: view.superview))!
            precondition(receiver === view)
            checkScroll(receiver, name: "\(tool), finalized text under the pointer")
        }
        view.prepareForDocumentChange()
        window.orderOut(nil)
        print("PASS: bidirectional continuous scrolling in browse, all annotation tools and submodes, hit routing, active editor and finalized text; no content/selection/undo changes")
    }
}
