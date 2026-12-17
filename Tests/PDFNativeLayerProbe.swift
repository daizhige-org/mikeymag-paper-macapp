import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct PDFNativeLayerProbe {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let cg = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for page in 0..<8 {
            cg.beginPDFPage(nil)
            for line in 0..<62 {
                cg.textPosition = CGPoint(x: 45, y: 765 - line * 12)
                let text = NSAttributedString(string: "Page \(page), line \(line): An in-line expression x + 2y = z, with a fixed scroll reference.",
                                              attributes: [.font: NSFont.systemFont(ofSize: 12)])
                CTLineDraw(CTLineCreateWithAttributedString(text), cg)
            }
            cg.endPDFPage()
        }
        cg.closePDF()
        let frame = CGRect(x: 0, y: 0, width: 850, height: 520)
        func document() -> PDFDocument { PDFDocument(data: data as Data)! }
        func host(_ view: PDFView) -> NSWindow {
            let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.setFrameOrigin(CGPoint(x: -3000, y: 0))
            window.contentView = view
            window.orderBack(nil)
            view.displayMode = .singlePageContinuous
            view.document = document()
            view.autoScales = false
            view.minScaleFactor = 0.1
            view.maxScaleFactor = 8
            return window
        }
        func runLoop(_ delay: TimeInterval = 0.12) {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: delay))
        }
        func nativeScales(_ view: PDFView) -> [String: [CGFloat]] {
            func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
            return Dictionary(grouping: layers(view.documentView!.layer!).filter {
                ["PDFPageLayer", "PDFPageLayerSelectionEffect"].contains(String(describing: type(of: $0)))
            }, by: { String(describing: type(of: $0)) }).mapValues { $0.map(\.contentsScale).sorted() }
        }
        func bitmap(_ view: NSView) -> NSBitmapImageRep {
            view.displayIfNeeded()
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            return image
        }
        func compare(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (mismatch: Double, worstStrip: Double, ink: Int) {
            precondition(a.pixelsWide == b.pixelsWide && a.pixelsHigh == b.pixelsHigh)
            let width = a.pixelsWide, height = a.pixelsHigh, margin = 36
            func grayscale(_ image: NSBitmapImageRep) -> [UInt8] {
                (0..<(width * height)).map { index in
                    let gray = image.colorAt(x: index % width, y: index / width)!.usingColorSpace(.deviceRGB)!.redComponent
                    return UInt8(min(max(gray, 0), 1) * 255)
                }
            }
            let actual = grayscale(a), expected = grayscale(b)
            let columns = (width - 2 * margin + 15) / 16
            var best = (mismatch: 1.0, worstStrip: 1.0, ink: 0)
            // The wheel and programmatic restores can land on different pixel phases.
            // Align the whole image once, then check that no individual strip is displaced.
            for dy in -2...2 {
                for dx in -2...2 {
                    var mismatches = [Int](repeating: 0, count: columns)
                    var samples = mismatches
                    var ink = 0
                    for y in stride(from: margin, to: height - margin, by: 2) {
                        for x in stride(from: margin, to: width - margin, by: 2) {
                            let qa = actual[y * width + x], qb = expected[(y + dy) * width + x + dx]
                            if min(qa, qb) < 128 { ink += 1 }
                            let strip = (x - margin) / 16
                            if abs(Int(qa) - Int(qb)) > 90 { mismatches[strip] += 1 }
                            samples[strip] += 1
                        }
                    }
                    let mismatch = Double(mismatches.reduce(0, +)) / Double(samples.reduce(0, +))
                    if mismatch < best.mismatch {
                        let worst = zip(mismatches, samples).map { Double($0) / Double($1) }.max()!
                        best = (mismatch, worst, ink)
                    }
                }
            }
            return best
        }

        let initial = TrackingPDFView(frame: frame)
        let first = host(initial)
        initial.restoreReadingViewport(.init(pageNumber: 3, point: CGPoint(x: 290, y: 570), scale: 1.42), for: initial.document!)
        runLoop()
        let saved = initial.readingViewport()!
        first.close()

        let reopened = TrackingPDFView(frame: frame)
        let reopenWindow = host(reopened)
        reopened.restoreReadingViewport(saved, for: reopened.document!)
        runLoop()
        for step in 0..<4 {
            if step > 0 {
                let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -143, wheel2: 0, wheel3: 0)!
                wheel.location = reopenWindow.convertPoint(toScreen: CGPoint(x: 400, y: 220))
                reopened.scrollWheel(with: NSEvent(cgEvent: wheel)!)
                runLoop()
            }
            let position = reopened.readingViewport()!
            let clean = TrackingPDFView(frame: frame)
            let cleanWindow = host(clean)
            clean.restoreReadingViewport(position, for: clean.document!)
            runLoop()
            let reference = PDFView(frame: frame)
            let referenceWindow = host(reference)
            reference.scaleFactor = 1.42
            reference.go(to: reference.document!.page(at: position.pageNumber - 1)!)
            reference.layoutDocumentView()
            reference.layoutSubtreeIfNeeded()
            runLoop()
            let actualScales = nativeScales(reopened)
            for (kind, expected) in nativeScales(reference) {
                guard let scales = actualScales[kind], !scales.isEmpty else { continue }
                precondition(scales.allSatisfy { scale in expected.contains { abs(scale - $0) < 0.01 } },
                             "\(kind) native \(expected), Paper \(scales)")
            }
            referenceWindow.close()
            let actual = bitmap(reopened), expected = bitmap(clean)
            let check = compare(actual, expected)
            let matches = check.ink > 1_000 && check.mismatch < 0.10 && check.worstStrip < 0.18
            if !matches {
                let temp = FileManager.default.temporaryDirectory
                try! actual.representation(using: .png, properties: [:])!.write(to: temp.appendingPathComponent("Paper-ghost-actual.png"))
                try! expected.representation(using: .png, properties: [:])!.write(to: temp.appendingPathComponent("Paper-ghost-expected.png"))
            }
            precondition(matches, "Step \(step): \(check), actual \(position), expected \(String(describing: clean.readingViewport()))")
            print("Frame \(step): \(check.ink) ink samples; pixel mismatch \(check.mismatch), worst strip \(check.worstStrip)")
            cleanWindow.close()
        }
        reopenWindow.close()
        print("PASS: reopened and scrolled generated PDF matches a clean viewport without changing PDFKit layer scales")
    }
}
