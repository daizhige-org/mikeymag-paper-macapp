import AppKit
import PDFKit

final class PDFPresentationController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var readerWindow: NSWindow?
    private var originalOptions: NSApplication.PresentationOptions = []
    private var keyMonitor: Any?

    func show(_ document: PDFDocument, pageNumber: Int, from reader: NSWindow?, laserEnabled: Bool = false) {
        guard window == nil, document.pageCount > 0, let screen = reader?.screen ?? NSScreen.main else { return }
        readerWindow = reader
        originalOptions = NSApp.presentationOptions
        let slides = PresentationSlideView(document: document, pageNumber: pageNumber)
        slides.laserEnabled = laserEnabled
        slides.frame = CGRect(origin: .zero, size: screen.frame.size)
        let window = PresentationWindow(contentRect: screen.frame, styleMask: [.borderless],
                                        backing: .buffered, defer: false, screen: screen)
        window.setFrame(screen.frame, display: false)
        window.level = .mainMenu
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = slides
        window.initialFirstResponder = slides
        self.window = window
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) {
            [weak window, weak slides] event in
            guard let window, let slides,
                  event.window === window || (event.type == .keyDown && window.isKeyWindow) else { return event }
            if event.type == .scrollWheel { slides.scrollWheel(with: event); return nil }
            guard event.type == .keyDown else { return nil }
            return slides.handleKey(event) ? nil : event
        }
        NSApp.presentationOptions = originalOptions.union([.autoHideDock, .autoHideMenuBar])
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(slides)
    }

    func close() { window?.close() }

    /// The page (from 1) on screen, if `document` is being presented.
    func pageNumber(in document: PDFDocument) -> Int? {
        guard let slides = window?.contentView as? PresentationSlideView, slides.document === document else { return nil }
        return slides.pageIndex + 1
    }

    /// `next` must have the same pages as `document`.
    func replace(_ document: PDFDocument, with next: PDFDocument) {
        guard let slides = window?.contentView as? PresentationSlideView, slides.document === document else { return }
        slides.document = next
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        window = nil
        NSApp.presentationOptions = originalOptions
        readerWindow?.makeKeyAndOrderFront(nil)
        readerWindow = nil
    }
}

private final class PresentationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class PresentationSlideView: NSView {
    var document: PDFDocument { didSet { needsDisplay = true } }
    private(set) var pageIndex: Int
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    private var scroll = PresentationScroll()
    private var laser: LaserPointerOverlay?
    var laserEnabled = false {
        didSet {
            if !laserEnabled { laser?.clear() }
            window?.invalidateCursorRects(for: self)
            if let window, window.isKeyWindow,
               bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
                let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
                (laserEnabled && slideRect.contains(point) ? LaserPointerStyle.cursor : .arrow).set()
            }
        }
    }

    init(document: PDFDocument, pageNumber: Int) {
        self.document = document
        pageIndex = max(0, min(pageNumber - 1, document.pageCount - 1))
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    func advance(by delta: Int) {
        let next = max(0, min(pageIndex + delta, document.pageCount - 1))
        guard next != pageIndex else { return }
        laser?.clear()
        pageIndex = next
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        if let direction = scroll.turn(delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas,
                                       phase: event.phase, momentum: event.momentumPhase, at: event.timestamp) {
            advance(by: direction)
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.keyCode {
        case 123, 126, 116: advance(by: -1)
        case 124, 125, 121, 49: advance(by: 1)
        case 53: window?.close()
        case 37: laserEnabled.toggle() // L
        default: return false
        }
        return true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if laserEnabled { addCursorRect(slideRect, cursor: LaserPointerStyle.cursor) }
    }

    override func mouseDown(with event: NSEvent) {
        guard laserEnabled, let point = laserPoint(for: event) else { return }
        if laser == nil {
            let overlay = LaserPointerOverlay(frame: bounds)
            overlay.autoresizingMask = [.width, .height]
            addSubview(overlay)
            laser = overlay
        }
        laser?.begin(at: point)
    }

    override func mouseDragged(with event: NSEvent) { laser?.drag(to: laserPoint(for: event)) }
    override func mouseUp(with event: NSEvent) { laser?.end(at: laserPoint(for: event)) }

    private func laserPoint(for event: NSEvent) -> CGPoint? {
        let point = convert(event.locationInWindow, from: nil)
        return slideRect.contains(point) ? (laser?.convert(point, from: self) ?? point) : nil
    }

    private var slideRect: CGRect {
        guard let page = document.page(at: pageIndex) else { return .zero }
        let crop = page.bounds(for: .cropBox)
        let size = page.rotation % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        return CGRect(x: bounds.midX - size.width * scale / 2, y: bounds.midY - size.height * scale / 2,
                      width: size.width * scale, height: size.height * scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
        guard let context = NSGraphicsContext.current?.cgContext,
              let page = document.page(at: pageIndex), let reference = page.pageRef else { return }
        let crop = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let size = rotated ? CGSize(width: crop.height, height: crop.width) : crop.size
        let rect = slideRect
        guard !rect.isEmpty else { return }
        let scale = rect.width / size.width
        context.saveGState()
        context.clip(to: rect)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(rect)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scale, y: scale)
        context.concatenate(reference.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size),
                                                          rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(reference)
        for annotation in page.annotations where annotation.shouldDisplay {
            annotation.draw(with: .cropBox, in: context)
        }
        context.restoreGState()
    }
}

struct PresentationScroll {
    private var lastEvent = -Double.infinity
    private var lastTurn = -Double.infinity
    private var accumulated: CGFloat = 0
    private var turnedInGesture = false

    mutating func turn(delta: CGFloat, precise: Bool, phase: NSEvent.Phase,
                       momentum: NSEvent.Phase, at time: TimeInterval) -> Int? {
        guard momentum.isEmpty else { return nil }
        if phase.contains(.began) || time - lastEvent > 0.24 {
            accumulated = 0
            turnedInGesture = false
        }
        lastEvent = time
        if phase.contains(.ended) || phase.contains(.cancelled) {
            accumulated = 0
            return nil
        }
        guard delta != 0 else { return nil }
        if precise {
            guard !turnedInGesture else { return nil }
            if accumulated.sign != delta.sign { accumulated = 0 }
            accumulated += delta
            guard abs(accumulated) >= 26 else { return nil }
            turnedInGesture = true
        } else {
            guard time - lastTurn >= 0.19 else { return nil }
        }
        lastTurn = time
        return delta < 0 ? 1 : -1
    }
}
