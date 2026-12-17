import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct AnnotationSharpnessRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        window.contentView = view
        view.document = document
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.scaleFactor = 1.3
        window.orderFront(nil)
        func wait() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15)) }
        func layout() {
            view.layoutDocumentView()
            view.layoutSubtreeIfNeeded()
            wait()
        }
        func mouse(_ point: CGPoint, _ type: NSEvent.EventType, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
        }
        func descendants(of layer: CALayer) -> [CALayer] {
            [layer] + (layer.sublayers ?? []).flatMap { descendants(of: $0) }
        }
        func assertPresentationResolution(minimumCount: Int) {
            let documentView = view.documentView!
            let root = documentView.layer!
            // This diagnostic name is used only in tests, never by the production fix.
            let annotationLayers = descendants(of: root).filter {
                String(describing: type(of: $0)) == "PDFPageLayerAnnotationEffect"
            }
            precondition(annotationLayers.allSatisfy(\.isHidden), "Native effects must not duplicate finalized presentation")
            let overlay = view.subviews.compactMap { $0 as? AnnotationDrawingOverlay }.first!
            let shapes = (overlay.layer?.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
            let texts = view.subviews.compactMap { $0 as? TextAnnotationHost }
            precondition(shapes.count + texts.count >= minimumCount,
                         "Expected \(minimumCount) presentations, got \(shapes.count) shapes and \(texts.count) text views")
            for shape in shapes {
                precondition(abs(shape.contentsScale - window.backingScaleFactor) < 0.01 && !shape.shouldRasterize)
            }
        }
        layout()
        var modifications = 0
        view.onDocumentModified = { modifications += 1 }
        for (index, tool) in [AnnotationTool.pen, .highlighter].enumerated() {
            view.selectedAnnotationTool = tool
            view.penStyle = AnnotationStyle(color: .systemRed, lineWidth: 2)
            view.highlighterStyle = AnnotationStyle(color: NSColor.systemYellow.withAlphaComponent(0.35), lineWidth: 18)
            let y = CGFloat(400 + index * 60)
            view.mouseDown(with: mouse(CGPoint(x: 100, y: y), .leftMouseDown))
            for sample in 1...100 {
                let point = CGPoint(x: CGFloat(100 + sample * 2), y: y + CGFloat(sin(Double(sample) / 10) * 20))
                view.mouseDragged(with: mouse(point, .leftMouseDragged))
            }
            view.mouseUp(with: mouse(CGPoint(x: 300, y: y + CGFloat(sin(Double(10)) * 20)), .leftMouseUp))
            wait()
            assertPresentationResolution(minimumCount: index + 1)
        }
        view.selectedAnnotationTool = .textBox
        view.mouseDown(with: mouse(CGPoint(x: 100, y: 520), .leftMouseDown, clicks: 2))
        let editor = window.firstResponder as! NSTextView
        editor.insertText("Sharp text 中文测试\nSecond line", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.applyTextFormatting(.changeFontSize(1))
        let originalText = NSAttributedString(attributedString: editor.attributedString())
        let finishPoint = CGPoint(x: 450, y: 300)
        view.mouseDown(with: mouse(finishPoint, .leftMouseDown))
        view.mouseDown(with: mouse(finishPoint, .leftMouseDown, clicks: 2))
        precondition(!(window.firstResponder is NSTextView), "Outside double-click must end editing, not open an empty editor")
        wait()
        let textAnnotation = page.annotations.last as! PaperTextAnnotation
        precondition(textAnnotation.attributedText.isEqual(to: originalText))
        assertPresentationResolution(minimumCount: 3)
        let savedModifications = modifications
        for zoom in [0.55, 1.3, 2.6, 4.0] {
            view.scaleFactor = zoom
            for angle in [0, 90, 180, 270] {
                page.rotation = angle
                layout()
                assertPresentationResolution(minimumCount: 3)
            }
        }
        precondition(modifications == savedModifications, "Resolution changes must not mark the PDF as edited")
        page.rotation = 0
        view.scaleFactor = 1.3
        layout()
        let saved = PDFDocument(data: document.dataRepresentation()!)!
        let savedText = saved.page(at: 0)!.annotations.first { $0.type == "FreeText" }!
        precondition(savedText.shouldDisplay && savedText.shouldPrint && savedText.hasAppearanceStream,
                     "Fix must preserve visible, printable, portable PDF annotations")
        precondition(PaperTextAnnotation.readPayload(from: savedText)!.text.string == originalText.string)
        view.prepareForDocumentChange()
        view.document = saved
        view.rebuildTrackedInkStrokes()
        layout()
        assertPresentationResolution(minimumCount: 3)
        window.orderOut(nil)

        print("PASS: finalized pen/highlighter/text presentation density, hidden native effects, zoom and rotation, and save/reopen")
    }
}
