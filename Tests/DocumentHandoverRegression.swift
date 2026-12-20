import AppKit
import PDFKit

// A DjVu book is shown before it is complete. When the complete document replaces the early one,
// every kind of annotation must look the same, be saved, and stay editable.
@main
struct DocumentHandoverRegression {
    static func main() {
        _ = NSApplication.shared
        let early = blank(), next = blank()
        let page = early.page(at: 1)!
        let added = annotations()
        added.values.forEach(page.addAnnotation)
        let hidden = square(at: 350); hidden.shouldDisplay = false
        page.addAnnotation(hidden)
        let removed = square(at: 420) // for example erased; undo can bring it back

        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 500, height: 700))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        view.document = early
        view.rebuildTrackedInkStrokes()
        let before = page.annotations.count
        let handover = view.continueInOtherVersion(next)!
        let target = next.page(at: 1)!
        precondition(view.document === next && target.annotations.count == before && page.annotations.count == before)

        for (name, old) in added {
            let new = handover.annotation(for: old)
            precondition(new !== old && new.page === target && type(of: new) == type(of: old), name)
            precondition(pixels(new) == pixels(old) && pixels(old).contains { $0 != 255 }, "\(name) looks different")
            precondition(new.value(forAnnotationKey: .name) as? String == old.value(forAnnotationKey: .name) as? String, name)
            precondition(PaperInkMetadata.read(from: new) == PaperInkMetadata.read(from: old), name)
        }
        precondition(!handover.annotation(for: hidden).shouldDisplay)

        let back = handover.annotation(for: removed)
        precondition(back.page == nil && handover.annotation(for: removed) === back)
        target.addAnnotation(back)

        // PDFKit leaves out annotations that belonged to another document, without an error.
        view.prepareForDocumentChange()
        let saved = PDFDocument(data: next.dataRepresentation()!)!
        precondition(saved.page(at: 1)!.annotations.count == before + 1, "saved \(saved.page(at: 1)!.annotations.count) of \(before + 1)")
        PaperTextAnnotation.restoreAnnotations(in: saved)
        PaperImageAnnotation.restoreAnnotations(in: saved)
        let text = saved.page(at: 1)!.annotations.compactMap { $0 as? PaperTextAnnotation }
        precondition(text.count == 1 && text[0].attributedText.string == "Note 批注")
        precondition(saved.page(at: 1)!.annotations.filter { $0 is PaperImageAnnotation }.count == 1)

        // A second exchange starts from rebuilt annotations.
        let last = blank()
        _ = PDFDocumentHandover(from: next, to: last)
        precondition(PDFDocument(data: last.dataRepresentation()!)!.page(at: 1)!.annotations.count == before + 1)
        print("PASS annotations, their look, undo objects and saving across document versions")
    }

    static func annotations() -> [String: PDFAnnotation] {
        let ink = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 100, height: 60), forType: .ink, withProperties: nil)
        ink.color = NSColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 0.7)
        let border = PDFBorder(); border.lineWidth = 4; ink.border = border
        let path = NSBezierPath(); path.lineWidth = 4; path.lineCapStyle = .round
        path.move(to: CGPoint(x: 5, y: 5)); path.line(to: CGPoint(x: 50, y: 50)); path.line(to: CGPoint(x: 90, y: 10))
        ink.add(path)
        PaperInkMetadata.write("SimplePDFReaderInk|4|25,25;70,70;110,30", to: ink)

        let highlight = PDFAnnotation(bounds: CGRect(x: 20, y: 100, width: 120, height: 14), forType: .highlight, withProperties: nil)
        highlight.color = .yellow
        highlight.quadrilateralPoints = [CGPoint(x: 0, y: 14), CGPoint(x: 120, y: 14), .zero, CGPoint(x: 120, y: 0)].map { NSValue(point: $0) }

        let text = PaperTextAnnotation(text: NSAttributedString(string: "Note 批注", attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.blue]),
                                       topLeft: CGPoint(x: 20, y: 200), maximumWidth: 150, fontSize: 16)
        let context = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0.6, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 25, height: 20))
        let size = CGSize(width: 40, height: 20)
        let picture = PDFRegionSnapshot(png: PDFRegionSnapshot.encodePNG(context.makeImage()!, pointSize: size)!, pointSize: size, pageRotation: 90)
        return ["ink": ink, "highlight": highlight, "text": text, "square": square(at: 300),
                "image": PaperImageAnnotation(snapshot: picture, bounds: CGRect(x: 20, y: 230, width: 30, height: 60))]
    }

    static func square(at y: CGFloat) -> PDFAnnotation {
        let square = PDFAnnotation(bounds: CGRect(x: 20, y: y, width: 80, height: 40), forType: .square, withProperties: nil)
        square.color = .purple
        let border = PDFBorder(); border.lineWidth = 3; square.border = border
        return square
    }

    static func pixels(_ annotation: PDFAnnotation) -> [UInt8] {
        let context = CGContext(data: nil, width: 200, height: 500, bitsPerComponent: 8, bytesPerRow: 800, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 200, height: 500))
        annotation.draw(with: .mediaBox, in: context)
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 800 * 500))
    }

    static func blank() -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 400, height: 500)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<3 { context.beginPDFPage(nil); context.endPDFPage() }
        context.closePDF()
        return PDFDocument(data: data as Data)!
    }
}
