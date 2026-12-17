import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct LiveDrawingRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let pdfContext = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &mediaBox, nil)!
        pdfContext.beginPDFPage(nil)
        pdfContext.textPosition = CGPoint(x: 80, y: 550)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
            string: "Highlight this line without a note icon.",
            attributes: [.font: NSFont.systemFont(ofSize: 20)])), pdfContext)
        pdfContext.endPDFPage()
        pdfContext.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        window.contentView = view
        view.document = document
        view.scaleFactor = 1.2
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        var modifications = 0
        view.onDocumentModified = { modifications += 1 }

        func mouse(_ point: CGPoint, _ type: NSEvent.EventType, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
        }
        func overlay() -> AnnotationDrawingOverlay {
            view.subviews.compactMap { $0 as? AnnotationDrawingOverlay }.first!
        }
        func undo() {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        func visibleColoredPixels() -> Int {
            let drawing = overlay()
            let context = CGContext(data: nil, width: 1000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
            drawing.layer!.render(in: context)
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            var pixels = 0
            for index in stride(from: 0, to: context.bytesPerRow * context.height, by: 4) {
                if bytes[index] > 170 && bytes[index + 2] < 245 { pixels += 1 }
            }
            return pixels
        }
        func assertHandoff() {
            let count = overlay().finalizedPresentationCount
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
            print("HANDOFF retained:", overlay().finalizedPresentationCount)
            fflush(stdout)
            precondition(count > 0 && overlay().finalizedPresentationCount == count,
                         "Finalized presentation must remain stable after native page painting")
        }

        let startTime = ProcessInfo.processInfo.systemUptime
        for tool in [AnnotationTool.pen, .highlighter] {
            view.selectedAnnotationTool = tool
            view.penMode = .freehand
            view.highlighterMode = .freehand
            view.penStyle = AnnotationStyle(color: .systemRed, lineWidth: 4)
            view.highlighterStyle = AnnotationStyle(color: NSColor.systemYellow.withAlphaComponent(0.35), lineWidth: 18)
            let modificationsBefore = modifications
            view.mouseDown(with: mouse(CGPoint(x: 80, y: 400), .leftMouseDown))
            let drawing = overlay()
            let firstLayer = drawing.layer!.sublayers!.last!
            var lastPixels = 0
            for sample in 1...120 {
                let point = CGPoint(x: Double(80 + sample * 2), y: 400 + sin(Double(sample) / 12) * 25)
                view.mouseDragged(with: mouse(point, .leftMouseDragged))
                precondition(page.annotations.isEmpty && modifications == modificationsBefore,
                             "Drawing must not rebuild annotations or publish document changes per mouse sample")
                precondition(drawing.layer!.sublayers!.last === firstLayer && firstLayer.animationKeys()?.isEmpty != false,
                             "The live trajectory must keep the same unanimated layer")
                if sample.isMultiple(of: 20) {
                    let pixels = visibleColoredPixels()
                    precondition(pixels > lastPixels + 30, "Displayed pixels must grow continuously without blank frames")
                    lastPixels = pixels
                }
            }
            let point = CGPoint(x: 320, y: 400 + sin(10.0) * 25)
            view.mouseUp(with: mouse(point, .leftMouseUp))
            precondition(page.annotations.count == 1 && modifications == modificationsBefore + 1)
            precondition(page.annotations.first!.contents == nil, "Internal ink data must not appear as a note")
            assertHandoff()
            undo()
            precondition(page.annotations.isEmpty)
        }

        // Pause straightening updates only the live path, not the PDF page.
        view.selectedAnnotationTool = .pen
        view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), .leftMouseDown))
        view.mouseDragged(with: mouse(CGPoint(x: 180, y: 480), .leftMouseDragged))
        view.mouseDragged(with: mouse(CGPoint(x: 300, y: 400), .leftMouseDragged))
        let layer = overlay().layer!.sublayers!.last as! CAShapeLayer
        precondition(layer.path!.boundingBox.height > 1, "The initial path must remain curved")
        // Allow for main run-loop scheduling under load without changing the production timer.
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        while layer.path!.boundingBox.height >= 1, ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        precondition(page.annotations.isEmpty && layer.path!.boundingBox.height < 1,
                     "The pause must straighten the live path without committing it")
        view.mouseUp(with: mouse(CGPoint(x: 300, y: 400), .leftMouseUp))
        assertHandoff()
        undo()

        for shape in [GeometricShape.rectangle, .triangle, .ellipse, .arrow] {
            view.penMode = .geometricShape
            view.selectedGeometricShape = shape
            view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), .leftMouseDown))
            let layer = overlay().layer!.sublayers!.last!
            for sample in 1...30 {
                view.mouseDragged(with: mouse(CGPoint(x: 100 + sample * 5, y: 400 + sample * 3), .leftMouseDragged))
                precondition(page.annotations.isEmpty && overlay().layer!.sublayers!.last === layer)
            }
            view.mouseUp(with: mouse(CGPoint(x: 250, y: 490), .leftMouseUp))
            precondition(page.annotations.contains { $0.type == "Ink" })
            assertHandoff()
            let handles = overlay().layer!.sublayers!.compactMap { $0 as? CAShapeLayer }.filter { $0.fillColor != nil }
            precondition(handles.count == (shape == .arrow ? 2 : shape == .triangle ? 3 : 4))
            let handle = handles[0]
            let handleBounds = handle.path!.boundingBox
            let handlePoint = view.convert(overlay().convert(CGPoint(x: handleBounds.midX, y: handleBounds.midY), to: view), to: page)
            let adjusted = CGPoint(x: handlePoint.x + 26, y: handlePoint.y + 18)
            view.mouseDown(with: mouse(handlePoint, .leftMouseDown))
            view.mouseDragged(with: mouse(adjusted, .leftMouseDragged))
            precondition(handles.allSatisfy { $0.superlayer != nil } &&
                         page.annotations.allSatisfy { $0.type == "Ink" })
            let liveCenters = handles.compactMap { $0.path?.boundingBox }.map { CGPoint(x: $0.midX, y: $0.midY) }
            precondition(!liveCenters.contains { abs($0.x - handleBounds.midX) < 0.01 && abs($0.y - handleBounds.midY) < 0.01 },
                         "The dragged handle must leave its old location before mouse-up")
            view.mouseUp(with: mouse(adjusted, .leftMouseUp))
            undo()
            let original = page.annotations.first { $0.type == "Ink" }!
            let originalBounds = original.bounds
            let center = CGPoint(x: originalBounds.midX, y: originalBounds.midY)
            let oldMetadata = PaperInkMetadata.read(from: original)
            view.mouseDown(with: mouse(center, .leftMouseDown))
            let moved = CGPoint(x: center.x + 30, y: center.y - 20)
            view.mouseDragged(with: mouse(moved, .leftMouseDragged))
            precondition(!original.shouldDisplay && PaperInkMetadata.read(from: original) == oldMetadata,
                         "Moving must hide the old shape once and preview without rebuilding it")
            view.mouseUp(with: mouse(moved, .leftMouseUp))
            assertHandoff()
            let changed = page.annotations.first { $0.type == "Ink" }!
            precondition(abs(changed.bounds.minX - originalBounds.minX - 30) < 0.01)
            undo()
            let restored = page.annotations.first { $0.type == "Ink" }!
            precondition(restored.bounds == originalBounds && restored.shouldDisplay,
                         "Undo must restore shape geometry and visibility")
            undo()
            precondition(page.annotations.isEmpty)
        }

        // Several mouse gestures may finish before PDFKit has painted the first one.
        view.penMode = .freehand
        for index in 0..<8 {
            let y = CGFloat(300 + index * 12)
            view.mouseDown(with: mouse(CGPoint(x: 80, y: y), .leftMouseDown))
            view.mouseDragged(with: mouse(CGPoint(x: 200, y: y), .leftMouseDragged))
            view.mouseUp(with: mouse(CGPoint(x: 200, y: y), .leftMouseUp))
        }
        precondition(page.annotations.count == 8 && overlay().finalizedPresentationCount == 8)
        assertHandoff()
        for _ in 0..<8 { undo() }
        precondition(page.annotations.isEmpty)

        // Undo while the button is still held must not resume drawing/erasing on mouse-up.
        view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), .leftMouseDown))
        view.mouseDragged(with: mouse(CGPoint(x: 300, y: 400), .leftMouseDragged))
        undo()
        view.mouseUp(with: mouse(CGPoint(x: 300, y: 400), .leftMouseUp))
        precondition(page.annotations.isEmpty)
        view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), .leftMouseDown))
        view.mouseDragged(with: mouse(CGPoint(x: 300, y: 400), .leftMouseDragged))
        view.mouseUp(with: mouse(CGPoint(x: 300, y: 400), .leftMouseUp))
        view.selectedAnnotationTool = .eraser
        view.eraserStyle = EraserStyle(diameter: 12, mode: .wholeStroke)
        view.mouseDown(with: mouse(CGPoint(x: 200, y: 400), .leftMouseDown))
        precondition(page.annotations.isEmpty)
        undo()
        view.mouseUp(with: mouse(CGPoint(x: 200, y: 400), .leftMouseUp))
        precondition(page.annotations.count == 1, "Releasing the eraser after undo must not erase again")
        undo()
        precondition(page.annotations.isEmpty)
        view.selectedAnnotationTool = .pen

        view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), .leftMouseDown))
        let endPoint = CGPoint(x: 300, y: 440)
        view.mouseDragged(with: mouse(endPoint, .leftMouseDragged))
        page.rotation = 90
        view.scaleFactor *= 1.25
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        let rotatedLayer = overlay().layer!.sublayers!.last as! CAShapeLayer
        let expected = overlay().convert(view.convert(endPoint, from: page), from: view)
        precondition(hypot(rotatedLayer.path!.currentPoint.x - expected.x,
                           rotatedLayer.path!.currentPoint.y - expected.y) < 0.01,
                     "Live drawing must remain anchored through zoom and page rotation")
        view.mouseUp(with: mouse(endPoint, .leftMouseUp))
        assertHandoff()
        undo()
        page.rotation = 0
        view.scaleFactor = 1.2
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()

        view.selectedAnnotationTool = .highlighter
        view.highlighterMode = .textUnderline
        view.mouseDown(with: mouse(CGPoint(x: 83, y: 555), .leftMouseDown))
        for sample in 1...40 {
            view.mouseDragged(with: mouse(CGPoint(x: 83 + sample * 5, y: 555), .leftMouseDragged))
            precondition(page.annotations.isEmpty)
        }
        precondition(visibleColoredPixels() > 1000, "Text highlight previews must display immediately")
        view.mouseUp(with: mouse(CGPoint(x: 283, y: 555), .leftMouseUp))
        let highlight = page.annotations.last!
        precondition(highlight.type == "Highlight" && highlight.contents == nil && highlight.popup == nil)
        assertHandoff()
        let saved = PDFDocument(data: document.dataRepresentation()!)!.page(at: 0)!.annotations.last!
        precondition(saved.contents == nil && saved.popup == nil && PaperInkMetadata.read(from: saved).hasPrefix("SimplePDFReaderInk|"),
                     "Saved highlights must remain editable without exposing metadata as notes")
        undo()
        precondition(page.annotations.isEmpty)
        window.orderOut(nil)
        print("PASS: persistent layers, pixel continuity, deferred PDF writes, pause straightening, all shapes, text highlights, no note icons, stable finalization and undo", ProcessInfo.processInfo.systemUptime - startTime)
    }
}
