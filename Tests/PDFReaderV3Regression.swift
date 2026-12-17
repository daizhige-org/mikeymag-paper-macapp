import AppKit
import CoreText
import PDFKit

@main struct PDFReaderV3Regression {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        verifyFragmentLayout()
        let data = makeSample()
        let doc = PDFDocument(data: data)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 810, height: 470),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: window.contentView!.bounds)
        window.contentView = view
        window.orderBack(nil)
        view.displayMode = .singlePageContinuous
        view.document = doc
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.layoutDocumentView()
        settle()

        let original = PDFReadingPosition(pageNumber: 2, point: CGPoint(x: 306, y: 469), scale: 1.28)
        view.restoreReadingViewport(original, for: doc)
        settle()
        let saved = view.readingViewport()!
        let page2 = doc.page(at: 1)!
        let page3 = doc.page(at: 2)!
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        view.regionCopyPasteboard = pasteboard
        let selection = page2.selection(for: NSRange(location: 0, length: (page2.string! as NSString).length))!
        view.setCurrentSelection(selection, animate: false)
        view.copy(nil)
        let expected = "Let x2 + y1 be an integer. The bounds hold, respectively, when the graph is complete.\nA new paragraph that stays separate."
        let copied = pasteboard.string(forType: .string)
        precondition(copied == expected, "Copy: \(copied?.debugDescription ?? "<nil>")")
        precondition(pasteboard.availableType(from: [.rtf, .rtfd, .html]) == nil,
                     "Rich PDFKit text must not take priority: \(pasteboard.types ?? [])")
        view.clearSelection()

        var history: [PDFReadingPosition] = []
        view.onNavigationJump = { history.append($0) }
        view.go(to: page3)
        precondition(history == [saved])
        view.restoreReadingViewport(history.removeLast(), for: doc)
        settle()
        assertPosition(view.readingViewport(), equals: saved)
        let link = page2.annotations.first { $0.type == "Link" }!
        if let action = link.action {
            view.perform(action)
        } else {
            view.go(to: link.destination!)
        }
        settle()
        precondition(history.count == 1 && view.readingViewport()?.pageNumber == 3,
                     "Link result: \(history), viewport \(String(describing: view.readingViewport()))")
        view.restoreReadingViewport(history.removeLast(), for: doc)
        settle()
        assertPosition(view.readingViewport(), equals: saved)
        view.go(to: PDFDestination(page: page2, at: CGPoint(x: 70, y: 280)))
        precondition(history.count == 1, "A same-page link should remember its origin too")
        view.restoreReadingViewport(history.removeLast(), for: doc)
        settle()
        assertPosition(view.readingViewport(), equals: saved)
        precondition(history.isEmpty)

        let match = doc.findString("Synthetic page 4, row 24").first!
        let matchPage = match.pages.first!
        let matchBounds = match.bounds(for: matchPage)
        view.revealSearchSelection(match, at: PDFDestination(page: matchPage,
            at: CGPoint(x: matchBounds.midX, y: matchBounds.midY)), on: matchPage)
        settle()
        precondition(history.count == 1 && view.currentSelection?.string == match.string &&
                     view.readingViewport()?.pageNumber == 4, "Search should record exactly one return location")
        view.restoreReadingViewport(history.removeLast(), for: doc)
        settle()
        assertPosition(view.readingViewport(), equals: saved)

        let reopened = PDFDocument(data: data)!
        view.prepareForDocumentChange()
        view.document = reopened
        view.restoreReadingViewport(saved, for: reopened)
        view.reloadPreservingViewport(PDFDocument(data: data)!)
        precondition(view.subviews.contains { $0 is PDFRefreshShield }, "Live refresh should still bridge PDFKit tiles")
        let beforeScroll = view.readingViewport()!
        let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                             wheel1: -115, wheel2: 0, wheel3: 0)!
        scroll.location = window.convertPoint(toScreen: CGPoint(x: 400, y: 200))
        view.scrollWheel(with: NSEvent(cgEvent: scroll)!)
        precondition(!view.subviews.contains { $0 is PDFRefreshShield }, "Old refresh frame survived into scroll")
        settle()
        precondition(view.readingViewport() != beforeScroll)
        precondition(history.isEmpty, "Scrolling or restoring should not record jumps")

        let preview = PDFLinkPreviewView(frame: .zero)
        precondition(preview.layer?.borderWidth == 2.5 && preview.layer?.borderColor != nil)
        window.orderOut(nil)
        print("PASS: generated math PDF, plain-text copy, cross/same-page jump return, fresh reopen and clean scroll, preview border")
    }

    private static func verifyFragmentLayout() {
        let fragments = [
            PDFSelectionText.Fragment(text: "A formula x", bounds: CGRect(x: 20, y: 100, width: 70, height: 10)),
            .init(text: "2", bounds: CGRect(x: 90, y: 109, width: 3, height: 6)),
            .init(text: "continues here.", bounds: CGRect(x: 97, y: 100, width: 64, height: 10)),
            .init(text: "\n\n", bounds: .zero),
            .init(text: "Next line.", bounds: CGRect(x: 20, y: 86, width: 47, height: 10))
        ]
        precondition(PDFSelectionText.joinFragments(fragments) == "A formula x2 continues here. Next line.")
        let wrapped = [
            PDFSelectionText.Fragment(text: "The estimate holds, respectively,", bounds: CGRect(x: 20, y: 100, width: 160, height: 10)),
            .init(text: "when the graph is complete.", bounds: CGRect(x: 20, y: 86, width: 140, height: 10)),
            .init(text: "An indented new paragraph.", bounds: CGRect(x: 36, y: 72, width: 140, height: 10)),
            .init(text: "Continuation.", bounds: CGRect(x: 20, y: 58, width: 55, height: 10)),
            .init(text: "A separate block.", bounds: CGRect(x: 20, y: 22, width: 90, height: 10))
        ]
        precondition(PDFSelectionText.joinFragments(wrapped) ==
            "The estimate holds, respectively, when the graph is complete.\nAn indented new paragraph. Continuation.\nA separate block.")
    }

    private static func makeSample() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let cg = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        func draw(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 13) -> CGFloat {
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text, attributes: [.font: NSFont(name: "Times-Roman", size: size)!]))
            cg.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, cg)
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        for page in 1...4 {
            cg.beginPDFPage(nil)
            if page == 2 {
                cg.setDestination("page-three" as CFString, for: CGRect(x: 62, y: 462, width: 75, height: 14))
                var x = 62 + draw("Let x", x: 62, y: 487)
                x += draw("2", x: x, y: 492, size: 8)
                x += draw(" + y", x: x, y: 487)
                x += draw("1", x: x, y: 484, size: 8)
                _ = draw(" be an integer. The bounds hold, respectively,", x: x, y: 487)
                _ = draw("when the graph is complete.", x: 62, y: 471)
                _ = draw("A new paragraph that stays separate.", x: 62, y: 435)
            } else {
                if page == 3 { cg.addDestination("page-three" as CFString, at: CGPoint(x: 62, y: 488)) }
                for i in 0..<42 {
                    _ = draw("Synthetic page \(page), row \(i): scroll and verify clean text.", x: 62, y: 745 - CGFloat(i * 16))
                }
            }
            cg.endPDFPage()
        }
        cg.closePDF()
        return data as Data
    }

    private static func assertPosition(_ actual: PDFReadingPosition?, equals expected: PDFReadingPosition) {
        guard let actual else { preconditionFailure("Missing restored position") }
        precondition(actual.pageNumber == expected.pageNumber && actual.scale == expected.scale &&
                     hypot(actual.point.x - expected.point.x, actual.point.y - expected.point.y) < 1.5,
                     "Expected \(expected), got \(actual)")
    }

    private static func settle() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.24))
    }
}
