import AppKit
import PDFKit

@main struct PDFAnnotationSaveRegression {
    static func main() throws {
        _ = NSApplication.shared
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let original = folder.appendingPathComponent("Paper Annotation Test.pdf")
        let copy = folder.appendingPathComponent("Recovered Annotations.pdf")
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 480, height: 360)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        try (data as Data).write(to: original)
        let originalRevision = PDFFileRevision(url: original)!
        let document = PDFDocument(data: originalRevision.readCompletePDF(at: original)!)!
        let page = document.page(at: 0)!

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 720, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: window.contentView!.bounds)
        window.contentView = view
        view.displayMode = .singlePage
        view.document = document
        view.scaleFactor = 1
        view.layoutDocumentView()
        window.orderFront(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))

        func event(_ kind: NSEvent.EventType, x: CGFloat, y: CGFloat, count: Int = 1) -> NSEvent {
            let point = view.convert(view.convert(CGPoint(x: x, y: y), from: page), to: nil)
            return NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: count, pressure: 1)!
        }
        var changes = 0
        view.onDocumentModified = { changes += 1 }
        view.selectedAnnotationTool = .pen
        view.mouseDown(with: event(.leftMouseDown, x: 40, y: 300))
        view.mouseDragged(with: event(.leftMouseDragged, x: 120, y: 290))
        precondition(page.annotations.isEmpty, "A stroke still being drawn starts as a view overlay")
        view.finishAnnotationEditsForSave()
        precondition(page.annotations.count == 1 && changes == 1)

        view.selectedAnnotationTool = .textBox
        view.mouseDown(with: event(.leftMouseDown, x: 90, y: 210, count: 2))
        let editor = window.firstResponder as! NSTextView
        editor.insertText("Save me without clicking outside.", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(page.annotations.count == 1)
        var expectedRevision = originalRevision
        var saveError: Error?
        let closeGuard = ReaderWindowCloseGuard.GuardView {
            view.finishAnnotationEditsForSave()
            do {
                try PDFDocumentStore.write(document, to: original, replacing: expectedRevision)
                saveError = nil
                return true
            } catch { saveError = error; return false }
        }
        view.addSubview(closeGuard)
        let closeButton = window.standardWindowButton(.closeButton)!
        // A different process may have rebuilt the PDF between opening and closing it.
        try (data as Data).write(to: original, options: .atomic)
        closeButton.performClick(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        precondition(window.isVisible && saveError is PDFDocumentStore.WriteError && page.annotations.count == 2)
        precondition(PDFDocument(url: original)?.page(at: 0)?.annotations.isEmpty == true)
        try PDFDocumentStore.write(document, to: copy)
        let recovered = PDFDocument(url: copy)!.page(at: 0)!.annotations
        precondition(recovered.count == 2 && recovered.contains { $0.contents == "Save me without clicking outside." })

        expectedRevision = PDFFileRevision(url: original)!
        closeButton.performClick(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let saved = PDFDocument(url: original)!.page(at: 0)!.annotations
        precondition(!window.isVisible && saveError == nil && saved.count == 2)
        precondition(saved.contains { $0.contents == "Save me without clicking outside." })
        print("PASS: unfinished ink and text survive close/save, disk conflicts keep the window open, and saved copies reopen with both annotations")
    }
}
