import AppKit
import CoreText
import PDFKit

// Pinching must zoom with every tool and over every part of the page, not only over text.
@main struct PinchZoomRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<3 {
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 60, y: 600)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Pinch over selectable text",
                attributes: [.font: NSFont.systemFont(ofSize: 24)])), context)
            context.endPDFPage()
        }
        context.closePDF()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
        window.contentView = content
        let view = TrackingPDFView(frame: content.bounds)
        content.addSubview(view)
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data as Data)!
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        window.orderFront(nil)
        let page = view.document!.page(at: 0)!
        // PDFKit finishes a gesture a little later, and can then still write the scale. Wait for it to stop.
        func settle() {
            let deadline = Date(timeIntervalSinceNow: 3)
            var last = view.scaleFactor, unchanged = 0
            while unchanged < 6, Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
                unchanged = view.scaleFactor == last ? unchanged + 1 : 0
                last = view.scaleFactor
            }
        }

        // Public API cannot create a trackpad gesture, so this fills in the raw event fields.
        func gesture(_ amount: Double, phase: Int64, at point: CGPoint) -> NSEvent {
            let event = CGEvent(source: nil)!
            event.type = CGEventType(rawValue: 29)!
            event.setIntegerValueField(CGEventField(rawValue: 110)!, value: 8)
            event.setDoubleValueField(CGEventField(rawValue: 113)!, value: amount)
            event.setIntegerValueField(CGEventField(rawValue: 132)!, value: phase)
            let screen = window.convertPoint(toScreen: point)
            event.location = CGPoint(x: screen.x, y: NSScreen.screens[0].frame.height - screen.y)
            let result = NSEvent(cgEvent: event)!
            precondition(result.type == .magnify)
            return result
        }
        func zoomed(_ step: Double, from scale: CGFloat) -> Bool {
            step > 0 ? view.scaleFactor / scale >= 1.05 : view.scaleFactor / scale <= 0.95
        }
        func pinch(_ step: Double, at viewPoint: CGPoint) {
            let point = view.convert(viewPoint, to: nil)
            let hit = content.hitTest(content.superview!.convert(point, from: nil))!
            for (amount, phase) in [(0.0, 1), (step, 4), (step, 4), (0.0, 8)] as [(Double, Int64)] {
                hit.magnify(with: gesture(amount, phase: phase, at: point))
            }
            settle()
        }

        var failures: [String] = []
        for tool in [AnnotationTool.browse, .pen, .highlighter, .eraser, .textBox, .areaSnapshot] {
            view.selectedAnnotationTool = tool
            for fits in [true, false] {
                for (name, pagePoint) in [("text", CGPoint(x: 150, y: 607)), ("blank paper", CGPoint(x: 400, y: 450)),
                                          ("margin", nil)] as [(String, CGPoint?)] {
                    for step in [0.15, -0.15] {
                        // The end of the last gesture can still undo a reset, so repeat it until it holds.
                        let deadline = Date(timeIntervalSinceNow: 3)
                        func isReset() -> Bool {
                            view.autoScales == fits &&
                                abs(view.scaleFactor - (fits ? view.scaleFactorForSizeToFit : 1.2)) < 0.001
                        }
                        repeat {
                            view.autoScales = false
                            view.scaleFactor = 1.2
                            view.autoScales = fits
                            view.go(to: page)
                            settle()
                        } while !isReset() && Date() < deadline
                        precondition(isReset(), "start scale \(view.scaleFactor)")
                        let point = pagePoint.map { view.convert($0, from: page) } ?? CGPoint(x: 4, y: 400)
                        let before = view.scaleFactor
                        pinch(step, at: point)
                        if !zoomed(step, from: before) {
                            failures.append("\(tool), \(name), fits \(fits), step \(step): \(before) -> \(view.scaleFactor)")
                        }
                    }
                }
            }
            // At the largest scale there is nothing left to zoom; the gesture must simply end.
            view.autoScales = false
            view.scaleFactor = view.maxScaleFactor
            settle()
            pinch(0.3, at: CGPoint(x: 500, y: 400))
            precondition(view.scaleFactor <= view.maxScaleFactor + 0.001)
        }
        precondition(failures.isEmpty, "No zoom:\n" + failures.joined(separator: "\n"))
        print("PASS pinch zoom with every tool over text, blank paper and margins")
    }
}
