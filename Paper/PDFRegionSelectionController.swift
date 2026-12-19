import AppKit
import PDFKit
import QuartzCore

enum PDFRegionSelectionAction: CaseIterable {
    case copy, favorite

    var title: String {
        switch self {
        case .copy: return "复制"
        case .favorite: return "收藏"
        }
    }
}

// Page coordinates keep this temporary region aligned through scrolling and zooming.
struct PDFRegionSelection {
    let page: PDFPage
    let bounds: CGRect
}

final class PDFRegionSelectionController {
    var onAction: ((PDFRegionSelectionAction, PDFRegionSelection) -> Void)?
    private(set) var selection: PDFRegionSelection?
    private enum Interaction {
        case creating(start: CGPoint)
        case moving(start: CGPoint, bounds: CGRect)
        case resizing(anchor: CGPoint, corner: CGPoint, pointerOffset: CGPoint)
    }
    private var interaction: Interaction?
    private var interactionStartViewPoint: CGPoint?
    private var hasDragged = false
    private weak var pdfView: PDFView?
    private let overlay: PDFRegionSelectionOverlay
    private var menu: PDFRegionSelectionMenu?
    private var outsideClickMonitor: Any?
    private var viewportLayoutPending = false
    var isMenuVisible: Bool { menu != nil }

    init(pdfView: PDFView) {
        self.pdfView = pdfView
        overlay = PDFRegionSelectionOverlay(frame: pdfView.bounds)
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(viewportDidChange), name: name, object: pdfView)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
    }

    func begin(at viewPoint: CGPoint) {
        guard let pdfView else { return }
        guard pdfView.bounds.contains(viewPoint) else {
            handleClickOutsideReader()
            return
        }
        interaction = nil
        interactionStartViewPoint = viewPoint
        hasDragged = false
        if let selection, selection.page.document === pdfView.document {
            let point = pdfView.convert(viewPoint, to: selection.page)
            if let handle = cornerHandle(at: viewPoint) {
                dismissMenu()
                interaction = .resizing(anchor: handle.opposite, corner: handle.point,
                    pointerOffset: CGPoint(x: handle.point.x - point.x, y: handle.point.y - point.y))
                pdfView.window?.makeFirstResponder(pdfView)
            } else if selection.bounds.contains(point) {
                dismissMenu()
                interaction = .moving(start: point, bounds: selection.bounds)
                pdfView.window?.makeFirstResponder(pdfView)
            } else {
                handleClickOutsideReader()
            }
            return
        }
        clear()
        guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
        let point = clamped(pdfView.convert(viewPoint, to: page), on: page)
        guard point.x.isFinite, point.y.isFinite else { return }
        interaction = .creating(start: point)
        interactionStartViewPoint = viewPoint
        selection = PDFRegionSelection(page: page, bounds: CGRect(origin: point, size: .zero))
        pdfView.window?.makeFirstResponder(pdfView)
        pdfView.addSubview(overlay, positioned: .above, relativeTo: nil)
        installOutsideClickMonitor()
        layoutSelection()
    }

    func drag(to viewPoint: CGPoint) {
        guard let pdfView, let interaction, let selection, let startViewPoint = interactionStartViewPoint,
              selection.page.document === pdfView.document else { return }
        if !hasDragged {
            let dx = viewPoint.x - startViewPoint.x
            let dy = viewPoint.y - startViewPoint.y
            guard dx * dx + dy * dy >= 4 else { return }
            hasDragged = true
        }
        let page = selection.page
        let point = pdfView.convert(viewPoint, to: page)
        guard point.x.isFinite, point.y.isFinite else { return }
        let bounds: CGRect
        switch interaction {
        case .creating(let start):
            bounds = normalizedRect(from: start, to: clamped(point, on: page))
        case .moving(let start, let original):
            let box = page.bounds(for: pdfView.displayBox)
            let origin = CGPoint(
                x: min(max(original.minX + point.x - start.x, box.minX), box.maxX - original.width),
                y: min(max(original.minY + point.y - start.y, box.minY), box.maxY - original.height))
            bounds = CGRect(origin: origin, size: original.size)
        case .resizing(let anchor, let corner, let offset):
            let box = page.bounds(for: pdfView.displayBox)
            let minimumSpan = 8 / max(pdfView.scaleFactor, 0.1)
            let end = CGPoint(
                x: resizedCoordinate(point.x + offset.x, anchor: anchor.x, original: corner.x,
                                     lower: box.minX, upper: box.maxX, minimumSpan: minimumSpan),
                y: resizedCoordinate(point.y + offset.y, anchor: anchor.y, original: corner.y,
                                     lower: box.minY, upper: box.maxY, minimumSpan: minimumSpan))
            bounds = normalizedRect(from: anchor, to: end)
        }
        self.selection = PDFRegionSelection(page: page, bounds: bounds)
        layoutSelection()
    }

    func end(at viewPoint: CGPoint) {
        guard let interaction else { return }
        drag(to: viewPoint)
        self.interaction = nil
        interactionStartViewPoint = nil
        hasDragged = false
        if case .creating = interaction {
            guard let rect = selectionViewBounds, rect.width >= 3, rect.height >= 3 else {
                clear()
                return
            }
        }
        layoutSelection()
    }

    func clear() {
        dismissMenu()
        interaction = nil
        interactionStartViewPoint = nil
        hasDragged = false
        selection = nil
        overlay.outline.path = nil
        overlay.handles.path = nil
        overlay.removeFromSuperview()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    @discardableResult func showMenu(at viewPoint: CGPoint) -> Bool {
        dismissMenu()
        guard let pdfView, interaction == nil, let selection,
              selection.page.document === pdfView.document,
              pdfView.bounds.contains(viewPoint),
              selection.bounds.contains(pdfView.convert(viewPoint, to: selection.page)) else { return false }
        let menu = PDFRegionSelectionMenu { [weak self] action in
            guard let self, let pdfView = self.pdfView,
                  selection.page.document === pdfView.document else { return }
            self.dismissMenu()
            self.onAction?(action, selection)
        }
        let point = overlay.convert(viewPoint, from: pdfView)
        let visible = overlay.bounds.insetBy(dx: 4, dy: 4)
        var origin = CGPoint(x: point.x - menu.frame.width / 2, y: point.y + 6)
        if origin.y + menu.frame.height > visible.maxY { origin.y = point.y - menu.frame.height - 6 }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - menu.frame.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - menu.frame.height)
        menu.setFrameOrigin(origin)
        overlay.addSubview(menu)
        self.menu = menu
        pdfView.window?.invalidateCursorRects(for: pdfView)
        return true
    }

    private func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.observeMouseDown(with: event)
            return event
        }
    }

    func observeMouseDown(with event: NSEvent) {
        guard let pdfView, selection != nil, interaction == nil else { return }
        if event.window === pdfView.window {
            let point = pdfView.convert(event.locationInWindow, from: nil)
            let hit = pdfView.hitTest(pdfView.convert(point, to: pdfView.superview))
            // Reader clicks are handled by begin/showMenu, with the menu state still intact.
            if pdfView.bounds.contains(point), !(hit is NSScroller) { return }
        }
        if event.type == .rightMouseDown {
            dismissMenu()
        } else if event.type == .leftMouseDown {
            handleClickOutsideReader()
        }
    }

    func handleClickOutsideReader() {
        guard interaction == nil else { return }
        if isMenuVisible {
            dismissMenu()
        } else {
            clear()
        }
    }

    func dismissMenu() {
        menu?.removeFromSuperview()
        menu = nil
    }

    func menuHitTest(at viewPoint: CGPoint) -> NSView? {
        guard let pdfView, let menu else { return nil }
        return menu.hitTest(overlay.convert(viewPoint, from: pdfView))
    }

    var selectionViewBounds: CGRect? {
        guard let pdfView, let selection, selection.page.document === pdfView.document else { return nil }
        return pdfView.convert(selection.bounds, from: selection.page)
    }

    func layoutSelection() {
        guard let pdfView, let rect = selectionViewBounds else {
            if selection != nil { clear() }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlay.frame = pdfView.bounds
        overlay.outline.frame = overlay.bounds
        overlay.outline.contentsScale = pdfView.window?.backingScaleFactor ?? 2
        overlay.outline.path = rect.isEmpty ? nil : CGPath(rect: overlay.convert(rect, from: pdfView), transform: nil)
        overlay.handles.frame = overlay.bounds
        overlay.handles.contentsScale = overlay.outline.contentsScale
        let handlePath = CGMutablePath()
        if let selection, !rect.isEmpty {
            if case .creating = interaction {
                overlay.handles.path = nil
            } else {
                for corner in corners(of: selection.bounds) {
                    let point = overlay.convert(pdfView.convert(corner.point, from: selection.page), from: pdfView)
                    handlePath.addEllipse(in: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
                }
                overlay.handles.path = handlePath
            }
        } else {
            overlay.handles.path = nil
        }
        CATransaction.commit()
    }

    func cursor(at viewPoint: CGPoint) -> NSCursor {
        if menuHitTest(at: viewPoint) != nil { return .arrow }
        if case .moving = interaction { return .closedHand }
        if interaction != nil || cornerHandle(at: viewPoint) != nil { return .crosshair }
        if let pdfView, let selection, selection.page.document === pdfView.document,
           selection.bounds.contains(pdfView.convert(viewPoint, to: selection.page)) { return .openHand }
        return .crosshair
    }

    @objc func viewportDidChange() {
        dismissMenu()
        layoutSelection()
        guard !viewportLayoutPending else { return }
        viewportLayoutPending = true
        // PDFKit may notify before its new page placement is final.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.viewportLayoutPending = false
            self.layoutSelection()
        }
    }

    private func clamped(_ point: CGPoint, on page: PDFPage) -> CGPoint {
        let box = page.bounds(for: pdfView?.displayBox ?? .cropBox)
        return CGPoint(x: min(max(point.x, box.minX), box.maxX), y: min(max(point.y, box.minY), box.maxY))
    }

    private func cornerHandle(at viewPoint: CGPoint) -> (point: CGPoint, opposite: CGPoint)? {
        guard let pdfView, let selection, selection.page.document === pdfView.document else { return nil }
        let candidates = corners(of: selection.bounds).map { corner -> (point: CGPoint, opposite: CGPoint, distance: CGFloat) in
            let point = pdfView.convert(corner.point, from: selection.page)
            let dx = point.x - viewPoint.x
            let dy = point.y - viewPoint.y
            return (corner.point, corner.opposite, dx * dx + dy * dy)
        }
        guard let nearest = candidates.min(by: { $0.distance < $1.distance }), nearest.distance <= 100 else { return nil }
        return (nearest.point, nearest.opposite)
    }

    private func corners(of rect: CGRect) -> [(point: CGPoint, opposite: CGPoint)] {
        let bottomLeft = CGPoint(x: rect.minX, y: rect.minY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.minY)
        let topLeft = CGPoint(x: rect.minX, y: rect.maxY)
        let topRight = CGPoint(x: rect.maxX, y: rect.maxY)
        return [(bottomLeft, topRight), (bottomRight, topLeft), (topLeft, bottomRight), (topRight, bottomLeft)]
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    private func resizedCoordinate(_ value: CGFloat, anchor: CGFloat, original: CGFloat,
                                   lower: CGFloat, upper: CGFloat, minimumSpan: CGFloat) -> CGFloat {
        let clamped = min(max(value, lower), upper)
        let minimum = min(minimumSpan, upper - lower)
        guard abs(clamped - anchor) < minimum else { return clamped }
        let direction: CGFloat = clamped == anchor ? (original < anchor ? -1 : 1) : (clamped < anchor ? -1 : 1)
        let target = anchor + direction * minimum
        if target >= lower, target <= upper { return target }
        return min(max(anchor - direction * minimum, lower), upper)
    }
}

private final class PDFRegionSelectionOverlay: NSView {
    let outline = CAShapeLayer()
    let handles = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        outline.fillColor = nil
        outline.strokeColor = NSColor.systemGray.cgColor
        outline.lineWidth = 1
        layer?.addSublayer(outline)
        handles.fillColor = NSColor.white.cgColor
        handles.strokeColor = NSColor.black.cgColor
        handles.lineWidth = 1
        layer?.addSublayer(handles)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        for child in subviews.reversed() {
            if let hit = child.hitTest(localPoint) { return hit }
        }
        return nil
    }
}

final class PDFRegionFavoriteNotice: NSView {
    private var dismissal: DispatchWorkItem?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 76, height: 30))
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.2, alpha: 0.94).cgColor
        layer?.cornerRadius = 5
        let label = NSTextField(labelWithString: "已收藏")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.frame = CGRect(x: 6, y: 6, width: 64, height: 18)
        addSubview(label)
        setAccessibilityLabel("已收藏")
    }

    required init?(coder: NSCoder) { nil }
    deinit { dismissal?.cancel() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(in view: NSView, near point: CGPoint) {
        hide()
        var origin = CGPoint(x: point.x + 14, y: point.y + 18)
        origin.x = min(max(origin.x, view.bounds.minX + 8), max(view.bounds.minX + 8, view.bounds.maxX - frame.width - 8))
        origin.y = min(max(origin.y, view.bounds.minY + 8), max(view.bounds.minY + 8, view.bounds.maxY - frame.height - 8))
        setFrameOrigin(origin)
        view.addSubview(self, positioned: .above, relativeTo: nil)
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func hide() {
        dismissal?.cancel()
        dismissal = nil
        removeFromSuperview()
    }
}

private final class PDFRegionSelectionMenu: NSView {
    private let onAction: (PDFRegionSelectionAction) -> Void

    init(onAction: @escaping (PDFRegionSelectionAction) -> Void) {
        self.onAction = onAction
        super.init(frame: CGRect(x: 0, y: 0, width: 112, height: 30))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
        for (index, action) in PDFRegionSelectionAction.allCases.enumerated() {
            let button = NSButton(frame: CGRect(x: CGFloat(index) * 56, y: 0, width: 56, height: 30))
            button.title = action.title
            button.attributedTitle = NSAttributedString(string: action.title, attributes: [
                .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13)
            ])
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            (button.cell as? NSButtonCell)?.highlightsBy = []
            (button.cell as? NSButtonCell)?.showsStateBy = []
            button.focusRingType = .none
            button.tag = index
            button.target = self
            button.action = #selector(chooseAction(_:))
            button.setAccessibilityLabel(action.title)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    @objc private func chooseAction(_ sender: NSButton) {
        guard PDFRegionSelectionAction.allCases.indices.contains(sender.tag) else { return }
        onAction(PDFRegionSelectionAction.allCases[sender.tag])
    }
}
