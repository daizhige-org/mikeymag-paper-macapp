import AppKit
import CoreText
import PDFKit

@main struct PDFReadingInteractionRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<4 {
            context.beginPDFPage(nil)
            for (i, line) in ["First row", "Second row", "Third row"].enumerated() {
                context.textPosition = CGPoint(x: 70, y: 440 - i * 24)
                let text = NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 16)])
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 780, height: 520))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        window.contentView = view
        window.orderBack(nil)
        view.displayMode = .singlePageContinuous
        view.document = document
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.autoScales = false
        view.scaleFactor = 1.15
        view.layoutDocumentView()
        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.28)) }
        settle()
        let target = PDFReadingPosition(pageNumber: 3, point: CGPoint(x: 309, y: 383), scale: 1.15)
        view.restoreReadingViewport(target, for: document)
        settle()
        let saved = view.readingViewport()!
        precondition(saved.pageNumber == 3 && abs(saved.point.y - target.point.y) < 1.5, "Saved viewport: \(saved)")
        let domain = "Paper.ReadingRegression." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        ReadingPositionStore(defaults: defaults).save(viewport: saved, for: "document")
        let reloaded = ReadingPositionStore(defaults: defaults).viewport(for: "document", maxPageCount: 4)!
        view.document = PDFDocument(data: data as Data)!
        view.document = document
        view.restoreReadingViewport(reloaded, for: document)
        settle()
        let restored = view.readingViewport()!
        precondition(restored.pageNumber == saved.pageNumber && abs(restored.point.y - saved.point.y) < 1.5)
        precondition(abs(view.scaleFactor - 1.15) < 0.01)

        let page = document.page(at: 2)!
        func textRange(_ phrase: String) -> NSRange {
            let match = document.findString(phrase).first { $0.pages.contains(page) }!
            return match.range(at: 0, on: page)
        }
        func characterBox(_ index: Int) -> CGRect {
            view.convert(page.selection(for: NSRange(location: index, length: 1))!.bounds(for: page), from: page)
        }
        for phrase in ["First row", "Second row", "Third row"] {
            let index = textRange(phrase).location
            let box = characterBox(index)
            for offset in [-3.0, 0, 3.0] {
                let start = CGPoint(x: box.minX - 10, y: box.midY + offset)
                let actual = view.nearbyTextIndex(at: start, on: page)
                precondition(actual == index, "Wrong row near \(phrase), offset \(offset): expected \(index), got \(String(describing: actual))")
            }
        }
        let row = textRange("Second row")
        let startBox = characterBox(row.location)
        let endBox = characterBox(NSMaxRange(row) - 1)
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let start = CGPoint(x: startBox.minX - 10, y: startBox.midY + 3)
        let end = CGPoint(x: endBox.midX, y: endBox.midY)
        view.mouseDown(with: event(.leftMouseDown, start))
        precondition(view.currentSelection == nil)
        view.mouseDragged(with: event(.leftMouseDragged, end))
        view.mouseUp(with: event(.leftMouseUp, end))
        precondition(view.currentSelection?.string == "Second row", view.currentSelection?.string ?? "No selection")
        window.close()
        print("PASS: persisted mid-page anchor, zoom, and nearest-row drag selection")
    }
}
