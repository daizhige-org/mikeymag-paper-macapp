import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct PDFRegionSelectionRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for index in 0..<3 {
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 60, y: 720)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
                string: "Paper region selection - page \(index + 1)",
                attributes: [.font: NSFont.systemFont(ofSize: 18)])), context)
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let link = PDFAnnotation(bounds: CGRect(x: 80, y: 550, width: 80, height: 30), forType: .link, withProperties: nil)
        link.destination = PDFDestination(page: document.page(at: 1)!, at: CGPoint(x: 60, y: 700))
        page.addAnnotation(link)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 850),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1100, height: 850))
        window.contentView = view
        view.document = document
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.scaleFactor = 1
        window.orderFront(nil)
        view.layoutDocumentView()
        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12)) }
        settle()
        var modifications = 0
        var actions: [PDFRegionSelectionAction] = []
        view.regionCopyPasteboard = NSPasteboard.withUniqueName()
        defer { view.regionCopyPasteboard.releaseGlobally() }
        view.onDocumentModified = { modifications += 1 }
        view.onRegionSelectionAction = { action, region in
            precondition(region.page === page && !region.bounds.isEmpty)
            actions.append(action)
        }
        view.selectedAnnotationTool = .areaSnapshot
        precondition(!AnnotationTool.areaSnapshot.showsOptionsBar)
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        func drag(from start: CGPoint, to end: CGPoint) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
            view.mouseDown(with: event(.leftMouseDown, view.convert(start, from: page)))
            view.mouseDragged(with: event(.leftMouseDragged, view.convert(end, from: page)))
            view.mouseUp(with: event(.leftMouseUp, view.convert(end, from: page)))
        }
        func descendants(of parent: NSView) -> [NSView] {
            parent.subviews.flatMap { [$0] + descendants(of: $0) }
        }
        func menuButtons() -> [NSButton] {
            descendants(of: view).compactMap { $0 as? NSButton }
                .filter { ["复制", "收藏"].contains($0.title) }.sorted { $0.tag < $1.tag }
        }
        func showMenu(at pagePoint: CGPoint) {
            let viewPoint = view.convert(pagePoint, from: page)
            view.rightMouseDown(with: event(.rightMouseDown, viewPoint))
            let buttons = menuButtons()
            precondition(buttons.map(\.title) == ["复制", "收藏"])
            let menu = buttons[0].superview!
            let rect = view.convert(menu.bounds, from: menu)
            precondition(rect.minY > viewPoint.y && view.bounds.contains(rect), "Menu must be above the click and inside the reader")
            precondition(menu.layer?.cornerRadius == 5)
            for (index, button) in buttons.enumerated() {
                precondition(button.frame == CGRect(x: CGFloat(index) * 56, y: 0, width: 56, height: 30))
                for corner in [CGPoint(x: 1, y: 1), CGPoint(x: 55, y: 29)] {
                    let point = view.convert(corner, from: button)
                    precondition(view.hitTest(view.convert(point, to: view.superview)) === button,
                                 "The entire menu button must accept clicks, not only its title")
                }
            }
        }
        let corners = [CGPoint(x: 100, y: 550), CGPoint(x: 400, y: 350)]
        for pair in [(corners[0], corners[1]), (corners[1], corners[0]),
                     (CGPoint(x: 100, y: 350), CGPoint(x: 400, y: 550)),
                     (CGPoint(x: 400, y: 550), CGPoint(x: 100, y: 350))] {
            drag(from: pair.0, to: pair.1)
            precondition(view.selectedRegion?.bounds == CGRect(x: 100, y: 350, width: 300, height: 200))
        }
        drag(from: CGPoint(x: 100, y: 550), to: CGPoint(x: 100, y: 550))
        precondition(view.selectedRegion == nil, "A click alone must not leave an unusable selection")
        drag(from: corners[0], to: CGPoint(x: -500, y: -500))
        precondition(view.selectedRegion?.bounds == CGRect(x: 0, y: 0, width: 100, height: 550),
                     "Dragging outside the page must stay within the starting page")
        drag(from: corners[0], to: corners[1])
        let savedBounds = view.selectedRegion!.bounds
        let pasteboardChangeCount = NSPasteboard.general.changeCount
        for action in PDFRegionSelectionAction.allCases {
            showMenu(at: CGPoint(x: 250, y: 450))
            menuButtons()[PDFRegionSelectionAction.allCases.firstIndex(of: action)!].performClick(nil)
            precondition(menuButtons().isEmpty && view.selectedRegion?.bounds == savedBounds)
        }
        precondition(actions == PDFRegionSelectionAction.allCases)
        precondition(NSPasteboard.general.changeCount == pasteboardChangeCount, "Regression tests must not overwrite the user's clipboard")
        precondition(PDFRegionSnapshot.read(from: view.regionCopyPasteboard) != nil)
        showMenu(at: CGPoint(x: 250, y: 450))
        view.scrollWheel(with: NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: -100, wheel2: 0, wheel3: 0)!)!)
        settle()
        precondition(menuButtons().isEmpty && view.selectedRegion?.bounds == savedBounds)
        view.scaleFactor = 1.25
        settle()
        let outline = descendants(of: view).flatMap { $0.layer?.sublayers ?? [] }
            .compactMap { $0 as? CAShapeLayer }.first { $0.lineWidth == 1 && $0.fillColor == nil && $0.path != nil }!
        let expected = view.convert(savedBounds, from: page)
        precondition(abs(outline.path!.boundingBox.width - expected.width) < 0.01)
        precondition(abs(outline.path!.boundingBox.minY - expected.minY) < 0.01)
        page.rotation = 90
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        settle()
        let rotated = view.convert(savedBounds, from: page)
        precondition(abs(outline.path!.boundingBox.width - rotated.width) < 0.01)
        precondition(abs(outline.path!.boundingBox.height - rotated.height) < 0.01)
        page.rotation = 0
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        settle()
        let center = CGPoint(x: expected.midX, y: expected.midY)
        precondition(view.hitTest(view.convert(center, to: view.superview)) === view)
        view.rightMouseDown(with: event(.rightMouseDown, CGPoint(x: 5, y: 5)))
        precondition(menuButtons().isEmpty && view.selectedRegion != nil)
        view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        precondition(view.selectedRegion == nil)
        view.go(to: page)
        view.scaleFactor = 1
        settle()
        drag(from: CGPoint(x: 90, y: 560), to: CGPoint(x: 350, y: 400))
        precondition(view.currentPage === page, "Dragging over links must select a region, not navigate")
        view.selectedAnnotationTool = .pen
        precondition(view.selectedRegion == nil && menuButtons().isEmpty)
        view.selectedAnnotationTool = .areaSnapshot
        drag(from: corners[0], to: corners[1])
        showMenu(at: CGPoint(x: 250, y: 450))
        if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-region-selection.png"))
        }
        view.prepareForDocumentChange()
        precondition(view.selectedRegion == nil && menuButtons().isEmpty)
        precondition(modifications == 0 && page.annotations.count == 1 && page.annotations[0] === link)
        window.orderOut(nil)
        print("PASS: region drag in all directions, persistent transparent outline, full-button menu hit areas and extension callbacks, scroll/zoom alignment, link isolation, Escape/tool/document cleanup; no PDF or clipboard changes")
    }
}
