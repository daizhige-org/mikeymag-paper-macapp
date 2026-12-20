import AppKit
import PDFKit

@main struct LaserPointerRegression {
    static func main() {
        func point(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: 0) }
        var trail = LaserTrail()
        trail.add(point(0), at: 10)
        trail.add(point(20), at: 11)
        trail.add(point(40), at: 11.75)
        precondition(!trail.add(point(40), at: 12) && abs(trail.nextExpiration! - 13.55) < 0.0001,
                     "A stationary mouse-up must not reset the expiry")
        trail.breakStroke()
        trail.add(point(80), at: 12.25)
        precondition(!trail.expire(at: 13.54) && trail.strokes.map(\.points) ==
                     [[point(0), point(20), point(40)], [point(80)]], "No part of a stroke may disappear early")
        precondition(trail.expire(at: 13.56) && trail.strokes.map(\.points) == [[point(80)]],
                     "The whole first stroke must disappear without removing the second stroke")
        precondition(trail.expire(at: 14.06) && trail.strokes.isEmpty)

        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 480, height: 320)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<2 {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: 820, height: 620),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: window.contentView!.bounds)
        window.contentView = view
        view.displayMode = .singlePage
        view.document = document
        view.scaleFactor = 1
        window.orderBack(nil)
        view.layoutDocumentView()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))

        func event(_ kind: NSEvent.EventType, at location: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let inside = view.convert(view.convert(CGPoint(x: 125, y: 120), from: page), to: nil)
        let margin = view.convert(CGPoint(x: 4, y: view.bounds.midY), to: nil)
        precondition(view.annotationPagePoint(at: inside) != nil && view.annotationPagePoint(at: margin) == nil)
        var modifications = 0
        view.onDocumentModified = { modifications += 1 }
        view.selectedAnnotationTool = .pen
        view.penMode = .laserPointer
        view.mouseDown(with: event(.leftMouseDown, at: margin))
        precondition(!view.subviews.contains(where: { $0 is LaserPointerOverlay }))
        view.mouseDown(with: event(.leftMouseDown, at: inside))
        view.mouseDragged(with: event(.leftMouseDragged, at: CGPoint(x: inside.x + 95, y: inside.y)))
        view.mouseUp(with: event(.leftMouseUp, at: CGPoint(x: inside.x + 95, y: inside.y)))
        guard let overlay = view.subviews.first(where: { $0 is LaserPointerOverlay }) else {
            preconditionFailure("Laser did not create a temporary overlay")
        }
        precondition(overlay.hitTest(inside) == nil)

        func bitmap(of overlay: NSView) -> NSBitmapImageRep {
            let picture = overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds)!
            overlay.cacheDisplay(in: overlay.bounds, to: picture)
            return picture
        }
        func hasRedPixels(_ overlay: NSView) -> Bool {
            let picture = bitmap(of: overlay)
            let bytes = picture.bitmapData!
            for y in 0..<picture.pixelsHigh {
                for x in 0..<picture.pixelsWide {
                    let offset = y * picture.bytesPerRow + x * picture.samplesPerPixel
                    if bytes[offset] > 190 && bytes[offset + 1] < 100 && bytes[offset + 2] < 100 { return true }
                }
            }
            return false
        }
        let shape = bitmap(of: overlay)
        let local = overlay.convert(inside, from: nil)
        let scale = CGFloat(shape.pixelsWide) / overlay.bounds.width
        let column = Int((local.x + 48) * scale)
        var solid = 0, halo = [CGFloat]()
        for row in 0..<shape.pixelsHigh {
            let color = shape.colorAt(x: column, y: row)!.usingColorSpace(.deviceRGB)!
            guard color.redComponent > color.greenComponent + 0.05, color.alphaComponent > 0.04 else { continue }
            if color.alphaComponent > 0.95 { solid += 1 } else { halo.append(color.alphaComponent) }
        }
        precondition(solid >= Int(scale) && !halo.isEmpty && solid + halo.count <= Int(9 * scale),
                     "The laser should have a solid red core with a narrow translucent halo: \(solid), \(halo)")
        precondition((halo.max() ?? 0) - (halo.min() ?? 0) > 0.16, "The halo must soften toward its outer edge")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.38))
        precondition(hasRedPixels(overlay), "The trail must remain visible until the 1.8-second timeout")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.57))
        precondition(!hasRedPixels(overlay), "The trail must expire without more pointer events")
        precondition(page.annotations.isEmpty && modifications == 0 && view.undoManager?.canUndo != true,
                     "Laser gestures must not modify the PDF or add undo operations")

        let slide = PresentationSlideView(document: document, pageNumber: 1)
        slide.frame = view.frame
        window.contentView = slide
        slide.laserEnabled = true
        let slideCenter = slide.convert(CGPoint(x: slide.bounds.midX, y: slide.bounds.midY), to: nil)
        slide.mouseDown(with: event(.leftMouseDown, at: slideCenter))
        slide.mouseUp(with: event(.leftMouseUp, at: slideCenter))
        let slideOverlay = slide.subviews.first(where: { $0 is LaserPointerOverlay })!
        precondition(hasRedPixels(slideOverlay))
        slide.advance(by: 1)
        precondition(slide.pageIndex == 1 && !hasRedPixels(slideOverlay))
        precondition((0..<document.pageCount).allSatisfy { document.page(at: $0)!.annotations.isEmpty })
        window.orderOut(nil)
        print("PASS: whole-stroke expiry after 1.8 seconds, visible gradient, reader and presentation overlays, and no annotations or undo")
    }
}
