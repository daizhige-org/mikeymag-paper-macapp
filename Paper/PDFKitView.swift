//
//  PDFKitView.swift
//  Paper
//

import SwiftUI
import PDFKit

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument

    @Binding var zoomCommand: ZoomCommand
    @Binding var pageCommand: PageCommand
    @Binding var searchNavigationCommand: SearchNavigationCommand

    @Binding var currentPageNumber: Int
    @Binding var totalPageCount: Int
    @Binding var suppressNextPenDrawingClick: Bool

    let selectedAnnotationTool: AnnotationTool
    let penStyle: AnnotationStyle
    let highlighterStyle: AnnotationStyle
    let penMode: PenMode
    let highlighterMode: PenMode
    let selectedGeometricShape: GeometricShape
    let eraserStyle: EraserStyle
    let textBoxStyle: TextBoxStyle
    let onTextStyleChanged: (TextBoxStyle) -> Void
    let searchSelections: [PDFSelection]
    let onPDFBrowseInteraction: () -> Void
    let onDocumentModified: () -> Void
    let onNavigationJump: (PDFReadingPosition) -> Void
    var onRegionSelectionAction: ((PDFRegionSelectionAction, PDFRegionSelection) -> Void)? = nil
    var onRegionFavoriteCaptured: ((PDFRegionSnapshot, PDFRegionSelection, @escaping () -> Void) -> Void)? = nil
    var readerPaperColor: NSColor = .white
    var readerPaperInverted = false
    var sourceURL: URL? = nil
    var documentKey: String? = nil
    var displaySession: PDFDisplaySession? = nil
    var realtime: RtexPreviewSession? = nil
    var onReadingPositionChanged: ((PDFReadingPosition) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = TrackingPDFView()

        pdfView.document = document
        pdfView.selectedAnnotationTool = selectedAnnotationTool
        pdfView.penStyle = penStyle
        pdfView.highlighterStyle = highlighterStyle
        pdfView.penMode = penMode
        pdfView.highlighterMode = highlighterMode
        pdfView.selectedGeometricShape = selectedGeometricShape
        pdfView.eraserStyle = eraserStyle
        pdfView.textBoxStyle = textBoxStyle
        pdfView.onTextStyleChanged = onTextStyleChanged
        pdfView.onPDFBrowseInteraction = onPDFBrowseInteraction
        pdfView.suppressNextPenDrawingClick = $suppressNextPenDrawingClick
        pdfView.onDocumentModified = onDocumentModified
        pdfView.onRegionSelectionAction = onRegionSelectionAction
        pdfView.onRegionFavoriteCaptured = onRegionFavoriteCaptured
        pdfView.readerPaperColor = readerPaperColor
        pdfView.readerPaperInverted = readerPaperInverted
        pdfView.sourceURL = sourceURL
        pdfView.documentKey = documentKey
        pdfView.realtime = realtime
        pdfView.onReadingPositionChanged = onReadingPositionChanged
        displaySession?.view = pdfView
        pdfView.onNavigationJump = { [weak coordinator = context.coordinator, weak pdfView] position in
            let document = pdfView?.document
            let key = pdfView?.documentKey
            DispatchQueue.main.async {
                guard let parent = coordinator?.parent, parent.document === document, parent.documentKey == key else { return }
                parent.onNavigationJump(position)
            }
        }

        // 页面显示方式：连续纵向滚动
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor.windowBackgroundColor
        pdfView.rebuildTrackedInkStrokes()

        // 设置缩放范围
        pdfView.minScaleFactor = 0.10
        pdfView.maxScaleFactor = 8.00

        // 初始自动适应窗口
        pdfView.autoScales = true

        context.coordinator.pdfView = pdfView
        context.coordinator.parent = self
        context.coordinator.startObservingPageChanges()

        updatePageInfo(from: pdfView, context: context)

        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.parent = self
        let trackingView = pdfView as? TrackingPDFView
        let changedDocument = pdfView.document !== document
        trackingView?.isUpdatingFromSwiftUI = true
        defer { trackingView?.isUpdatingFromSwiftUI = false }

        if pdfView.document !== document {
            if let trackingView, let documentKey, trackingView.documentKey == documentKey {
                trackingView.reloadPreservingViewport(document)
            } else {
                trackingView?.prepareForDocumentChange()
                pdfView.document = document
                pdfView.minScaleFactor = 0.10
                pdfView.maxScaleFactor = 8.00
                pdfView.autoScales = true
                trackingView?.rebuildTrackedInkStrokes()
            }
        }
        if context.coordinator.highlightedDocument !== document {
            context.coordinator.highlightedDocument = document
            context.coordinator.lastSearchHighlightSignature = "document-changed"
        }

        if let trackingPDFView = pdfView as? TrackingPDFView {
            trackingPDFView.selectedAnnotationTool = selectedAnnotationTool
            trackingPDFView.penStyle = penStyle
            trackingPDFView.highlighterStyle = highlighterStyle
            trackingPDFView.penMode = penMode
            trackingPDFView.highlighterMode = highlighterMode
            trackingPDFView.selectedGeometricShape = selectedGeometricShape
            trackingPDFView.eraserStyle = eraserStyle
            trackingPDFView.textBoxStyle = textBoxStyle
            trackingPDFView.onTextStyleChanged = onTextStyleChanged
            trackingPDFView.onPDFBrowseInteraction = onPDFBrowseInteraction
            trackingPDFView.suppressNextPenDrawingClick = $suppressNextPenDrawingClick
            trackingPDFView.onDocumentModified = onDocumentModified
            trackingPDFView.onRegionSelectionAction = onRegionSelectionAction
            trackingPDFView.onRegionFavoriteCaptured = onRegionFavoriteCaptured
            trackingPDFView.sourceURL = sourceURL
            trackingPDFView.documentKey = documentKey
            trackingPDFView.readerPaperColor = readerPaperColor
            trackingPDFView.readerPaperInverted = readerPaperInverted
            trackingPDFView.realtime = realtime
            trackingPDFView.onReadingPositionChanged = onReadingPositionChanged
        }

        if changedDocument { updatePageInfo(from: pdfView, context: context) }
        handleZoomCommand(pdfView, context: context)
        handlePageCommand(pdfView, context: context)
        handleSearchHighlights(pdfView, context: context)
        handleSearchNavigationCommand(pdfView, context: context)
        displaySession?.view = trackingView
        if changedDocument, let realtime { trackingView?.showRealtimeCaret(realtime.caret, reveal: true) }
    }

    static func dismantleNSView(_ nsView: PDFView, coordinator: Coordinator) {
        if let view = nsView as? TrackingPDFView {
            if let position = view.readingViewport() { view.onReadingPositionChanged?(position) }
            view.isUpdatingFromSwiftUI = true
            view.prepareForDocumentChange()
            view.isUpdatingFromSwiftUI = false
        }
    }

    private func handleZoomCommand(_ pdfView: PDFView, context: Context) {
        guard zoomCommand.id != context.coordinator.lastHandledZoomCommandID else {
            return
        }

        context.coordinator.lastHandledZoomCommandID = zoomCommand.id

        switch zoomCommand.action {
        case .none:
            break

        case .zoomIn:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor * 1.1
            pdfView.scaleFactor = min(newScale, pdfView.maxScaleFactor)

        case .zoomOut:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor / 1.1
            pdfView.scaleFactor = max(newScale, pdfView.minScaleFactor)

        case .fitWidth:
            pdfView.autoScales = true
        }

        updatePageInfo(from: pdfView, context: context)
    }

    private func handlePageCommand(_ pdfView: PDFView, context: Context) {
        guard pageCommand.id != context.coordinator.lastHandledPageCommandID else {
            return
        }

        context.coordinator.lastHandledPageCommandID = pageCommand.id

        switch pageCommand.action {
        case .none:
            break

        case .restore(let position):
            (pdfView as? TrackingPDFView)?.restoreReadingViewport(position, for: document)
            updatePageInfo(from: pdfView, context: context)

        case .goToPage:
            let targetIndex = pageCommand.pageNumber - 1

            guard targetIndex >= 0,
                  targetIndex < document.pageCount,
                  let targetPage = document.page(at: targetIndex) else {
                return
            }

            if let trackingPDFView = pdfView as? TrackingPDFView {
                trackingPDFView.suppressesNextNavigationHistory = !pageCommand.recordsHistory
            }

            pdfView.go(to: targetPage)
            updatePageInfo(from: pdfView, context: context)
        }
    }

    private func handleSearchHighlights(_ pdfView: PDFView, context: Context) {
        let signature = searchSelections.compactMap { selection -> String? in
            guard let page = selection.pages.first,
                  let document = pdfView.document else {
                return nil
            }

            let pageIndex = document.index(for: page)
            guard pageIndex != NSNotFound else {
                return nil
            }

            let bounds = selection.bounds(for: page)
            return "\(pageIndex):\(bounds.origin.x.rounded()):\(bounds.origin.y.rounded()):\(bounds.width.rounded()):\(bounds.height.rounded())"
        }
        .joined(separator: "|")

        guard signature != context.coordinator.lastSearchHighlightSignature else {
            return
        }

        context.coordinator.lastSearchHighlightSignature = signature
        pdfView.highlightedSelections = searchSelections
    }

    private func handleSearchNavigationCommand(_ pdfView: PDFView, context: Context) {
        guard searchNavigationCommand.id != context.coordinator.lastHandledSearchNavigationCommandID else {
            return
        }

        context.coordinator.lastHandledSearchNavigationCommandID = searchNavigationCommand.id

        guard let selection = searchNavigationCommand.selection,
              let page = selection.pages.first, page.document === pdfView.document else {
            return
        }

        let bounds = selection.bounds(for: page)
        let destinationPoint = CGPoint(x: bounds.midX, y: bounds.midY)
        let destination = PDFDestination(page: page, at: destinationPoint)
        if let reader = pdfView as? TrackingPDFView {
            reader.revealSearchSelection(selection, at: destination, on: page)
        } else {
            pdfView.go(to: destination)
            pdfView.setCurrentSelection(selection, animate: false)
            pdfView.scrollSelectionToVisible(nil)
        }
        updatePageInfo(from: pdfView, context: context)
    }

    private func updatePageInfo(from pdfView: PDFView, context: Context) {
        context.coordinator.schedulePageInfoUpdate(for: pdfView)
    }

    class Coordinator {
        weak var pdfView: PDFView?
        var parent: PDFKitView?

        var lastHandledZoomCommandID: Int = -1
        var lastHandledPageCommandID: Int = -1
        var lastHandledSearchNavigationCommandID: Int = -1
        var lastSearchHighlightSignature: String = ""
        weak var highlightedDocument: PDFDocument?

        private var isObserving: Bool = false

        func startObservingPageChanges() {
            guard let pdfView = pdfView, !isObserving else {
                return
            }

            NotificationCenter.default.addObserver(
                self,
                selector: #selector(pageChanged),
                name: Notification.Name.PDFViewPageChanged,
                object: pdfView
            )

            isObserving = true
        }

        @objc private func pageChanged() {
            if let pdfView { schedulePageInfoUpdate(for: pdfView) }
        }

        func schedulePageInfoUpdate(for pdfView: PDFView) {
            let document = pdfView.document
            let key = (pdfView as? TrackingPDFView)?.documentKey

            DispatchQueue.main.async { [weak self, weak pdfView] in
                guard let parent = self?.parent, let pdfView, pdfView.document === document,
                      parent.document === document, parent.documentKey == key else { return }
                let total = parent.document.pageCount
                let index = pdfView.currentPage.map { parent.document.index(for: $0) } ?? NSNotFound
                let current = index < total ? index + 1 : min(1, total)
                if parent.totalPageCount != total { parent.totalPageCount = total }
                if parent.currentPageNumber != current { parent.currentPageNumber = current }
            }
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}

final class TrackingPDFView: PDFView {
    override var acceptsFirstResponder: Bool {
        true
    }

    var onNavigationJump: ((PDFReadingPosition) -> Void)?
    var onDocumentModified: (() -> Void)?
    var onPDFBrowseInteraction: (() -> Void)?
    var onTextStyleChanged: ((TextBoxStyle) -> Void)?
    var onRegionSelectionAction: ((PDFRegionSelectionAction, PDFRegionSelection) -> Void)?
    var onRegionFavoriteCaptured: ((PDFRegionSnapshot, PDFRegionSelection, @escaping () -> Void) -> Void)?
    var sourceURL: URL?
    var documentKey: String?
    var realtime: RtexPreviewSession?
    var readerPaperColor: NSColor = .white {
        didSet { if !oldValue.isEqual(readerPaperColor) { layoutPaperTint() } }
    }
    var readerPaperInverted = false {
        didSet { if oldValue != readerPaperInverted { layoutPaperTint() } }
    }
    var regionCopyPasteboard: NSPasteboard = .general
    var selectedRegion: PDFRegionSelection? { regionSelection?.selection }
    var isUpdatingFromSwiftUI = false
    var suppressesNextNavigationHistory: Bool = false
    var suppressNextPenDrawingClick: Binding<Bool>?
    var penStyle: AnnotationStyle = .defaultPen {
        didSet {
            guard oldValue.lineWidth != penStyle.lineWidth || !oldValue.color.isEqual(penStyle.color) else { return }
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var highlighterStyle: AnnotationStyle = .defaultHighlighter {
        didSet {
            guard oldValue.lineWidth != highlighterStyle.lineWidth || !oldValue.color.isEqual(highlighterStyle.color) else { return }
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var penMode: PenMode = .freehand {
        didSet {
            defer { drawingOverlay?.synchronizeAnnotations() }
            if oldValue != penMode {
                laserPointer?.clear()
                finishPenDrawing()
                cancelUnderlineDrawing()
                finishActiveGeometricRectangleEditing()
                finishActiveGeometricTriangleEditing()
                finishActiveGeometricEllipseEditing()
                finishActiveGeometricArrowEditing()
                clearSelection()
                updateAnnotationCursor()
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var highlighterMode: PenMode = .freehand {
        didSet {
            defer { drawingOverlay?.synchronizeAnnotations() }
            if oldValue != highlighterMode {
                finishPenDrawing()
                cancelUnderlineDrawing()
                clearSelection()
            }
        }
    }
    var selectedGeometricShape: GeometricShape = .rectangle
    var eraserStyle: EraserStyle = .defaultStyle {
        didSet {
            guard oldValue.diameter != eraserStyle.diameter || oldValue.mode != eraserStyle.mode else { return }
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var textBoxStyle: TextBoxStyle = .defaultStyle {
        didSet {
            textAnnotations.defaultStyle = textBoxStyle
        }
    }
    var selectedAnnotationTool: AnnotationTool = .browse {
        didSet {
            guard oldValue != selectedAnnotationTool else { return }
            laserPointer?.clear()
            defer { drawingOverlay?.synchronizeAnnotations() }
            suppressNextPenDrawingClick?.wrappedValue = false
            if oldValue == .pen || oldValue == .highlighter {
                finishPenDrawing()
                cancelUnderlineDrawing()
            }

            finishTextAnnotationEditing()
            imageInteraction.endEditing()
            regionSelection?.clear()
            hideLinkPreview()

            if selectedAnnotationTool != .pen && selectedAnnotationTool != .highlighter {
                finishPenDrawing()
                cancelUnderlineDrawing()
                finishActiveGeometricRectangleEditing()
                finishActiveGeometricTriangleEditing()
                finishActiveGeometricEllipseEditing()
                finishActiveGeometricArrowEditing()
            }

            if oldValue == .eraser && selectedAnnotationTool != .eraser {
                finishEraserUndoGroup()
            }

            if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox || selectedAnnotationTool == .areaSnapshot {
                clearSelection()
                updateAnnotationCursor()
            } else {
                NSCursor.arrow.set()
            }

            window?.invalidateCursorRects(for: self)
        }
    }

    private var isTrackingNavigation: Bool = false
    private var laserPointer: LaserPointerOverlay?
    private var isLaserPointer: Bool { selectedAnnotationTool == .pen && penMode == .laserPointer }
    private var activePenPage: PDFPage?
    private var activePenPoints: [CGPoint] = []
    private var activePenStyle: AnnotationStyle?
    private var drawingOverlay: AnnotationDrawingOverlay?
    private var regionSelection: PDFRegionSelectionController?
    private var favoriteNotice: PDFRegionFavoriteNotice?
    private var paperTint: PDFPaperTintView?
    private weak var syncMarker: SyncLocationMarker?
    private weak var syncNotice: NSTextField?
    private weak var refreshShield: PDFRefreshShield?
    private var needsRestoredViewportRedraw = false
    private var isForwardingZoomGesture = false
    private var readerClickMonitor: Any?
    private lazy var imageInteraction = PDFImageInteraction(view: self)
    private var consumesReaderDrag = false
    private var nearbyTextSelectionStart: (page: PDFPage, index: Int, point: CGPoint)?
    private var lastDrawingEvent: NSEvent?
    private var ignoresDrawingUntilMouseUp = false
    private var activeUnderlineDrag: (page: PDFPage, start: CGPoint, style: AnnotationStyle, tool: AnnotationTool)?
    private var penTrackingArea: NSTrackingArea?
    private var straightenPenTimer: Timer?
    private var hasStraightenedActivePenPath: Bool = false
    private var hasStandardizedActivePenShape: Bool = false
    private let straightenPenDelay: TimeInterval = 0.5
    private let geometricShapeDelay: TimeInterval = 0.4
    private var annotationUndoStack: [AnnotationUndoAction] = []
    private var trackedInkStrokes: [ObjectIdentifier: TrackedInkStroke] = [:]
    private var activeEraserUndoGroup: EraserUndoGroup?
    private var activeGeometricRectangle: EditableGeometricRectangle?
    private var activeGeometricInteraction: GeometricRectangleInteraction?
    private var activeGeometricTriangle: EditableGeometricTriangle?
    private var activeTriangleInteraction: GeometricTriangleInteraction?
    private var activeGeometricEllipse: EditableGeometricEllipse?
    private var activeEllipseInteraction: GeometricEllipseInteraction?
    private var activeGeometricArrow: EditableGeometricArrow?
    private var activeArrowInteraction: GeometricArrowInteraction?
    private lazy var textAnnotations: TextAnnotationController = {
        let controller = TextAnnotationController(pdfView: self)
        controller.onChange = { [weak self] change in self?.recordTextAnnotationChange(change) }
        controller.onTextChanged = { [weak self] in self?.onDocumentModified?() }
        controller.onStyleChanged = { [weak self] style in self?.onTextStyleChanged?(style) }
        return controller
    }()
    private var linkPreviewView: PDFLinkPreviewView?
    private var activeLinkPreviewKey: String?
    private var activeLinkPreviewDestination: PDFDestination?
    private var pendingLinkPreview: InternalLinkPreviewTarget?
    private var linkPreviewTimer: Timer?
    private weak var observedLinkPreviewClipView: NSClipView?
    private var lastViewportMove: TimeInterval = 0
    private let linkPreviewDelay: TimeInterval = 0.7

    private var isAnnotationDrawingTool: Bool {
        selectedAnnotationTool == .pen || selectedAnnotationTool == .highlighter
    }

    private var activeInkStyle: AnnotationStyle {
        selectedAnnotationTool == .highlighter ? highlighterStyle : penStyle
    }

    private var activeDrawingMode: PenMode {
        selectedAnnotationTool == .highlighter ? highlighterMode : penMode
    }

    private func newAnnotationID() -> String {
        UUID().uuidString
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let penTrackingArea = penTrackingArea {
            removeTrackingArea(penTrackingArea)
        }

        let options: NSTrackingArea.Options = [
            .activeInKeyWindow,
            .inVisibleRect,
            .mouseEnteredAndExited,
            .mouseMoved,
            .cursorUpdate
        ]
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: options,
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        penTrackingArea = trackingArea
        suppressPDFToolTips(in: self)
        observeScrollViewForLinkPreviewDismissal()
    }

    deinit {
        if let readerClickMonitor { NSEvent.removeMonitor(readerClickMonitor) }
        if let observedLinkPreviewClipView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.boundsDidChangeNotification,
                object: observedLinkPreviewClipView
            )
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let picturePoint = convert(point, from: superview)
        guard bounds.contains(picturePoint) else { return nil }
        if let editor = textAnnotations.hitTestEditor(at: picturePoint) { return editor }
        if selectedAnnotationTool == .areaSnapshot, let hit = regionSelection?.menuHitTest(at: picturePoint) { return hit }
        if bounds.contains(picturePoint),
           imageInteraction.handle(at: picturePoint) != nil || imageInteraction.image(at: picturePoint) != nil {
            return self
        }
        if selectedAnnotationTool == .areaSnapshot {
            let viewPoint = convert(point, from: superview)
            if let hit = super.hitTest(point), hit is NSScroller { return hit }
            return bounds.contains(viewPoint) ? self : nil
        }
        if selectedAnnotationTool == .textBox {
            if let hit = super.hitTest(point), hit is NSScroller { return hit }
            return self
        }
        if isAnnotationDrawingTool || selectedAnnotationTool == .eraser {
            if let hit = super.hitTest(point), hit is NSScroller { return hit }
            return self
        }

        if selectedAnnotationTool == .browse {
            let hit = super.hitTest(point)
            if hit is NSScroller { return hit }
            let viewPoint = convert(point, from: superview)
            if textAnnotations.hasFinalizedText(at: viewPoint) { return self }
            if let page = page(for: viewPoint, nearest: false) {
                let pagePoint = convert(viewPoint, to: page)
                if !pointIsSelectableText(pagePoint, on: page), page.annotation(at: pagePoint)?.type != "Link" {
                    return self
                }
            }
            return hit
        }

        return super.hitTest(point)
    }

    override func layout() {
        super.layout()
        textAnnotations.layoutEditor()
        drawingOverlay?.layoutDrawing()
        regionSelection?.layoutSelection()
        imageInteraction.layout()
        layoutPaperTint()
        syncMarker?.position(in: self)
    }

    // hitTest often returns this view itself, for example over blank paper or with the pen. PDFKit's
    // inner scroll view does the zooming, so it would never see these gestures.
    override func magnify(with event: NSEvent) {
        forwardZoomGesture { $0.magnify(with: event) }
    }

    override func smartMagnify(with event: NSEvent) {
        forwardZoomGesture { $0.smartMagnify(with: event) }
    }

    private func forwardZoomGesture(_ send: (NSScrollView) -> Void) {
        // The scroll view passes a gesture it does not use back to this view.
        guard !isForwardingZoomGesture, let scrollView = documentView?.enclosingScrollView else { return }
        isForwardingZoomGesture = true
        defer { isForwardingZoomGesture = false }
        send(scrollView)
    }

    override func layoutDocumentView() {
        super.layoutDocumentView()
        // PDFKit can move the pages, for example after a rotation, without calling layout().
        regionSelection?.layoutSelection()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawingOverlay?.layoutDrawing()
        regionSelection?.layoutSelection()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let readerClickMonitor {
            NSEvent.removeMonitor(readerClickMonitor)
            self.readerClickMonitor = nil
        }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSApplication.willResignActiveNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(readerDidLoseFocus),
                                                   name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(readerDidLoseFocus),
                                                   name: NSApplication.willResignActiveNotification, object: nil)
            readerClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                if event.type == .keyDown {
                    if self.isCopyShortcut(event), self.hasReaderCopyFocus,
                       self.copyPDFSelection(to: self.regionCopyPasteboard) { return nil }
                    guard self.isPasteShortcut(event), let point = self.pastePointer,
                          self.textAnnotations.hitTestEditor(at: point) == nil,
                          (window.firstResponder as? NSTextView)?.isFieldEditor != true else { return event }
                    return self.pasteClipboard(at: point) ? nil : event
                }
                if event.type == .scrollWheel,
                   self.refreshShield?.superview == nil { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                let hitsReader = window.contentView?.hitTest(event.locationInWindow).map {
                    $0 === self || $0.isDescendant(of: self)
                } ?? false
                if event.type == .scrollWheel {
                    if hitsReader { self.refreshShield?.removeFromSuperview() }
                    return event
                }
                if event.type == .leftMouseDown, hitsReader,
                   NSApp.isActive, window.isKeyWindow, self.selectedAnnotationTool == .browse,
                   event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
                   let realtime = self.realtime,
                   !self.textAnnotations.hasFinalizedText(at: point),
                   let location = self.realtimePoint(at: point) {
                    self.showRealtimeCaret(location, reveal: false)
                    if event.clickCount == 2, !realtime.waitingPages.contains(location.page) {
                        realtime.connection.jump(session: realtime.id, revision: realtime.revision, caret: location)
                        return nil
                    }
                }
                if event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                    guard hitsReader, self.textAnnotations.hitTestEditor(at: point) == nil else { return event }
                    self.showReaderContextMenu(with: event)
                    return nil
                }
                // A hosted annotation can be frontmost even though PDFKit owns the
                // interaction. Route an actual second click before its subviews do.
                if event.type == .leftMouseDown, event.clickCount == 2, hitsReader,
                   event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
                   (self.selectedAnnotationTool == .browse || self.selectedAnnotationTool == .textBox),
                   self.textAnnotations.hasFinalizedText(at: point) {
                    self.mouseDown(with: event)
                    return nil
                }
                if self.selectedAnnotationTool == .browse, self.currentSelection != nil,
                   !hitsReader || !self.pointIsInsideTextSelection(point) {
                    self.clearSelection()
                }
                if !hitsReader { self.imageInteraction.endEditing() }
                else if self.imageInteraction.handle(at: point) == nil, self.imageInteraction.image(at: point) == nil {
                    self.imageInteraction.endEditing()
                }
                return event
            }
        }
        registerForDraggedTypes([PDFRegionSnapshot.pasteboardType, .png, .tiff])
        drawingOverlay?.layoutDrawing()
        regionSelection?.layoutSelection()
    }

    func prepareForDocumentChange(keepingUndo: Bool = false) {
        laserPointer?.clear()
        needsRestoredViewportRedraw = false
        nearbyTextSelectionStart = nil
        readingPositionUpdate?.cancel()
        syncMarker?.removeFromSuperview()
        syncNotice?.removeFromSuperview()
        refreshShield?.removeFromSuperview()
        favoriteNotice?.hide()
        finishAnnotationEditsForSave()

        regionSelection?.clear()
        drawingOverlay?.discardAll()
        hideLinkPreview()
        if !keepingUndo { annotationUndoStack.removeAll() }
    }

    func finishAnnotationEditsForSave() {
        imageInteraction.endEditing()
        finishPenDrawing()
        if activeUnderlineDrag != nil {
            if let event = lastDrawingEvent { finishUnderlineDrawing(with: event) }
            else { cancelUnderlineDrawing() }
        }
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()
        finishEraserUndoGroup()
        finishTextAnnotationEditing()
    }

    var canReloadFromDisk: Bool {
        activePenPage == nil && activeUnderlineDrag == nil && activeEraserUndoGroup == nil &&
        activeGeometricInteraction == nil && activeTriangleInteraction == nil &&
        activeEllipseInteraction == nil && activeArrowInteraction == nil &&
        !textAnnotations.isEditing && !textAnnotations.isMoving && !imageInteraction.isDragging
    }

    /// Whether the document can be exchanged now without disturbing the reader's hand.
    var canContinueInOtherVersion: Bool {
        canReloadFromDisk && NSEvent.pressedMouseButtons == 0 &&
            ProcessInfo.processInfo.systemUptime - lastViewportMove > 0.25
    }

    /// Exchanges the document for another version of the same book. Annotations, undo and the
    /// text selection move along.
    func continueInOtherVersion(_ next: PDFDocument) -> PDFDocumentHandover? {
        guard let document else { return nil }
        let wasUpdating = isUpdatingFromSwiftUI
        isUpdatingFromSwiftUI = true
        defer { isUpdatingFromSwiftUI = wasUpdating }
        let selection = currentSelection
        var handover: PDFDocumentHandover?
        reloadPreservingViewport(next) {
            let moved = PDFDocumentHandover(from: document, to: next)
            self.annotationUndoStack = self.annotationUndoStack.map { $0.moved(by: moved) }
            let strokes = self.trackedInkStrokes.values.map { $0.moved(by: moved) }
            self.trackedInkStrokes = Dictionary(strokes.map { (ObjectIdentifier($0.annotation), $0) }, uniquingKeysWith: { $1 })
            handover = moved
        }
        if let selection, let handover, !selection.pages.isEmpty {
            setCurrentSelection(handover.selection(for: selection), animate: false)
        }
        return handover
    }

    /// `handover` brings the annotations. Without it, they are read from the new document and undo starts afresh.
    func reloadPreservingViewport(_ replacement: PDFDocument, handover: (() -> Void)? = nil) {
        let viewport = visiblePDFViewport
        let anchor = CGPoint(x: viewport.midX, y: viewportY(0.15, in: viewport))
        let oldPage = page(for: anchor, nearest: true) ?? currentPage
        let pageIndex = (pageNumber(for: oldPage) ?? 1) - 1
        let oldPoint = oldPage.map { convert(anchor, to: $0) }
        let fit = autoScales
        let zoom = scaleFactor

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        prepareForDocumentChange(keepingUndo: handover != nil)
        handover?()
        document = replacement
        autoScales = fit
        if !fit { scaleFactor = zoom }
        if let page = replacement.page(at: min(pageIndex, replacement.pageCount - 1)) {
            super.go(to: page)
            layoutDocumentView()
            layoutSubtreeIfNeeded()
            if let oldPoint {
                let crop = page.bounds(for: displayBox)
                let point = CGPoint(x: min(max(oldPoint.x, crop.minX), crop.maxX),
                                    y: min(max(oldPoint.y, crop.minY), crop.maxY))
                place(point, on: page, at: anchor, horizontally: true)
            }
        }
        if handover == nil { rebuildTrackedInkStrokes() } else { annotationOverlay().synchronizeAnnotations() }
        layoutPaperTint()
        observeScrollViewForLinkPreviewDismissal()
        bridgePDFTileRedraw()
    }

    private func realtimePoint(at point: CGPoint) -> RtexCaret? {
        guard let page = page(for: point, nearest: false), let number = pageNumber(for: page) else { return nil }
        let box = page.bounds(for: .mediaBox)
        let p = convert(point, to: page)
        return RtexCaret(page: number, x: p.x - box.minX, y: box.maxY - p.y)
    }

    func showRealtimeCaret(_ location: RtexCaret?, reveal: Bool) {
        guard let location, location.page > 0, let page = document?.page(at: location.page - 1) else {
            syncMarker?.removeFromSuperview()
            return
        }
        let box = page.bounds(for: .mediaBox)
        let height = location.size ?? 10
        let point = CGPoint(x: box.minX + location.x, y: box.maxY - location.y + (location.size == nil ? 0 : height * 0.35))
        guard box.insetBy(dx: -4, dy: -4).contains(point) else { return }
        if reveal {
            if !visiblePages.contains(where: { $0 === page }) {
                super.go(to: PDFDestination(page: page, at: point))
                layoutDocumentView()
            }
            if !visiblePDFViewport.insetBy(dx: 10, dy: 16).contains(convert(point, from: page)) {
                positionSyncLocation(point, on: page)
            }
        }
        let marker = syncMarker ?? SyncLocationMarker(frame: bounds)
        marker.page = page
        marker.point = point
        marker.height = max(10, min(36, height * scaleFactor))
        if marker.superview == nil {
            addSubview(marker, positioned: .above, relativeTo: nil)
            syncMarker = marker
        }
        marker.position(in: self)
    }

    private var visiblePDFViewport: CGRect {
        guard let clip = internalScrollView?.contentView else { return bounds }
        let viewport = convert(clip.bounds, from: clip).intersection(bounds)
        return viewport.isEmpty || viewport.isNull ? bounds : viewport
    }

    var onReadingPositionChanged: ((PDFReadingPosition) -> Void)?
    private var readingPositionUpdate: Task<Void, Never>?
    private var isRestoringReadingViewport = false

    func readingViewport() -> PDFReadingPosition? {
        guard realtime == nil, !isRestoringReadingViewport else { return nil }
        return captureReadingViewport()
    }

    private func captureReadingViewport() -> PDFReadingPosition? {
        guard let document else { return nil }
        let viewport = visiblePDFViewport
        guard !viewport.isEmpty else { return nil }
        let anchor = CGPoint(x: viewport.midX, y: viewportY(0.15, in: viewport))
        guard let page = page(for: anchor, nearest: true) else { return nil }
        let index = document.index(for: page)
        guard index != NSNotFound else { return nil }
        return PDFReadingPosition(pageNumber: index + 1, point: convert(anchor, to: page),
                                  scale: autoScales ? nil : scaleFactor)
    }

    func restoreReadingViewport(_ position: PDFReadingPosition, for document: PDFDocument) {
        guard self.document === document, position.pageNumber > 0,
              let page = document.page(at: position.pageNumber - 1) else { return }
        isRestoringReadingViewport = true
        defer { isRestoringReadingViewport = false }
        refreshShield?.removeFromSuperview()
        autoScales = position.scale == nil
        if let scale = position.scale { scaleFactor = min(max(scale, minScaleFactor), maxScaleFactor) }
        super.go(to: page)
        layoutDocumentView()
        layoutSubtreeIfNeeded()
        let viewport = visiblePDFViewport
        let anchor = CGPoint(x: viewport.midX, y: viewportY(0.15, in: viewport))
        place(position.point, on: page, at: anchor, horizontally: true)
        observeScrollViewForLinkPreviewDismissal()
        invalidateVisiblePDF()
        needsRestoredViewportRedraw = true
    }

    private func invalidateVisiblePDF() {
        guard let clip = internalScrollView?.contentView, let documentView else { return }
        documentView.setNeedsDisplay(documentView.convert(clip.bounds, from: clip).intersection(documentView.bounds))
    }

    private func scheduleReadingPositionUpdate() {
        guard !isUpdatingFromSwiftUI, !isRestoringReadingViewport, realtime == nil,
              onReadingPositionChanged != nil, let document else { return }
        readingPositionUpdate?.cancel()
        readingPositionUpdate = Task { @MainActor [weak self, weak document] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self, let document, self.document === document,
                  let position = self.readingViewport() else { return }
            self.onReadingPositionChanged?(position)
        }
    }

    private func viewportY(_ fraction: CGFloat, in rect: CGRect) -> CGFloat {
        isFlipped ? rect.minY + rect.height * fraction : rect.maxY - rect.height * fraction
    }

    private func positionSyncLocation(_ point: CGPoint, on page: PDFPage) {
        let viewport = visiblePDFViewport
        let visibleY = viewportY(0.27, in: viewport)
        let margin = min(25, viewport.width / 2)
        let visibleX = min(max(convert(point, from: page).x, viewport.minX + margin), viewport.maxX - margin)
        place(point, on: page, at: CGPoint(x: visibleX, y: visibleY), horizontally: true)
    }

    private func bridgePDFTileRedraw() {
        let rect = visiblePDFViewport
        guard window?.isVisible == true, rect.width > 0, rect.height > 0, !visiblePages.isEmpty else { return }
        let resolution = min(window?.backingScaleFactor ?? 1, sqrt(8_000_000 / (rect.width * rect.height)))
        guard let context = CGContext(data: nil, width: Int(ceil(rect.width * resolution)),
            height: Int(ceil(rect.height * resolution)), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }

        // Supply the new frame synchronously while PDFKit renders its native tiles.
        context.scaleBy(x: resolution, y: resolution)
        context.translateBy(x: -rect.minX, y: isFlipped ? rect.maxY : -rect.minY)
        if isFlipped { context.scaleBy(x: 1, y: -1) }
        context.setFillColor(backgroundColor.cgColor)
        context.fill(rect)
        for page in visiblePages {
            guard let reference = page.pageRef else { continue }
            let pageRect = convert(page.bounds(for: displayBox), from: page)
            guard rect.intersects(pageRect) else { continue }
            context.saveGState()
            context.clip(to: pageRect)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(pageRect)
            let origin = convert(CGPoint.zero, from: page)
            let right = convert(CGPoint(x: 1, y: 0), from: page)
            let top = convert(CGPoint(x: 0, y: 1), from: page)
            context.saveGState()
            context.concatenate(CGAffineTransform(a: right.x - origin.x, b: right.y - origin.y,
                c: top.x - origin.x, d: top.y - origin.y, tx: origin.x, ty: origin.y))
            context.drawPDFPage(reference)
            for annotation in page.annotations where annotation.shouldDisplay {
                annotation.draw(with: displayBox, in: context)
            }
            context.restoreGState()
            if readerPaperInverted {
                context.setBlendMode(.difference)
                context.setFillColor(NSColor.white.cgColor)
                context.fill(pageRect)
            }
            context.setBlendMode(readerPaperInverted ? .screen : .multiply)
            context.setFillColor(readerPaperColor.cgColor)
            context.fill(pageRect)
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return }
        refreshShield?.removeFromSuperview()
        let shield = PDFRefreshShield(frame: rect)
        shield.image = NSImage(cgImage: image, size: rect.size)
        shield.imageScaling = .scaleAxesIndependently
        addSubview(shield, positioned: .above, relativeTo: nil)
        refreshShield = shield
        internalScrollView?.documentView?.displayIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180)) { [weak shield] in
            shield?.removeFromSuperview()
        }
    }

    func showSyncNotice(_ message: String) {
        syncNotice?.removeFromSuperview()
        let notice = NSTextField(labelWithString: message)
        notice.font = .systemFont(ofSize: 12, weight: .medium)
        notice.textColor = .labelColor
        notice.alignment = .center
        notice.wantsLayer = true
        notice.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        notice.layer?.cornerRadius = 5
        let size = notice.intrinsicContentSize
        notice.frame = CGRect(x: bounds.midX - size.width / 2 - 12,
                              y: isFlipped ? bounds.minY + 14 : bounds.maxY - 40,
                              width: size.width + 24, height: 24)
        addSubview(notice, positioned: .above, relativeTo: nil)
        syncNotice = notice
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak notice] in notice?.removeFromSuperview() }
    }

    private func place(_ point: CGPoint, on page: PDFPage, at anchor: CGPoint, horizontally: Bool) {
        guard let scroll = internalScrollView else { return }
        let clip = scroll.contentView
        let actual = clip.convert(convert(point, from: page), from: self)
        let desired = clip.convert(anchor, from: self)
        var rect = clip.bounds
        rect.origin.y += actual.y - desired.y
        if horizontally { rect.origin.x += actual.x - desired.x }
        let origin = clip.constrainBoundsRect(rect).origin
        guard abs(origin.x - clip.bounds.origin.x) > 0.5 || abs(origin.y - clip.bounds.origin.y) > 0.5 else { return }
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
    }

    private func layoutPaperTint() {
        guard !readerPaperColor.isEqual(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
              !readerPaperColor.isEqual(NSColor.white), document != nil else {
            paperTint?.removeFromSuperview()
            return
        }
        let tint = paperTint ?? PDFPaperTintView(frame: bounds)
        paperTint = tint
        if tint.superview == nil {
            addSubview(tint, positioned: .above, relativeTo: internalScrollView?.superview === self ? internalScrollView : nil)
        }
        tint.update(in: self, color: readerPaperColor, inverted: readerPaperInverted)
    }

    override func go(to page: PDFPage) {
        finishTextAnnotationEditing()
        imageInteraction.endEditing()
        hideLinkPreview()
        performTrackedNavigation(to: page) {
            super.go(to: page)
        }
    }

    override func go(to destination: PDFDestination) {
        finishTextAnnotationEditing()
        imageInteraction.endEditing()
        hideLinkPreview()
        let page = resolvedLocalLinkPage(destination.page)
        var target = destination
        if let page, page !== destination.page {
            target = PDFDestination(page: page, at: destination.point)
            target.zoom = destination.zoom
        }
        performTrackedNavigation(to: page) {
            super.go(to: target)
        }
    }

    override func perform(_ action: PDFAction) {
        if let destination = (action as? PDFActionGoTo)?.destination,
           resolvedLocalLinkPage(destination.page) != nil {
            go(to: destination)
        } else {
            super.perform(action)
        }
    }

    func revealSearchSelection(_ selection: PDFSelection, at destination: PDFDestination, on page: PDFPage) {
        performTrackedNavigation(to: page) {
            go(to: destination)
            setCurrentSelection(selection, animate: false)
            scrollSelectionToVisible(nil)
        }
    }

    private func resolvedLocalLinkPage(_ page: PDFPage?) -> PDFPage? {
        guard let page, let document else { return nil }
        if page.document === document { return page }
        guard let reference = page.pageRef, let source = document.page(at: 0)?.pageRef,
              let sourceDocument = source.document, reference.document === sourceDocument else { return nil }
        return reference.pageNumber > 0 ? document.page(at: reference.pageNumber - 1) : nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()

        guard let cursor = annotationCursor else { return }
        let viewport = visiblePDFViewport.intersection(visibleRect)
        var areas = visiblePages.map { convert($0.bounds(for: displayBox), from: $0).intersection(viewport) }
            .filter { !$0.isEmpty }
        if let scroll = internalScrollView {
            for scroller in [scroll.verticalScroller, scroll.horizontalScroller].compactMap({ $0 }) where !scroller.isHidden {
                areas = subtract(convert(scroller.bounds, from: scroller), from: areas)
            }
        }
        if let content = window?.contentView {
            for menu in TextAnnotationFormattingRegionView.frames(in: content, relativeTo: self) {
                areas = subtract(menu, from: areas)
            }
        }
        for area in areas { addCursorRect(area, cursor: cursor) }
    }

    private func subtract(_ rect: CGRect, from areas: [CGRect]) -> [CGRect] {
        areas.flatMap { area in
            let overlap = area.intersection(rect)
            guard !overlap.isEmpty else { return [area] }
            return [
                CGRect(x: area.minX, y: area.minY, width: area.width, height: overlap.minY - area.minY),
                CGRect(x: area.minX, y: overlap.maxY, width: area.width, height: area.maxY - overlap.maxY),
                CGRect(x: area.minX, y: overlap.minY, width: overlap.minX - area.minX, height: overlap.height),
                CGRect(x: overlap.maxX, y: overlap.minY, width: area.maxX - overlap.maxX, height: overlap.height)
            ].filter { !$0.isEmpty }
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if keepArrowOutsidePDF(at: event.locationInWindow) { return }
        if updateFinalizedTextCursor(with: event) { return }
        if selectedAnnotationTool == .areaSnapshot {
            updateRegionSelectionCursor(with: event)
            return
        }
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.cursorUpdate(with: event)
            return
        }

        if activeLinkPreviewDestination != nil {
            NSCursor.arrow.set()
            return
        }

        updateAnnotationCursor(at: event.locationInWindow)
    }

    func view(
        _ view: NSView,
        stringForToolTip tag: NSView.ToolTipTag,
        point: NSPoint,
        userData data: UnsafeMutableRawPointer?
    ) -> String {
        ""
    }

    override func mouseEntered(with event: NSEvent) {
        if keepArrowOutsidePDF(at: event.locationInWindow) { return }
        if updateFinalizedTextCursor(with: event) { return }
        if selectedAnnotationTool == .areaSnapshot {
            updateRegionSelectionCursor(with: event)
            return
        }
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseEntered(with: event)
            suppressPDFToolTips(in: self)
            updateLinkPreview(with: event)
            return
        }

        suppressPDFToolTips(in: self)
        updateAnnotationCursor(at: event.locationInWindow)
        if !isLaserPointer { updateLinkPreview(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        hideLinkPreview()
        laserPointer?.drag(to: nil)

        if selectedAnnotationTool == .areaSnapshot {
            NSCursor.arrow.set()
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseExited(with: event)
            return
        }

        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        if keepArrowOutsidePDF(at: event.locationInWindow) { return }
        if updateFinalizedTextCursor(with: event) {
            updateLinkPreview(with: event)
            return
        }
        if selectedAnnotationTool == .areaSnapshot {
            updateRegionSelectionCursor(with: event)
            return
        }
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseMoved(with: event)
            suppressPDFToolTips(in: self)
            updateLinkPreview(with: event)
            return
        }

        suppressPDFToolTips(in: self)
        updateAnnotationCursor(at: event.locationInWindow)
        if !isLaserPointer { updateLinkPreview(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        consumesReaderDrag = false
        nearbyTextSelectionStart = nil
        if selectedAnnotationTool == .browse, currentSelection != nil,
           !pointIsInsideTextSelection(convert(event.locationInWindow, from: nil)) {
            clearSelection()
        }
        ignoresDrawingUntilMouseUp = false
        if isLaserPointer {
            hideLinkPreview()
            guard let point = laserPoint(at: event.locationInWindow) else { return }
            window?.makeFirstResponder(self)
            onPDFBrowseInteraction?()
            laserOverlay().begin(at: point)
            return
        }
        if imageInteraction.mouseDown(at: convert(event.locationInWindow, from: nil), clickCount: event.clickCount) {
            consumesReaderDrag = true
            hideLinkPreview()
            onPDFBrowseInteraction?()
            window?.makeFirstResponder(self)
            return
        }
        if selectedAnnotationTool == .areaSnapshot {
            hideLinkPreview()
            onPDFBrowseInteraction?()
            regionSelectionController().begin(at: convert(event.locationInWindow, from: nil))
            updateRegionSelectionCursor(with: event)
            return
        }
        defer { drawingOverlay?.synchronizeAnnotations() }
        if handleActiveLinkPreviewClick(with: event) {
            return
        }

        hideLinkPreview()

        if selectedAnnotationTool == .browse, textAnnotations.beginMovingFinalizedText(with: event) {
            onPDFBrowseInteraction?()
            return
        }

        if selectedAnnotationTool == .textBox {
            onPDFBrowseInteraction?()
            textAnnotations.mouseDown(with: event)
            return
        }
        if selectedAnnotationTool == .browse, event.clickCount == 2,
           textAnnotations.hasFinalizedText(at: convert(event.locationInWindow, from: nil)) {
            consumesReaderDrag = true
            textAnnotations.mouseDown(with: event)
            onPDFBrowseInteraction?()
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            onPDFBrowseInteraction?()
            let point = convert(event.locationInWindow, from: nil)
            if let page = page(for: point, nearest: false) {
                let location = convert(point, to: page)
                if !pointIsSelectableText(location, on: page), page.annotation(at: location)?.type != "Link" {
                    if event.clickCount == 1,
                       event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                       let index = nearbyTextIndex(at: point, on: page) {
                        nearbyTextSelectionStart = (page, index, point)
                    } else {
                        consumesReaderDrag = true
                    }
                    window?.makeFirstResponder(self)
                    return
                }
            }

            super.mouseDown(with: event)
            return
        }

        clearSelection()
        updateAnnotationCursor()

        if suppressNextPenDrawingClick?.wrappedValue == true {
            suppressNextPenDrawingClick?.wrappedValue = false
            return
        }

        if isOverScroller(event) {
            return
        }

        lastDrawingEvent = event

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            startPenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDown(with: event)
        } else if isAnnotationDrawingTool {
            startUnderlineDrawing(with: event)
        } else {
            beginEraserUndoGroup()
            eraseInkStrokes(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if isLaserPointer {
            laserPointer?.drag(to: laserPoint(at: event.locationInWindow))
            updateAnnotationCursor(at: event.locationInWindow)
            return
        }
        guard !ignoresDrawingUntilMouseUp else { return }
        if let start = nearbyTextSelectionStart {
            let point = convert(event.locationInWindow, from: nil)
            if hypot(point.x - start.point.x, point.y - start.point.y) >= 3 {
                extendNearbyTextSelection(from: start, to: point)
            }
            return
        }
        if imageInteraction.isDragging {
            imageInteraction.mouseDragged(to: convert(event.locationInWindow, from: nil))
            return
        }
        if consumesReaderDrag { return }
        if selectedAnnotationTool == .areaSnapshot {
            regionSelection?.drag(to: convert(event.locationInWindow, from: nil))
            updateRegionSelectionCursor(with: event)
            return
        }
        if textAnnotations.isMoving || selectedAnnotationTool == .textBox {
            textAnnotations.mouseDragged(with: event)
            return
        }
        defer { drawingOverlay?.synchronizeAnnotations() }
        hideLinkPreview()

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            super.mouseDragged(with: event)
            return
        }

        if isOverScroller(event) {
            return
        }

        lastDrawingEvent = event

        updateAnnotationCursor()

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            continuePenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDragged(with: event)
        } else if isAnnotationDrawingTool {
            updateUnderlineDrawing(with: event)
        } else {
            eraseInkStrokes(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isLaserPointer {
            laserPointer?.end(at: laserPoint(at: event.locationInWindow))
            updateAnnotationCursor(at: event.locationInWindow)
            return
        }
        if nearbyTextSelectionStart != nil {
            nearbyTextSelectionStart = nil
            return
        }
        if imageInteraction.isDragging {
            consumesReaderDrag = false
            imageInteraction.mouseUp(at: convert(event.locationInWindow, from: nil))
            return
        }
        if consumesReaderDrag { consumesReaderDrag = false; return }
        if selectedAnnotationTool == .areaSnapshot {
            regionSelection?.end(at: convert(event.locationInWindow, from: nil))
            updateRegionSelectionCursor(with: event)
            return
        }
        defer { drawingOverlay?.synchronizeAnnotations() }
        if ignoresDrawingUntilMouseUp {
            ignoresDrawingUntilMouseUp = false
            lastDrawingEvent = nil
            return
        }
        if activeLinkPreviewDestination != nil {
            return
        }

        if textAnnotations.isMoving || selectedAnnotationTool == .textBox {
            textAnnotations.mouseUp(with: event)
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            super.mouseUp(with: event)
            return
        }

        let releaseEvent = isOverScroller(event) ? lastDrawingEvent ?? event : event

        updateAnnotationCursor()

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            continuePenDrawing(with: releaseEvent)
            finishPenDrawing()
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseUp(with: releaseEvent)
        } else if isAnnotationDrawingTool {
            finishUnderlineDrawing(with: releaseEvent)
        } else {
            if !isOverScroller(event) { eraseInkStrokes(with: event) }
            finishEraserUndoGroup()
        }
        lastDrawingEvent = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        let menu = NSMenu()
        if let annotation = imageInteraction.image(at: point) ?? textAnnotations.finalizedText(at: point) {
            let item = menu.addItem(withTitle: "删除", action: #selector(deleteAnnotationFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = annotation
        }
        return menu.numberOfItems == 0 ? nil : menu
    }

    @objc private func deleteAnnotationFromMenu(_ item: NSMenuItem) {
        guard let annotation = item.representedObject as? PDFAnnotation,
              let page = annotation.page, page.document === document, annotation.shouldDisplay else { return }
        imageInteraction.endEditing()
        page.removeAnnotation(annotation)
        recordTextAnnotationChange(.removed(page, annotation))
        refreshAnnotationDisplay(on: page)
        window?.makeFirstResponder(self)
    }

    override func rightMouseDown(with event: NSEvent) {
        showReaderContextMenu(with: event)
    }

    private func showReaderContextMenu(with event: NSEvent) {
        hideLinkPreview()
        let point = convert(event.locationInWindow, from: nil)
        if let menu = menu(for: event) {
            // Position beneath the pointer so AppKit does not initially highlight the first item.
            let offset: CGFloat = isFlipped ? 17 : -17
            menu.popUp(positioning: nil, at: CGPoint(x: point.x, y: point.y + offset), in: self)
        } else if selectedAnnotationTool == .areaSnapshot {
            regionSelection?.showMenu(at: point)
        }
    }

    private func pointIsInsideTextSelection(_ point: CGPoint) -> Bool {
        guard bounds.contains(point), let page = page(for: point, nearest: false),
              let selection = currentSelection else { return false }
        let pagePoint = convert(point, to: page)
        return selection.selectionsByLine().contains {
            $0.pages.contains(where: { $0 === page }) && $0.bounds(for: page).contains(pagePoint)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        refreshShield?.removeFromSuperview()
        hideLinkPreview()
        // Hit testing can route wheels here instead of to PDFKit's scroll view.
        if let internalScrollView = internalScrollView {
            internalScrollView.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
        textAnnotations.layoutEditor()
        drawingOverlay?.layoutDrawing()
        regionSelection?.viewportDidChange()
        imageInteraction.layout()
        updateAnnotationCursor()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { imageInteraction.endEditing() }
        if isPasteShortcut(event), let point = pastePointer, pasteClipboard(at: point) { return }
        if selectedAnnotationTool == .areaSnapshot, event.keyCode == 53 {
            regionSelection?.clear()
            return
        }
        defer { drawingOverlay?.synchronizeAnnotations() }
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            if textAnnotations.undoEditing(redo: event.modifierFlags.contains(.shift)) { return }
            if event.modifierFlags.contains(.shift) { super.keyDown(with: event); return }
            if textAnnotations.cancelMovementForUndo() {
                ignoresDrawingUntilMouseUp = true
                return
            }
            imageInteraction.endEditing()
            undoLastAnnotation()
            return
        }

        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isCopyShortcut(event), hasReaderCopyFocus, copyPDFSelection(to: regionCopyPasteboard) { return true }
        let responder = window?.firstResponder as? NSView
        let readerHasFocus = responder === self || responder?.isDescendant(of: self) == true
        if isPasteShortcut(event), readerHasFocus, let point = pastePointer,
           textAnnotations.hitTestEditor(at: point) == nil, pasteClipboard(at: point) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private var hasReaderCopyFocus: Bool {
        guard let responder = window?.firstResponder as? NSView,
              !(responder is NSTextView), !(responder is NSControl) else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    private func isCopyShortcut(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command &&
        event.charactersIgnoringModifiers?.lowercased() == "c"
    }

    override func copy(_ sender: Any?) {
        if !copyPDFSelection(to: regionCopyPasteboard) { super.copy(sender) }
    }

    @discardableResult func copyPDFSelection(to pasteboard: NSPasteboard) -> Bool {
        guard selectedAnnotationTool == .browse, let selection = currentSelection else { return false }
        let text = PDFSelectionText.plainText(from: selection)
        guard !text.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @objc func paste(_ sender: Any?) {
        if let point = pastePointer { _ = pasteClipboard(at: point) }
    }

    private func isPasteShortcut(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command &&
        event.charactersIgnoringModifiers?.lowercased() == "v"
    }

    private var pastePointer: CGPoint? {
        guard let window else { return nil }
        let windowPoint = window.mouseLocationOutsideOfEventStream
        guard let hit = window.contentView?.hitTest(windowPoint), hit === self || hit.isDescendant(of: self),
              !(hit is NSScroller) else { return nil }
        let point = convert(windowPoint, from: nil)
        guard bounds.contains(point), page(for: point, nearest: false) != nil else { return nil }
        return point
    }

    @discardableResult func pasteClipboard(at point: CGPoint) -> Bool {
        if let image = PDFRegionSnapshot.read(from: regionCopyPasteboard) {
            return insertImage(image.snapshot, at: point, sizeSpace: image.sizeSpace)
        }
        guard let text = regionCopyPasteboard.string(forType: .string) else { return false }
        return insertText(text, at: point)
    }

    @discardableResult func pasteImageFromClipboard() -> Bool {
        guard let point = pastePointer, let image = PDFRegionSnapshot.read(from: regionCopyPasteboard) else { return false }
        return insertImage(image.snapshot, at: point, sizeSpace: image.sizeSpace)
    }

    @discardableResult func insertImage(_ snapshot: PDFRegionSnapshot, at point: CGPoint,
                                        sizeSpace: PDFRegionSnapshot.SizeSpace = .page) -> Bool {
        guard snapshot.isValid, let page = page(for: point, nearest: false) else { return false }
        let inset = 8 * scaleFactor
        let pageRect = convert(page.bounds(for: displayBox), from: page).insetBy(dx: inset, dy: inset)
        guard !pageRect.isEmpty else { return false }
        let originalScale = sizeSpace == .page ? scaleFactor : 1
        let scale = min(originalScale, pageRect.width / snapshot.pointSize.width, pageRect.height / snapshot.pointSize.height)
        guard scale > 0 else { return false }
        let size = CGSize(width: snapshot.pointSize.width * scale, height: snapshot.pointSize.height * scale)
        let anchor = snapshot.dragAnchor ?? CGPoint(x: 0, y: isFlipped ? 0 : 1)
        guard (0...1).contains(anchor.x), (0...1).contains(anchor.y) else { return false }
        let rect = CGRect(x: min(max(point.x - size.width * anchor.x, pageRect.minX), pageRect.maxX - size.width),
            y: min(max(point.y - size.height * anchor.y, pageRect.minY), pageRect.maxY - size.height),
            width: size.width, height: size.height)
        var payload = snapshot
        payload.dragAnchor = nil
        payload.pageRotation = page.rotation
        addPastedAnnotation(PaperImageAnnotation(snapshot: payload, bounds: convert(rect, to: page)), to: page)
        return true
    }

    @discardableResult func insertText(_ source: String, at point: CGPoint) -> Bool {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let page = page(for: point, nearest: false) else { return false }
        let crop = page.bounds(for: displayBox)
        let inset = crop.insetBy(dx: 8, dy: 8)
        let width = min(crop.width / 3, inset.width)
        guard width > TextAnnotationLayout.inset * 2, inset.height > 0 else { return false }
        var style = textBoxStyle
        let renderer = LiteralTextAnnotationRenderer()
        var text = renderer.render(source, style: style)
        var layout = TextAnnotationLayout(text: text, maximumWidth: width, fontSize: style.fontSize)
        while layout.size.height > inset.height, style.fontSize > TextBoxStyle.clampedFontSize(0) {
            style.fontSize = TextBoxStyle.clampedFontSize(style.fontSize - 1)
            text = renderer.render(source, style: style)
            layout = TextAnnotationLayout(text: text, maximumWidth: width, fontSize: style.fontSize)
        }
        guard layout.size.height <= inset.height else {
            if let window {
                let alert = NSAlert()
                alert.messageText = "文字太长，无法放进一页"
                alert.informativeText = "请分段粘贴。"
                alert.beginSheetModal(for: window)
            }
            return true
        }
        let available = convert(inset, from: page)
        let size = convert(CGRect(origin: inset.origin, size: layout.size), from: page).size
        let rect = CGRect(x: max(available.minX, min(point.x, available.maxX - size.width)),
                          y: isFlipped ? max(available.minY, min(point.y, available.maxY - size.height))
                                       : min(available.maxY - size.height, max(point.y - size.height, available.minY)),
                          width: size.width, height: size.height)
        let placed = convert(rect, to: page)
        let anchor = CGPoint(x: placed.minX, y: placed.maxY)
        let annotation = PaperTextAnnotation(text: text, topLeft: anchor, maximumWidth: width,
                                             fontSize: style.fontSize, fill: style.fill)
        addPastedAnnotation(annotation, to: page)
        return true
    }

    private func addPastedAnnotation(_ annotation: PDFAnnotation, to page: PDFPage) {
        imageInteraction.endEditing()
        finishTextAnnotationEditing()
        finishPenDrawing()
        cancelUnderlineDrawing()
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()
        finishEraserUndoGroup()
        page.addAnnotation(annotation)
        clearSelection()
        annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(page: page, annotation: annotation)]))
        refreshAnnotationDisplay(on: page)
        onDocumentModified?()
        window?.makeFirstResponder(self)
    }

    func commitImageGeometry(_ annotation: PaperImageAnnotation, on page: PDFPage, previous: CGRect) {
        annotationUndoStack.append(.changedAnnotationBounds(page: page, annotation: annotation, previousBounds: previous))
        refreshAnnotationDisplay(on: page)
        onDocumentModified?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.availableType(from: [PDFRegionSnapshot.pasteboardType, .png, .tiff]) != nil,
              page(for: convert(sender.draggingLocation, from: nil), nearest: false) != nil else { return [] }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { draggingEntered(sender) == .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let image = PDFRegionSnapshot.read(from: sender.draggingPasteboard) else { return false }
        return insertImage(image.snapshot, at: convert(sender.draggingLocation, from: nil), sizeSpace: image.sizeSpace)
    }

    override func flagsChanged(with event: NSEvent) {
        if selectedAnnotationTool == .textBox { updateAnnotationCursor() }
        super.flagsChanged(with: event)
    }

    private func performTrackedNavigation(to targetPage: PDFPage?, action: () -> Void) {
        guard !isTrackingNavigation else {
            action()
            return
        }

        let tracks = !suppressesNextNavigationHistory && targetPage != nil && targetPage?.document === document
        let before = tracks ? captureReadingViewport() : nil

        isTrackingNavigation = true
        action()
        isTrackingNavigation = false

        defer {
            suppressesNextNavigationHistory = false
        }

        guard let before, let after = captureReadingViewport(),
              before.pageNumber != after.pageNumber || before.scale != after.scale ||
              hypot(after.point.x - before.point.x, after.point.y - before.point.y) > 1 else { return }
        onNavigationJump?(before)
    }

    private func pageNumber(for page: PDFPage?) -> Int? {
        guard let document = document,
              let page = page else {
            return nil
        }

        let index = document.index(for: page)
        return index < document.pageCount ? index + 1 : nil
    }

    private func updateLinkPreview(with event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)

        guard let target = internalLinkPreviewTarget(at: viewPoint) else {
            hideLinkPreview()
            return
        }

        if target.key == activeLinkPreviewKey {
            positionLinkPreview(near: viewPoint)
            if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox {
                NSCursor.arrow.set()
            }
            return
        }

        if target.key == pendingLinkPreview?.key {
            pendingLinkPreview = target
            return
        }

        hideLinkPreview()
        pendingLinkPreview = target
        let timer = Timer(timeInterval: linkPreviewDelay, repeats: false) { [weak self] _ in
            self?.showPendingLinkPreview()
        }
        linkPreviewTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func internalLinkPreviewTarget(at viewPoint: CGPoint) -> InternalLinkPreviewTarget? {
        guard bounds.contains(viewPoint),
              let page = page(for: viewPoint, nearest: false),
              let document = document else {
            return nil
        }

        let pagePoint = convert(viewPoint, to: page)
        let matchingAnnotations = page.annotations.reversed().filter {
            $0.bounds.contains(pagePoint)
        }

        for annotation in matchingAnnotations {
            if let target = internalLinkPreviewTarget(
                for: annotation,
                viewPoint: viewPoint,
                document: document
            ) {
                return target
            }
        }

        return nil
    }

    private func showPendingLinkPreview() {
        guard let target = pendingLinkPreview else {
            return
        }

        guard let image = makeLinkPreviewImage(
            page: target.destinationPage,
            point: target.destinationPoint
        ) else {
            hideLinkPreview()
            return
        }

        showLinkPreview(
            image: image,
            target: target
        )
        if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox {
            NSCursor.arrow.set()
        }
    }

    private func internalLinkDestination(for annotation: PDFAnnotation) -> PDFDestination? {
        if let action = annotation.action as? PDFActionGoTo {
            return action.destination
        }

        if let destination = annotation.destination {
            return destination
        }

        return nil
    }

    private func internalLinkPreviewTarget(
        for annotation: PDFAnnotation,
        viewPoint: CGPoint,
        document: PDFDocument
    ) -> InternalLinkPreviewTarget? {
        if let destination = internalLinkDestination(for: annotation),
           let destinationPage = resolvedLocalLinkPage(destination.page) {
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destination.point,
                viewPoint: viewPoint
            )
        }

        if let remoteAction = annotation.action as? PDFActionRemoteGoTo,
           remoteActionTargetsCurrentDocument(remoteAction, document: document),
           let destinationPage = document.page(at: Int(remoteAction.pageIndex)) {
            let destinationPoint = normalizedLinkDestinationPoint(
                remoteAction.point,
                on: destinationPage
            )
            let destination = PDFDestination(page: destinationPage, at: destinationPoint)
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destinationPoint,
                viewPoint: viewPoint
            )
        }

        if let url = internalURL(for: annotation),
           urlTargetsCurrentDocument(url, document: document),
           let pageIndex = pageIndex(fromInternalURL: url),
           let destinationPage = document.page(at: pageIndex) {
            let pageBounds = destinationPage.bounds(for: .cropBox)
            let destinationPoint = CGPoint(
                x: pageBounds.minX + 18,
                y: pageBounds.maxY - 42
            )
            let destination = PDFDestination(page: destinationPage, at: destinationPoint)
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destinationPoint,
                viewPoint: viewPoint
            )
        }

        return nil
    }

    private func internalLinkPreviewTarget(
        destination: PDFDestination,
        page: PDFPage,
        point: CGPoint,
        viewPoint: CGPoint
    ) -> InternalLinkPreviewTarget {
        let destinationPoint = normalizedLinkDestinationPoint(point, on: page)
        let key = linkPreviewKey(
            for: page,
            point: destinationPoint
        )

        return InternalLinkPreviewTarget(
            key: key,
            destination: destination,
            destinationPage: page,
            destinationPoint: destinationPoint,
            viewPoint: viewPoint
        )
    }

    private func remoteActionTargetsCurrentDocument(_ action: PDFActionRemoteGoTo, document: PDFDocument) -> Bool {
        let actionURL = action.url

        guard actionURL.isFileURL,
              let documentURL = sourceURL ?? document.documentURL else {
            return false
        }

        return fileURLWithoutNavigationFragment(actionURL) == fileURLWithoutNavigationFragment(documentURL)
    }

    private func internalURL(for annotation: PDFAnnotation) -> URL? {
        if let action = annotation.action as? PDFActionURL,
           let url = action.url {
            return url
        }

        return annotation.url
    }

    private func urlTargetsCurrentDocument(_ url: URL, document: PDFDocument) -> Bool {
        if url.isFileURL,
           let documentURL = sourceURL ?? document.documentURL {
            return fileURLWithoutNavigationFragment(url) == fileURLWithoutNavigationFragment(documentURL)
        }

        return url.scheme == nil && (url.host == nil || url.host?.isEmpty == true)
    }

    private func pageIndex(fromInternalURL url: URL) -> Int? {
        let fragments = [
            url.fragment,
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.query
        ].compactMap { $0 }

        for fragment in fragments {
            let parts = fragment
                .replacingOccurrences(of: "&", with: " ")
                .replacingOccurrences(of: ";", with: " ")
                .split(separator: " ")

            for part in parts {
                let item = String(part)
                if item.lowercased().hasPrefix("page="),
                   let pageNumber = Int(item.dropFirst(5)),
                   pageNumber > 0 {
                    return pageNumber - 1
                }
            }
        }

        return nil
    }

    private func fileURLWithoutNavigationFragment(_ url: URL) -> URL {
        guard var components = URLComponents(url: url.standardizedFileURL, resolvingAgainstBaseURL: false) else {
            return url.standardizedFileURL
        }

        components.query = nil
        components.fragment = nil
        return components.url ?? url.standardizedFileURL
    }

    private func linkPreviewKey(for page: PDFPage, point: CGPoint) -> String {
        let pageIndex = document?.index(for: page) ?? -1
        return "\(pageIndex)-\(Int(point.x.rounded()))-\(Int(point.y.rounded()))"
    }

    private func normalizedLinkDestinationPoint(_ point: CGPoint, on page: PDFPage) -> CGPoint {
        let pageBounds = page.bounds(for: .cropBox)
        var normalizedPoint = point

        if !normalizedPoint.x.isFinite || normalizedPoint.x == kPDFDestinationUnspecifiedValue {
            normalizedPoint.x = pageBounds.minX + 18
        }
        if !normalizedPoint.y.isFinite || normalizedPoint.y == kPDFDestinationUnspecifiedValue {
            normalizedPoint.y = pageBounds.maxY - 42
        }

        normalizedPoint.x = min(max(normalizedPoint.x, pageBounds.minX), pageBounds.maxX)
        normalizedPoint.y = min(max(normalizedPoint.y, pageBounds.minY), pageBounds.maxY)
        return normalizedPoint
    }

    private func makeLinkPreviewImage(page: PDFPage, point: CGPoint) -> NSImage? {
        let pageBounds = page.bounds(for: .cropBox)
        let previewRegion = linkPreviewRegion(around: point, in: pageBounds)
        let imageSize = NSSize(width: 648, height: 238)
        let scale = min(
            imageSize.width / max(previewRegion.width, 1),
            imageSize.height / max(previewRegion.height, 1)
        )
        let pixelWidth = max(Int(imageSize.width.rounded()), 1)
        let pixelHeight = max(Int(imageSize.height.rounded()), 1)

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(origin: .zero, size: imageSize))
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -previewRegion.minX, y: -previewRegion.minY)
        page.draw(with: .cropBox, to: context)
        if !page.displaysAnnotations {
            context.saveGState()
            page.transform(context, for: .cropBox)
            for annotation in page.annotations where annotation.shouldDisplay {
                annotation.draw(with: .cropBox, in: context)
            }
            context.restoreGState()
        }
        context.restoreGState()

        guard let cgImage = context.makeImage() else {
            return nil
        }

        return NSImage(cgImage: cgImage, size: imageSize)
    }

    private func linkPreviewRegion(around point: CGPoint, in pageBounds: CGRect) -> CGRect {
        let leftMargin: CGFloat = 6
        let aboveMargin: CGFloat = 0
        let width: CGFloat = 371
        let height: CGFloat = 68
        var region = CGRect(
            x: point.x - leftMargin,
            y: point.y - (height - aboveMargin) - 27,
            width: width,
            height: height
        )

        if region.minX < pageBounds.minX {
            region.origin.x = pageBounds.minX
        }
        if region.maxX > pageBounds.maxX {
            region.origin.x = pageBounds.maxX - region.width
        }
        if region.minY < pageBounds.minY {
            region.origin.y = pageBounds.minY
        }
        if region.maxY > pageBounds.maxY {
            region.origin.y = pageBounds.maxY - region.height
        }

        region.origin.x = max(pageBounds.minX, region.origin.x)
        region.origin.y = max(pageBounds.minY, region.origin.y)
        region.size.width = min(region.width, pageBounds.width)
        region.size.height = min(region.height, pageBounds.height)
        return region
    }

    private func showLinkPreview(image: NSImage, target: InternalLinkPreviewTarget) {
        let previewView = linkPreviewView ?? PDFLinkPreviewView(frame: .zero)
        if previewView.superview == nil {
            addSubview(previewView)
        }

        previewView.image = image
        linkPreviewView = previewView
        activeLinkPreviewKey = target.key
        activeLinkPreviewDestination = target.destination
        pendingLinkPreview = nil
        positionLinkPreview(near: target.viewPoint)
    }

    private func positionLinkPreview(near point: CGPoint) {
        guard let previewView = linkPreviewView else {
            return
        }

        let previewSize = previewView.fittingSize
        let horizontalPadding: CGFloat = 12
        let verticalGap: CGFloat = 14
        var origin = CGPoint(
            x: point.x - previewSize.width / 2,
            y: point.y + verticalGap
        )

        if origin.x < bounds.minX + horizontalPadding {
            origin.x = bounds.minX + horizontalPadding
        }
        if origin.x + previewSize.width > bounds.maxX - horizontalPadding {
            origin.x = bounds.maxX - horizontalPadding - previewSize.width
        }
        if origin.y + previewSize.height > bounds.maxY - horizontalPadding {
            origin.y = point.y - verticalGap - previewSize.height
        }
        if origin.y < bounds.minY + horizontalPadding {
            origin.y = bounds.minY + horizontalPadding
        }

        previewView.frame = CGRect(origin: origin, size: previewSize)
    }

    private func hideLinkPreview() {
        linkPreviewTimer?.invalidate()
        linkPreviewTimer = nil
        pendingLinkPreview = nil
        activeLinkPreviewKey = nil
        activeLinkPreviewDestination = nil
        linkPreviewView?.removeFromSuperview()
        linkPreviewView = nil
    }

    private func observeScrollViewForLinkPreviewDismissal() {
        guard let clipView = internalScrollView?.contentView,
              observedLinkPreviewClipView !== clipView else {
            return
        }

        if let observedLinkPreviewClipView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.boundsDidChangeNotification,
                object: observedLinkPreviewClipView
            )
        }

        clipView.postsBoundsChangedNotifications = true
        observedLinkPreviewClipView = clipView
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(linkPreviewViewportDidChange),
            name: NSView.boundsDidChangeNotification,
            object: clipView
        )
    }

    @objc private func linkPreviewViewportDidChange() {
        lastViewportMove = ProcessInfo.processInfo.systemUptime
        laserPointer?.clear()
        if selectedAnnotationTool != .browse { window?.invalidateCursorRects(for: self) }
        scheduleReadingPositionUpdate()
        refreshShield?.removeFromSuperview()
        if needsRestoredViewportRedraw, !isRestoringReadingViewport {
            // Invalidate after the clip moves, so newly exposed tiles are included.
            needsRestoredViewportRedraw = false
            invalidateVisiblePDF()
        }
        hideLinkPreview()
        textAnnotations.layoutEditor()
        drawingOverlay?.layoutDrawing()
        regionSelection?.viewportDidChange()
        imageInteraction.layout()
        layoutPaperTint()
        syncMarker?.position(in: self)
    }

    private func suppressPDFToolTips(in view: NSView) {
        view.toolTip = nil
        view.removeAllToolTips()

        for subview in view.subviews {
            suppressPDFToolTips(in: subview)
        }
    }

    private func handleActiveLinkPreviewClick(with event: NSEvent) -> Bool {
        guard let activeDestination = activeLinkPreviewDestination,
              let target = internalLinkPreviewTarget(at: convert(event.locationInWindow, from: nil)),
              target.key == activeLinkPreviewKey else {
            return false
        }

        hideLinkPreview()
        go(to: activeDestination)
        return true
    }

    private func startPenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        finishPenDrawing()
        window?.makeFirstResponder(self)
        activePenPage = drawingLocation.page
        activePenPoints = [drawingLocation.point]
        activePenStyle = activeInkStyle
        hasStraightenedActivePenPath = false
        hasStandardizedActivePenShape = false
        refreshActivePenPreview()
        scheduleActivePenPauseAction()
    }

    private func pointIsSelectableText(_ point: CGPoint, on page: PDFPage) -> Bool {
        guard let word = page.selectionForWord(at: point) else { return false }
        return word.bounds(for: page).contains(point)
    }

    func nearbyTextIndex(at point: CGPoint, on page: PDFPage, horizontal: CGFloat = 18, vertical: CGFloat = 8) -> Int? {
        let count = (page.string as NSString?)?.length ?? 0
        let probe = CGRect(x: point.x - horizontal, y: point.y - vertical,
                           width: 2 * horizontal, height: 2 * vertical)
        guard let selection = page.selection(for: convert(probe, to: page)),
              count > 0 else { return nil }
        var closest: (index: Int, score: CGFloat)?
        for i in 0..<selection.numberOfTextRanges(on: page) {
            let range = selection.range(at: i, on: page)
            guard range.location >= 0, range.location < count,
                  range.length <= count - range.location else { continue }
            for index in range.location..<NSMaxRange(range) {
                // PDFKit's raw character boxes may omit synthetic line separators.
                guard let glyph = page.selection(for: NSRange(location: index, length: 1)),
                      glyph.string?.contains(where: { !$0.isWhitespace }) == true else { continue }
                let rect = convert(glyph.bounds(for: page), from: page)
                guard !rect.isEmpty else { continue }
                let dx = max(rect.minX - point.x, point.x - rect.maxX, 0)
                let dy = max(rect.minY - point.y, point.y - rect.maxY, 0)
                guard dx <= horizontal, dy <= vertical else { continue }
                let score = hypot(dx / horizontal, dy / vertical) + 0.01 * abs(rect.midY - point.y)
                if score < (closest?.score ?? .infinity) { closest = (index, score) }
            }
        }
        return closest?.index
    }

    private func extendNearbyTextSelection(from start: (page: PDFPage, index: Int, point: CGPoint), to point: CGPoint) {
        guard let document, start.page.document === document,
              let page = page(for: point, nearest: true),
              let index = nearbyTextIndex(at: point, on: page, horizontal: 56, vertical: 18) else { return }
        let startPageIndex = document.index(for: start.page)
        let endPageIndex = document.index(for: page)
        let forward = (startPageIndex, start.index) <= (endPageIndex, index)
        let selection = forward
            ? document.selection(from: start.page, atCharacterIndex: start.index, to: page, atCharacterIndex: index)
            : document.selection(from: page, atCharacterIndex: index, to: start.page, atCharacterIndex: start.index)
        if let selection { setCurrentSelection(selection, animate: false) }
    }

    func finishTextAnnotationEditing() {
        textAnnotations.finishEditing()
    }

    func refreshAnnotationDisplay(on page: PDFPage, in pageBounds: CGRect? = nil) {
        let overlay = annotationOverlay()
        overlay.manage(page)
        annotationsChanged(on: page)
        overlay.synchronizeAnnotations()
    }

    func previewAnnotationGeometry(_ annotation: PDFAnnotation, on page: PDFPage, bounds: CGRect) {
        if drawingOverlay?.previewAnnotationGeometry(annotation, on: page, bounds: bounds) != true {
            refreshAnnotationDisplay(on: page)
            drawingOverlay?.previewAnnotationGeometry(annotation, on: page, bounds: bounds)
        }
    }

    func clearAnnotationGeometryPreview(_ annotation: PDFAnnotation) {
        drawingOverlay?.clearAnnotationGeometryPreview(annotation)
    }

    func commitTextAnnotationPresentation(_ annotation: PaperTextAnnotation, host: NSView, editor: NSTextView) {
        annotationOverlay().commitText(annotation, host: host, editor: editor)
    }

    private func annotationOverlay() -> AnnotationDrawingOverlay {
        if drawingOverlay == nil {
            let overlay = AnnotationDrawingOverlay(pdfView: self)
            addSubview(overlay)
            drawingOverlay = overlay
        }
        if let document { drawingOverlay?.manageDocument(document) }
        return drawingOverlay!
    }

    private func showDrawingPreview(_ items: [AnnotationDrawingItem]) {
        annotationOverlay().update(items)
    }

    private func showGeometricPreview(page: PDFPage, annotation: PDFAnnotation, points: [CGPoint], color: NSColor, lineWidth: CGFloat) {
        if annotation.page === page, annotation.shouldDisplay {
            annotation.shouldDisplay = false
            refreshAnnotationDisplay(on: page)
        }
        showDrawingPreview([.stroke(on: page, points: points, color: color, lineWidth: lineWidth)])
    }

    private func updateGeometricHandles(on page: PDFPage, points: [CGPoint], color: NSColor, lineWidth: CGFloat) {
        let radius = max(5, lineWidth * 1.2) / 2
        annotationOverlay().updateGeometricHandles(points.map { point in
            let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            return AnnotationDrawingItem(page: page, path: CGPath(ellipseIn: rect, transform: nil),
                                         color: color, lineWidth: 0, fillsPath: true)
        })
    }

    private func commitDrawingPreview(to annotations: [PDFAnnotation], on page: PDFPage) {
        drawingOverlay?.commit(to: annotations)
        refreshAnnotationDisplay(on: page)
    }

    private func refreshVisibleAnnotationDisplay() {
        for page in visiblePages { refreshAnnotationDisplay(on: page) }
    }

    func applyTextFormatting(_ action: TextAnnotationFormattingAction) {
        textAnnotations.apply(action)
    }

    private func recordTextAnnotationChange(_ change: TextAnnotationChange) {
        switch change {
        case .added(let page, let annotation):
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(page: page, annotation: annotation)]))
        case .changed(let page, let annotation, let previous):
            annotationUndoStack.append(.changedTextAnnotation(page: page, annotation: annotation, previous: previous))
        case .moved(let page, let annotation, let previousBounds):
            annotationUndoStack.append(.changedAnnotationBounds(page: page, annotation: annotation, previousBounds: previousBounds))
        case .removed(let page, let annotation):
            annotationUndoStack.append(.erasedAnnotations(removedStrokes: [], addedStrokes: [],
                removedAnnotations: [PDFAnnotationUndoItem(page: page, annotation: annotation)]))
        }
        if isUpdatingFromSwiftUI {
            let notify = onDocumentModified
            DispatchQueue.main.async { notify?() }
        } else {
            onDocumentModified?()
        }
    }

    private func handleGeometricMouseDown(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseDown(with: event)

        case .triangle:
            handleTriangleMouseDown(with: event)

        case .ellipse:
            handleEllipseMouseDown(with: event)

        case .arrow:
            handleArrowMouseDown(with: event)
        }
    }

    private func handleRectangleMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()

        if let rectangle = activeGeometricRectangle {
            if rectangle.page === drawingLocation.page {
                if let corner = rectangleCorner(at: drawingLocation.point, in: rectangle) {
                    activeGeometricInteraction = .resizing(corner: corner, originalRect: rectangle.rect)
                    return
                }

                if rectangle.rect.insetBy(dx: -6, dy: -6).contains(drawingLocation.point) {
                    activeGeometricInteraction = .moving(startPoint: drawingLocation.point, originalRect: rectangle.rect)
                    return
                }
            }

            finishActiveGeometricRectangleEditing()
            return
        }

        if let rectangle = editableRectangle(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricRectangle = rectangle
            refreshGeometricRectangleHandles()
            return
        }

        let rect = normalizedRect(from: drawingLocation.point, to: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeRectangleAnnotation(
            page: drawingLocation.page,
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )

        let rectangle = EditableGeometricRectangle(
            page: drawingLocation.page,
            annotation: annotation,
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        activeGeometricRectangle = rectangle
        activeGeometricInteraction = .drawing(startPoint: drawingLocation.point)
        showGeometricPreview(page: rectangle.page, annotation: rectangle.annotation, points: rectanglePoints(for: rectangle.rect), color: rectangle.color, lineWidth: rectangle.lineWidth)
    }

    private func handleGeometricMouseDragged(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseDragged(with: event)

        case .triangle:
            handleTriangleMouseDragged(with: event)

        case .ellipse:
            handleEllipseMouseDragged(with: event)

        case .arrow:
            handleArrowMouseDragged(with: event)
        }
    }

    private func handleRectangleMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var rectangle = activeGeometricRectangle,
              drawingLocation.page === rectangle.page,
              let interaction = activeGeometricInteraction else {
            return
        }

        switch interaction {
        case .drawing(let startPoint):
            rectangle.rect = normalizedRect(from: startPoint, to: drawingLocation.point)

        case .resizing(let corner, let originalRect):
            rectangle.rect = resizedRect(from: originalRect, moving: corner, to: drawingLocation.point)

        case .moving(let startPoint, let originalRect):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            rectangle.rect = originalRect.offsetBy(dx: offset.width, dy: offset.height)
        }

        activeGeometricRectangle = rectangle
        refreshGeometricRectangle()
    }

    private func handleGeometricMouseUp(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseUp(with: event)

        case .triangle:
            handleTriangleMouseUp(with: event)

        case .ellipse:
            handleEllipseMouseUp(with: event)

        case .arrow:
            handleArrowMouseUp(with: event)
        }
    }

    private func handleRectangleMouseUp(with event: NSEvent) {
        handleRectangleMouseDragged(with: event)

        guard let interaction = activeGeometricInteraction,
              let rectangle = activeGeometricRectangle else {
            return
        }

        activeGeometricInteraction = nil

        if case .drawing = interaction, rectangle.rect.width < 3 || rectangle.rect.height < 3 {
            drawingOverlay?.discardActive()
            activeGeometricRectangle = nil
            return
        }
        refreshGeometricRectangle()
        guard let rectangle = activeGeometricRectangle else { return }

        switch interaction {
        case .drawing:
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: rectangle.page,
                annotation: rectangle.annotation,
                annotationID: rectangle.annotationID
            )]))

        case .resizing(_, let originalRect), .moving(_, let originalRect):
            guard originalRect != rectangle.rect else {
                return
            }

            annotationUndoStack.append(.changedGeometricRectangle(
                page: rectangle.page,
                annotation: rectangle.annotation,
                oldRect: originalRect,
                newRect: rectangle.rect
            ))
        }

        onDocumentModified?()
    }

    private func handleTriangleMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()

        if let triangle = activeGeometricTriangle {
            if triangle.page === drawingLocation.page {
                if let vertexIndex = triangleVertexIndex(at: drawingLocation.point, in: triangle) {
                    activeTriangleInteraction = .resizing(vertexIndex: vertexIndex, originalPoints: triangle.points)
                    return
                }

                if pointIsInsideTriangle(drawingLocation.point, triangle.points) {
                    activeTriangleInteraction = .moving(startPoint: drawingLocation.point, originalPoints: triangle.points)
                    return
                }
            }

            finishActiveGeometricTriangleEditing()
            return
        }

        if let triangle = editableTriangle(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricTriangle = triangle
            refreshGeometricTriangleHandles()
            return
        }

        let points = initialEquilateralTrianglePoints(center: drawingLocation.point, vertex: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeTriangleAnnotation(
            page: drawingLocation.page,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )

        let triangle = EditableGeometricTriangle(
            page: drawingLocation.page,
            annotation: annotation,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        activeGeometricTriangle = triangle
        activeTriangleInteraction = .drawing(center: drawingLocation.point)
        showGeometricPreview(page: triangle.page, annotation: triangle.annotation, points: closedPoints(triangle.points), color: triangle.color, lineWidth: triangle.lineWidth)
    }

    private func handleTriangleMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var triangle = activeGeometricTriangle,
              drawingLocation.page === triangle.page,
              let interaction = activeTriangleInteraction else {
            return
        }

        switch interaction {
        case .drawing(let center):
            triangle.points = initialEquilateralTrianglePoints(center: center, vertex: drawingLocation.point)

        case .resizing(let vertexIndex, let originalPoints):
            guard originalPoints.indices.contains(vertexIndex) else {
                return
            }

            triangle.points = originalPoints
            triangle.points[vertexIndex] = drawingLocation.point

        case .moving(let startPoint, let originalPoints):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            triangle.points = originalPoints.map {
                CGPoint(x: $0.x + offset.width, y: $0.y + offset.height)
            }
        }

        activeGeometricTriangle = triangle
        refreshGeometricTriangle()
    }

    private func handleTriangleMouseUp(with event: NSEvent) {
        handleTriangleMouseDragged(with: event)

        guard let interaction = activeTriangleInteraction,
              let triangle = activeGeometricTriangle else {
            return
        }

        activeTriangleInteraction = nil

        if case .drawing = interaction, triangleArea(triangle.points) < 6 {
            drawingOverlay?.discardActive()
            activeGeometricTriangle = nil
            return
        }
        refreshGeometricTriangle()
        guard let triangle = activeGeometricTriangle else { return }

        switch interaction {
        case .drawing:
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: triangle.page,
                annotation: triangle.annotation,
                annotationID: triangle.annotationID
            )]))

        case .resizing(_, let originalPoints), .moving(_, let originalPoints):
            guard originalPoints != triangle.points else {
                return
            }

            annotationUndoStack.append(.changedGeometricTriangle(
                page: triangle.page,
                annotation: triangle.annotation,
                oldPoints: originalPoints,
                newPoints: triangle.points
            ))
        }

        onDocumentModified?()
    }

    private func handleEllipseMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricArrowEditing()

        if let ellipse = activeGeometricEllipse {
            if ellipse.page === drawingLocation.page {
                if let handle = ellipseHandle(at: drawingLocation.point, in: ellipse) {
                    activeEllipseInteraction = .resizing(handle: handle, originalEllipse: ellipse.geometry)
                    return
                }

                if pointIsInsideEllipse(drawingLocation.point, ellipse.geometry) {
                    activeEllipseInteraction = .moving(startPoint: drawingLocation.point, originalEllipse: ellipse.geometry)
                    return
                }
            }

            finishActiveGeometricEllipseEditing()
            return
        }

        if let ellipse = editableEllipse(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricEllipse = ellipse
            refreshGeometricEllipseHandles()
            return
        }

        let geometry = GeometricEllipseGeometry(
            center: drawingLocation.point,
            radiusX: 1,
            radiusY: 1
        )
        let annotationID = newAnnotationID()
        let annotation = makeEllipseAnnotation(
            page: drawingLocation.page,
            geometry: geometry,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )

        let ellipse = EditableGeometricEllipse(
            page: drawingLocation.page,
            annotation: annotation,
            geometry: geometry,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        activeGeometricEllipse = ellipse
        activeEllipseInteraction = .drawing(center: drawingLocation.point)
        showGeometricPreview(page: ellipse.page, annotation: ellipse.annotation, points: ellipsePoints(for: ellipse.geometry), color: ellipse.color, lineWidth: ellipse.lineWidth)
    }

    private func handleEllipseMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var ellipse = activeGeometricEllipse,
              drawingLocation.page === ellipse.page,
              let interaction = activeEllipseInteraction else {
            return
        }

        switch interaction {
        case .drawing(let center):
            let radius = max(distance(from: center, to: drawingLocation.point), 1)
            ellipse.geometry = GeometricEllipseGeometry(
                center: center,
                radiusX: radius,
                radiusY: radius
            )

        case .resizing(let handle, let originalEllipse):
            ellipse.geometry = resizedEllipse(
                from: originalEllipse,
                moving: handle,
                to: drawingLocation.point
            )

        case .moving(let startPoint, let originalEllipse):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            ellipse.geometry = GeometricEllipseGeometry(
                center: CGPoint(
                    x: originalEllipse.center.x + offset.width,
                    y: originalEllipse.center.y + offset.height
                ),
                radiusX: originalEllipse.radiusX,
                radiusY: originalEllipse.radiusY
            )
        }

        activeGeometricEllipse = ellipse
        refreshGeometricEllipse()
    }

    private func handleEllipseMouseUp(with event: NSEvent) {
        handleEllipseMouseDragged(with: event)

        guard let interaction = activeEllipseInteraction,
              let ellipse = activeGeometricEllipse else {
            return
        }

        activeEllipseInteraction = nil

        if case .drawing = interaction, ellipse.geometry.radiusX < 3 || ellipse.geometry.radiusY < 3 {
            drawingOverlay?.discardActive()
            activeGeometricEllipse = nil
            return
        }
        refreshGeometricEllipse()
        guard let ellipse = activeGeometricEllipse else { return }

        switch interaction {
        case .drawing:
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: ellipse.page,
                annotation: ellipse.annotation,
                annotationID: ellipse.annotationID
            )]))

        case .resizing(_, let originalEllipse), .moving(_, let originalEllipse):
            guard originalEllipse != ellipse.geometry else {
                return
            }

            annotationUndoStack.append(.changedGeometricEllipse(
                page: ellipse.page,
                annotation: ellipse.annotation,
                oldGeometry: originalEllipse,
                newGeometry: ellipse.geometry
            ))
        }

        onDocumentModified?()
    }

    private func handleArrowMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()

        if let arrow = activeGeometricArrow {
            if arrow.page === drawingLocation.page {
                if let endpoint = arrowEndpoint(at: drawingLocation.point, in: arrow) {
                    activeArrowInteraction = .resizing(endpoint: endpoint, originalPoints: arrow.points)
                    return
                }

                if pointIsNearArrow(drawingLocation.point, arrowPoints: arrow.points, lineWidth: arrow.lineWidth) {
                    activeArrowInteraction = .moving(startPoint: drawingLocation.point, originalPoints: arrow.points)
                    return
                }
            }

            finishActiveGeometricArrowEditing()
            return
        }

        if let arrow = editableArrow(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricArrow = arrow
            refreshGeometricArrowHandles()
            return
        }

        let points = GeometricArrowPoints(start: drawingLocation.point, end: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeArrowAnnotation(
            page: drawingLocation.page,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )

        let arrow = EditableGeometricArrow(
            page: drawingLocation.page,
            annotation: annotation,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        activeGeometricArrow = arrow
        activeArrowInteraction = .drawing(startPoint: drawingLocation.point)
        showGeometricPreview(page: arrow.page, annotation: arrow.annotation, points: arrowPathPoints(for: arrow.points, lineWidth: arrow.lineWidth), color: arrow.color, lineWidth: arrow.lineWidth)
    }

    private func handleArrowMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var arrow = activeGeometricArrow,
              drawingLocation.page === arrow.page,
              let interaction = activeArrowInteraction else {
            return
        }

        switch interaction {
        case .drawing(let startPoint):
            arrow.points = GeometricArrowPoints(start: startPoint, end: drawingLocation.point)

        case .resizing(let endpoint, let originalPoints):
            switch endpoint {
            case .start:
                arrow.points = GeometricArrowPoints(start: drawingLocation.point, end: originalPoints.end)

            case .end:
                arrow.points = GeometricArrowPoints(start: originalPoints.start, end: drawingLocation.point)
            }

        case .moving(let startPoint, let originalPoints):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            arrow.points = GeometricArrowPoints(
                start: CGPoint(
                    x: originalPoints.start.x + offset.width,
                    y: originalPoints.start.y + offset.height
                ),
                end: CGPoint(
                    x: originalPoints.end.x + offset.width,
                    y: originalPoints.end.y + offset.height
                )
            )
        }

        activeGeometricArrow = arrow
        refreshGeometricArrow()
    }

    private func handleArrowMouseUp(with event: NSEvent) {
        handleArrowMouseDragged(with: event)

        guard let interaction = activeArrowInteraction,
              let arrow = activeGeometricArrow else {
            return
        }

        activeArrowInteraction = nil

        if case .drawing = interaction, distance(from: arrow.points.start, to: arrow.points.end) < 3 {
            drawingOverlay?.discardActive()
            activeGeometricArrow = nil
            return
        }
        refreshGeometricArrow()
        guard let arrow = activeGeometricArrow else { return }

        switch interaction {
        case .drawing:
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: arrow.page,
                annotation: arrow.annotation,
                annotationID: arrow.annotationID
            )]))

        case .resizing(_, let originalPoints), .moving(_, let originalPoints):
            guard originalPoints != arrow.points else {
                return
            }

            annotationUndoStack.append(.changedGeometricArrow(
                page: arrow.page,
                annotation: arrow.annotation,
                oldPoints: originalPoints,
                newPoints: arrow.points
            ))
        }

        onDocumentModified?()
    }

    private func continuePenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === activePenPage else {
            return
        }

        if hasStandardizedActivePenShape {
            return
        }
        guard activePenPoints.last != drawingLocation.point else { return }

        if hasStraightenedActivePenPath {
            activePenPoints[activePenPoints.count - 1] = drawingLocation.point
        } else {
            activePenPoints.append(drawingLocation.point)
            scheduleActivePenPauseAction()
        }

        refreshActivePenPreview()
    }

    private func finishPenDrawing() {
        cancelPenStraightening()

        if let activePenPage = activePenPage, !activePenPoints.isEmpty {
            let style = activePenStyle ?? activeInkStyle
            let annotation = makeInkAnnotation(page: activePenPage, points: activePenPoints,
                                               color: style.color, lineWidth: style.lineWidth)
            activePenPage.addAnnotation(annotation)
            trackedInkStrokes[ObjectIdentifier(annotation)] = TrackedInkStroke(
                page: activePenPage,
                annotation: annotation,
                points: activePenPoints,
                color: style.color,
                lineWidth: style.lineWidth
            )
            annotationUndoStack.append(
                .addedAnnotations([PDFAnnotationUndoItem(
                    page: activePenPage,
                    annotation: annotation
                )])
            )
            commitDrawingPreview(to: [annotation], on: activePenPage)
            onDocumentModified?()
        }
        activePenPage = nil
        activePenStyle = nil
        activePenPoints = []
        hasStraightenedActivePenPath = false
        hasStandardizedActivePenShape = false
    }

    private func standardizeActivePenShapeIfNeeded() {
        guard selectedAnnotationTool == .pen,
              penMode == .geometricShape,
              !hasStraightenedActivePenPath,
              !hasStandardizedActivePenShape,
              activePenPage != nil,
              let standardizedPoints = standardizedShapePoints(from: activePenPoints) else {
            return
        }

        activePenPoints = standardizedPoints
        hasStandardizedActivePenShape = true
        refreshActivePenPreview()
    }

    private func standardizedShapePoints(from points: [CGPoint]) -> [CGPoint]? {
        let cleanedPoints = cleanedShapePoints(points)

        guard cleanedPoints.count >= 12,
              let firstPoint = cleanedPoints.first,
              let lastPoint = cleanedPoints.last else {
            return nil
        }

        let bounds = boundingRect(for: cleanedPoints)
        let minDimension = min(bounds.width, bounds.height)

        guard bounds.width >= 14,
              bounds.height >= 14,
              distance(from: firstPoint, to: lastPoint) <= 10,
              pathLength(of: cleanedPoints) >= (bounds.width + bounds.height) * 1.35 else {
            return nil
        }

        let simplifiedPoints = simplifiedClosedShapePoints(
            cleanedPoints,
            epsilon: max(7, minDimension * 0.12)
        )

        if simplifiedPoints.count == 3 {
            return closedPoints(simplifiedPoints)
        }

        if simplifiedPoints.count <= 5,
           resemblesRectangle(corners: simplifiedPoints, bounds: bounds) {
            return rectanglePoints(for: bounds)
        }

        if simplifiedPoints.count >= 5 {
            return ellipsePoints(in: bounds)
        }

        return nil
    }

    private func cleanedShapePoints(_ points: [CGPoint]) -> [CGPoint] {
        points.reduce(into: []) { result, point in
            guard let previousPoint = result.last else {
                result.append(point)
                return
            }

            if distance(from: previousPoint, to: point) >= 1 {
                result.append(point)
            }
        }
    }

    private func boundingRect(for points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        let minX = xs.min() ?? 0
        let maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 0

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func pathLength(of points: [CGPoint]) -> CGFloat {
        guard points.count >= 2 else {
            return 0
        }

        return (0..<(points.count - 1)).reduce(CGFloat(0)) { length, index in
            length + distance(from: points[index], to: points[index + 1])
        }
    }

    private func simplifiedClosedShapePoints(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard let firstPoint = points.first else {
            return []
        }

        var closedPoints = points
        closedPoints.append(firstPoint)
        var simplifiedPoints = simplifyPolyline(closedPoints, epsilon: epsilon)

        if let first = simplifiedPoints.first,
           let last = simplifiedPoints.last,
           distance(from: first, to: last) <= epsilon {
            simplifiedPoints.removeLast()
        }

        return simplifiedPoints
    }

    private func simplifyPolyline(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count > 2,
              let firstPoint = points.first,
              let lastPoint = points.last else {
            return points
        }

        var farthestIndex = 0
        var farthestDistance: CGFloat = 0

        for index in 1..<(points.count - 1) {
            let pointDistance = distance(
                from: points[index],
                toSegmentStart: firstPoint,
                end: lastPoint
            )

            if pointDistance > farthestDistance {
                farthestDistance = pointDistance
                farthestIndex = index
            }
        }

        guard farthestDistance > epsilon else {
            return [firstPoint, lastPoint]
        }

        let left = simplifyPolyline(Array(points[0...farthestIndex]), epsilon: epsilon)
        let right = simplifyPolyline(Array(points[farthestIndex..<points.count]), epsilon: epsilon)

        return Array(left.dropLast()) + right
    }

    private func resemblesRectangle(corners: [CGPoint], bounds: CGRect) -> Bool {
        let expectedCorners = [
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.maxY),
            CGPoint(x: bounds.minX, y: bounds.maxY)
        ]
        let tolerance = max(10, min(bounds.width, bounds.height) * 0.28)

        return corners.allSatisfy { corner in
            expectedCorners.contains { expectedCorner in
                distance(from: corner, to: expectedCorner) <= tolerance
            }
        }
    }

    private func rectanglePoints(for bounds: CGRect) -> [CGPoint] {
        closedPoints([
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.maxY),
            CGPoint(x: bounds.minX, y: bounds.maxY)
        ])
    }

    private func ellipsePoints(in bounds: CGRect) -> [CGPoint] {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radiusX = bounds.width / 2
        let radiusY = bounds.height / 2
        let segmentCount = 48
        let points = (0..<segmentCount).map { index in
            let angle = CGFloat(index) / CGFloat(segmentCount) * 2 * CGFloat.pi

            return CGPoint(
                x: center.x + cos(angle) * radiusX,
                y: center.y + sin(angle) * radiusY
            )
        }

        return closedPoints(points)
    }

    private func closedPoints(_ points: [CGPoint]) -> [CGPoint] {
        guard let firstPoint = points.first else {
            return points
        }

        return points + [firstPoint]
    }

    private func makeRectangleAnnotation(
        page: PDFPage,
        rect: CGRect,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let annotation = makeInkAnnotation(
            page: page,
            points: rectanglePoints(for: rect),
            color: color,
            lineWidth: lineWidth
        )
        PaperInkMetadata.write(serializedInkStroke(points: rectanglePoints(for: rect), lineWidth: lineWidth, annotationID: annotationID), to: annotation)
        return annotation
    }

    private func rectangleCorners(for rect: CGRect) -> [GeometricRectangleCorner: CGPoint] {
        [
            .topLeft: CGPoint(x: rect.minX, y: rect.maxY),
            .topRight: CGPoint(x: rect.maxX, y: rect.maxY),
            .bottomRight: CGPoint(x: rect.maxX, y: rect.minY),
            .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        ]
    }

    private func rectangleCorner(at point: CGPoint, in rectangle: EditableGeometricRectangle) -> GeometricRectangleCorner? {
        let radius = max(6, rectangle.lineWidth * 2)

        return rectangleCorners(for: rectangle.rect).first { _, cornerPoint in
            distance(from: point, to: cornerPoint) <= radius
        }?.key
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func resizedRect(
        from rect: CGRect,
        moving corner: GeometricRectangleCorner,
        to point: CGPoint
    ) -> CGRect {
        let oppositePoint: CGPoint

        switch corner {
        case .topLeft:
            oppositePoint = CGPoint(x: rect.maxX, y: rect.minY)

        case .topRight:
            oppositePoint = CGPoint(x: rect.minX, y: rect.minY)

        case .bottomRight:
            oppositePoint = CGPoint(x: rect.minX, y: rect.maxY)

        case .bottomLeft:
            oppositePoint = CGPoint(x: rect.maxX, y: rect.maxY)
        }

        return normalizedRect(from: oppositePoint, to: point)
    }

    private func refreshGeometricRectangle() {
        guard var rectangle = activeGeometricRectangle else {
            return
        }

        if activeGeometricInteraction != nil {
            showGeometricPreview(page: rectangle.page, annotation: rectangle.annotation, points: rectanglePoints(for: rectangle.rect), color: rectangle.color, lineWidth: rectangle.lineWidth)
            if case .drawing? = activeGeometricInteraction {} else { refreshGeometricRectangleHandles() }
            return
        }
        rectangle.annotation.shouldDisplay = true
        rectangle.page.removeAnnotation(rectangle.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(rectangle.annotation))

        let annotation = makeRectangleAnnotation(
            page: rectangle.page,
            rect: rectangle.rect,
            color: rectangle.color,
            lineWidth: rectangle.lineWidth,
            annotationID: rectangle.annotationID
        )
        rectangle.page.addAnnotation(annotation)
        rectangle.annotation = annotation

        updateTrackedRectangle(rectangle)
        activeGeometricRectangle = rectangle
        commitDrawingPreview(to: [annotation], on: rectangle.page)

        refreshGeometricRectangleHandles()
    }

    private func refreshGeometricRectangleHandles() {
        guard let rectangle = activeGeometricRectangle else { return }
        updateGeometricHandles(on: rectangle.page, points: Array(rectangleCorners(for: rectangle.rect).values),
                               color: rectangle.color, lineWidth: rectangle.lineWidth)
    }

    private func finishActiveGeometricRectangleEditing() {
        if activeGeometricInteraction != nil, let event = lastDrawingEvent { handleRectangleMouseUp(with: event) }
        guard activeGeometricRectangle != nil else { return }
        drawingOverlay?.updateGeometricHandles([])
        activeGeometricRectangle = nil
        activeGeometricInteraction = nil
    }

    private func updateTrackedRectangle(_ rectangle: EditableGeometricRectangle) {
        trackedInkStrokes[ObjectIdentifier(rectangle.annotation)] = TrackedInkStroke(
            page: rectangle.page,
            annotation: rectangle.annotation,
            points: rectanglePoints(for: rectangle.rect),
            color: rectangle.color,
            lineWidth: rectangle.lineWidth
        )
    }

    private func editableRectangle(at point: CGPoint, on page: PDFPage) -> EditableGeometricRectangle? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)),
                  isSerializedRectangle(points: parsed.points),
                  pointIsNearRectangleBorder(point, rect: boundingRect(for: parsed.points), lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricRectangle(
                page: page,
                annotation: annotation,
                rect: boundingRect(for: parsed.points),
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID()
            )
        }

        return nil
    }

    private func isSerializedRectangle(points: [CGPoint]) -> Bool {
        guard points.count == 5,
              let firstPoint = points.first,
              let lastPoint = points.last,
              distance(from: firstPoint, to: lastPoint) <= 0.01 else {
            return false
        }

        let rect = boundingRect(for: points)
        let expected = rectanglePoints(for: rect)

        return zip(points, expected).allSatisfy { point, expectedPoint in
            distance(from: point, to: expectedPoint) <= 0.01
        }
    }

    private func pointIsNearRectangleBorder(_ point: CGPoint, rect: CGRect, lineWidth: CGFloat) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        let outerRect = rect.insetBy(dx: -tolerance, dy: -tolerance)
        let innerRect = rect.insetBy(dx: tolerance, dy: tolerance)

        guard outerRect.contains(point) else {
            return false
        }

        if innerRect.width <= 0 || innerRect.height <= 0 {
            return true
        }

        return !innerRect.contains(point)
    }

    private func initialEquilateralTrianglePoints(center: CGPoint, vertex: CGPoint) -> [CGPoint] {
        let radius = max(distance(from: center, to: vertex), 1)
        let tipDirection: CGFloat = vertex.y < center.y ? 1 : -1
        let tip = CGPoint(x: center.x, y: center.y + tipDirection * radius)
        let sideOffsetX = sqrt(CGFloat(3)) * radius / 2
        let sideY = center.y - tipDirection * radius / 2

        return [
            tip,
            CGPoint(x: center.x + sideOffsetX, y: sideY),
            CGPoint(x: center.x - sideOffsetX, y: sideY)
        ]
    }

    private func makeTriangleAnnotation(
        page: PDFPage,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let annotation = makeInkAnnotation(
            page: page,
            points: closedPoints(points),
            color: color,
            lineWidth: lineWidth
        )
        PaperInkMetadata.write(serializedInkStroke(points: closedPoints(points), lineWidth: lineWidth, annotationID: annotationID), to: annotation)
        return annotation
    }

    private func triangleVertexIndex(at point: CGPoint, in triangle: EditableGeometricTriangle) -> Int? {
        let radius = max(6, triangle.lineWidth * 2)

        return triangle.points.indices.first { index in
            distance(from: point, to: triangle.points[index]) <= radius
        }
    }

    private func refreshGeometricTriangle() {
        guard var triangle = activeGeometricTriangle else {
            return
        }

        if activeTriangleInteraction != nil {
            showGeometricPreview(page: triangle.page, annotation: triangle.annotation, points: closedPoints(triangle.points), color: triangle.color, lineWidth: triangle.lineWidth)
            if case .drawing? = activeTriangleInteraction {} else { refreshGeometricTriangleHandles() }
            return
        }
        triangle.annotation.shouldDisplay = true
        triangle.page.removeAnnotation(triangle.annotation)
        let annotation = makeTriangleAnnotation(
            page: triangle.page,
            points: triangle.points,
            color: triangle.color,
            lineWidth: triangle.lineWidth,
            annotationID: triangle.annotationID
        )
        triangle.page.addAnnotation(annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(triangle.annotation))
        triangle.annotation = annotation

        updateTrackedTriangle(triangle)
        activeGeometricTriangle = triangle
        commitDrawingPreview(to: [annotation], on: triangle.page)

        refreshGeometricTriangleHandles()
    }

    private func refreshGeometricTriangleHandles() {
        guard let triangle = activeGeometricTriangle else { return }
        updateGeometricHandles(on: triangle.page, points: Array(triangle.points),
                               color: triangle.color, lineWidth: triangle.lineWidth)
    }

    private func finishActiveGeometricTriangleEditing() {
        if activeTriangleInteraction != nil, let event = lastDrawingEvent { handleTriangleMouseUp(with: event) }
        guard activeGeometricTriangle != nil else { return }
        drawingOverlay?.updateGeometricHandles([])
        activeGeometricTriangle = nil
        activeTriangleInteraction = nil
    }

    private func updateTrackedTriangle(_ triangle: EditableGeometricTriangle) {
        trackedInkStrokes[ObjectIdentifier(triangle.annotation)] = TrackedInkStroke(
            page: triangle.page,
            annotation: triangle.annotation,
            points: closedPoints(triangle.points),
            color: triangle.color,
            lineWidth: triangle.lineWidth
        )
    }

    private func editableTriangle(at point: CGPoint, on page: PDFPage) -> EditableGeometricTriangle? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)),
                  isSerializedTriangle(points: parsed.points),
                  pointIsNearTriangleBorder(point, points: Array(parsed.points.prefix(3)), lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricTriangle(
                page: page,
                annotation: annotation,
                points: Array(parsed.points.prefix(3)),
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID()
            )
        }

        return nil
    }

    private func isSerializedTriangle(points: [CGPoint]) -> Bool {
        guard points.count == 4,
              let firstPoint = points.first,
              let lastPoint = points.last else {
            return false
        }

        return distance(from: firstPoint, to: lastPoint) <= 0.01
    }

    private func pointIsNearTriangleBorder(_ point: CGPoint, points: [CGPoint], lineWidth: CGFloat) -> Bool {
        guard points.count == 3 else {
            return false
        }

        let tolerance = max(5, lineWidth * 2.5)
        let closed = closedPoints(points)

        return (0..<3).contains { index in
            distance(from: point, toSegmentStart: closed[index], end: closed[index + 1]) <= tolerance
        }
    }

    private func annotationMatchingSerializedPoints(on page: PDFPage, expectedPoints: [CGPoint]) -> PDFAnnotation? {
        page.annotations.reversed().first { annotation in
            guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)),
                  parsed.points.count == expectedPoints.count else {
                return false
            }

            return zip(parsed.points, expectedPoints).allSatisfy { point, expectedPoint in
                distance(from: point, to: expectedPoint) <= 0.1
            }
        }
    }

    private func pointIsInsideTriangle(_ point: CGPoint, _ points: [CGPoint]) -> Bool {
        guard points.count == 3 else {
            return false
        }

        let area = triangleArea(points)
        let area1 = triangleArea([point, points[1], points[2]])
        let area2 = triangleArea([points[0], point, points[2]])
        let area3 = triangleArea([points[0], points[1], point])

        return abs(area - (area1 + area2 + area3)) <= max(1, area * 0.02)
    }

    private func triangleArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count == 3 else {
            return 0
        }

        return abs(
            points[0].x * (points[1].y - points[2].y) +
            points[1].x * (points[2].y - points[0].y) +
            points[2].x * (points[0].y - points[1].y)
        ) / 2
    }

    private func ellipsePoints(for geometry: GeometricEllipseGeometry) -> [CGPoint] {
        let segmentCount = 64
        let points = (0..<segmentCount).map { index in
            let angle = CGFloat(index) / CGFloat(segmentCount) * 2 * CGFloat.pi

            return CGPoint(
                x: geometry.center.x + cos(angle) * geometry.radiusX,
                y: geometry.center.y + sin(angle) * geometry.radiusY
            )
        }

        return closedPoints(points)
    }

    private func makeEllipseAnnotation(
        page: PDFPage,
        geometry: GeometricEllipseGeometry,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let points = ellipsePoints(for: geometry)
        let annotation = makeInkAnnotation(
            page: page,
            points: points,
            color: color,
            lineWidth: lineWidth
        )
        PaperInkMetadata.write(serializedInkStroke(points: points, lineWidth: lineWidth, annotationID: annotationID), to: annotation)
        return annotation
    }

    private func ellipseHandles(for geometry: GeometricEllipseGeometry) -> [GeometricEllipseHandle: CGPoint] {
        [
            .left: CGPoint(x: geometry.center.x - geometry.radiusX, y: geometry.center.y),
            .right: CGPoint(x: geometry.center.x + geometry.radiusX, y: geometry.center.y),
            .top: CGPoint(x: geometry.center.x, y: geometry.center.y + geometry.radiusY),
            .bottom: CGPoint(x: geometry.center.x, y: geometry.center.y - geometry.radiusY)
        ]
    }

    private func ellipseHandle(at point: CGPoint, in ellipse: EditableGeometricEllipse) -> GeometricEllipseHandle? {
        let radius = max(6, ellipse.lineWidth * 2)

        return ellipseHandles(for: ellipse.geometry).first { _, handlePoint in
            distance(from: point, to: handlePoint) <= radius
        }?.key
    }

    private func resizedEllipse(
        from geometry: GeometricEllipseGeometry,
        moving handle: GeometricEllipseHandle,
        to point: CGPoint
    ) -> GeometricEllipseGeometry {
        switch handle {
        case .left, .right:
            return GeometricEllipseGeometry(
                center: geometry.center,
                radiusX: max(abs(point.x - geometry.center.x), 1),
                radiusY: geometry.radiusY
            )

        case .top, .bottom:
            return GeometricEllipseGeometry(
                center: geometry.center,
                radiusX: geometry.radiusX,
                radiusY: max(abs(point.y - geometry.center.y), 1)
            )
        }
    }

    private func refreshGeometricEllipse() {
        guard var ellipse = activeGeometricEllipse else {
            return
        }

        if activeEllipseInteraction != nil {
            showGeometricPreview(page: ellipse.page, annotation: ellipse.annotation, points: ellipsePoints(for: ellipse.geometry), color: ellipse.color, lineWidth: ellipse.lineWidth)
            if case .drawing? = activeEllipseInteraction {} else { refreshGeometricEllipseHandles() }
            return
        }
        ellipse.annotation.shouldDisplay = true
        ellipse.page.removeAnnotation(ellipse.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(ellipse.annotation))

        let annotation = makeEllipseAnnotation(
            page: ellipse.page,
            geometry: ellipse.geometry,
            color: ellipse.color,
            lineWidth: ellipse.lineWidth,
            annotationID: ellipse.annotationID
        )
        ellipse.page.addAnnotation(annotation)
        ellipse.annotation = annotation

        updateTrackedEllipse(ellipse)
        activeGeometricEllipse = ellipse
        commitDrawingPreview(to: [annotation], on: ellipse.page)

        refreshGeometricEllipseHandles()
    }

    private func refreshGeometricEllipseHandles() {
        guard let ellipse = activeGeometricEllipse else { return }
        updateGeometricHandles(on: ellipse.page, points: Array(ellipseHandles(for: ellipse.geometry).values),
                               color: ellipse.color, lineWidth: ellipse.lineWidth)
    }

    private func finishActiveGeometricEllipseEditing() {
        if activeEllipseInteraction != nil, let event = lastDrawingEvent { handleEllipseMouseUp(with: event) }
        guard activeGeometricEllipse != nil else { return }
        drawingOverlay?.updateGeometricHandles([])
        activeGeometricEllipse = nil
        activeEllipseInteraction = nil
    }

    private func updateTrackedEllipse(_ ellipse: EditableGeometricEllipse) {
        trackedInkStrokes[ObjectIdentifier(ellipse.annotation)] = TrackedInkStroke(
            page: ellipse.page,
            annotation: ellipse.annotation,
            points: ellipsePoints(for: ellipse.geometry),
            color: ellipse.color,
            lineWidth: ellipse.lineWidth
        )
    }

    private func editableEllipse(at point: CGPoint, on page: PDFPage) -> EditableGeometricEllipse? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)),
                  let geometry = ellipseGeometry(fromSerializedPoints: parsed.points),
                  pointIsNearEllipseBorder(point, geometry: geometry, lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricEllipse(
                page: page,
                annotation: annotation,
                geometry: geometry,
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID()
            )
        }

        return nil
    }

    private func ellipseGeometry(fromSerializedPoints points: [CGPoint]) -> GeometricEllipseGeometry? {
        guard points.count == 65,
              let firstPoint = points.first,
              let lastPoint = points.last,
              distance(from: firstPoint, to: lastPoint) <= 0.01 else {
            return nil
        }

        let bounds = boundingRect(for: points)

        guard bounds.width > 0, bounds.height > 0 else {
            return nil
        }

        return GeometricEllipseGeometry(
            center: CGPoint(x: bounds.midX, y: bounds.midY),
            radiusX: bounds.width / 2,
            radiusY: bounds.height / 2
        )
    }

    private func pointIsNearEllipseBorder(
        _ point: CGPoint,
        geometry: GeometricEllipseGeometry,
        lineWidth: CGFloat
    ) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        let points = ellipsePoints(for: geometry)

        return (0..<(points.count - 1)).contains { index in
            distance(from: point, toSegmentStart: points[index], end: points[index + 1]) <= tolerance
        }
    }

    private func pointIsInsideEllipse(_ point: CGPoint, _ geometry: GeometricEllipseGeometry) -> Bool {
        guard geometry.radiusX > 0, geometry.radiusY > 0 else {
            return false
        }

        let normalizedX = (point.x - geometry.center.x) / geometry.radiusX
        let normalizedY = (point.y - geometry.center.y) / geometry.radiusY
        return normalizedX * normalizedX + normalizedY * normalizedY <= 1
    }

    private func arrowPathPoints(for points: GeometricArrowPoints, lineWidth: CGFloat) -> [CGPoint] {
        let length = distance(from: points.start, to: points.end)

        guard length > 0 else {
            return [points.start, points.end]
        }

        let angle = atan2(points.end.y - points.start.y, points.end.x - points.start.x)
        let wingLength = max(7, lineWidth * 3.5)
        let wingAngle = CGFloat.pi / 6
        let leftWing = CGPoint(
            x: points.end.x - cos(angle - wingAngle) * wingLength,
            y: points.end.y - sin(angle - wingAngle) * wingLength
        )
        let rightWing = CGPoint(
            x: points.end.x - cos(angle + wingAngle) * wingLength,
            y: points.end.y - sin(angle + wingAngle) * wingLength
        )

        return [
            points.start,
            points.end,
            leftWing,
            points.end,
            rightWing
        ]
    }

    private func makeArrowAnnotation(
        page: PDFPage,
        points: GeometricArrowPoints,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let pathPoints = arrowPathPoints(for: points, lineWidth: lineWidth)
        let annotation = makeInkAnnotation(
            page: page,
            points: pathPoints,
            color: color,
            lineWidth: lineWidth
        )
        PaperInkMetadata.write(serializedInkStroke(points: pathPoints, lineWidth: lineWidth, annotationID: annotationID), to: annotation)
        return annotation
    }

    private func arrowPoints(fromSerializedPoints points: [CGPoint]) -> GeometricArrowPoints? {
        guard points.count == 5,
              distance(from: points[1], to: points[3]) <= 0.01 else {
            return nil
        }

        return GeometricArrowPoints(start: points[0], end: points[1])
    }

    private func arrowEndpoint(at point: CGPoint, in arrow: EditableGeometricArrow) -> GeometricArrowEndpoint? {
        let radius = max(6, arrow.lineWidth * 2)

        if distance(from: point, to: arrow.points.start) <= radius {
            return .start
        }

        if distance(from: point, to: arrow.points.end) <= radius {
            return .end
        }

        return nil
    }

    private func pointIsNearArrow(_ point: CGPoint, arrowPoints: GeometricArrowPoints, lineWidth: CGFloat) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        return distance(from: point, toSegmentStart: arrowPoints.start, end: arrowPoints.end) <= tolerance
    }

    private func refreshGeometricArrow() {
        guard var arrow = activeGeometricArrow else {
            return
        }

        if activeArrowInteraction != nil {
            showGeometricPreview(page: arrow.page, annotation: arrow.annotation, points: arrowPathPoints(for: arrow.points, lineWidth: arrow.lineWidth), color: arrow.color, lineWidth: arrow.lineWidth)
            if case .drawing? = activeArrowInteraction {} else { refreshGeometricArrowHandles() }
            return
        }
        arrow.annotation.shouldDisplay = true
        arrow.page.removeAnnotation(arrow.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(arrow.annotation))

        let annotation = makeArrowAnnotation(
            page: arrow.page,
            points: arrow.points,
            color: arrow.color,
            lineWidth: arrow.lineWidth,
            annotationID: arrow.annotationID
        )
        arrow.page.addAnnotation(annotation)
        arrow.annotation = annotation

        updateTrackedArrow(arrow)
        activeGeometricArrow = arrow
        commitDrawingPreview(to: [annotation], on: arrow.page)

        refreshGeometricArrowHandles()
    }

    private func refreshGeometricArrowHandles() {
        guard let arrow = activeGeometricArrow else { return }
        updateGeometricHandles(on: arrow.page, points: Array([arrow.points.start, arrow.points.end]),
                               color: arrow.color, lineWidth: arrow.lineWidth)
    }

    private func finishActiveGeometricArrowEditing() {
        if activeArrowInteraction != nil, let event = lastDrawingEvent { handleArrowMouseUp(with: event) }
        guard activeGeometricArrow != nil else { return }
        drawingOverlay?.updateGeometricHandles([])
        activeGeometricArrow = nil
        activeArrowInteraction = nil
    }

    private func updateTrackedArrow(_ arrow: EditableGeometricArrow) {
        trackedInkStrokes[ObjectIdentifier(arrow.annotation)] = TrackedInkStroke(
            page: arrow.page,
            annotation: arrow.annotation,
            points: arrowPathPoints(for: arrow.points, lineWidth: arrow.lineWidth),
            color: arrow.color,
            lineWidth: arrow.lineWidth
        )
    }

    private func editableArrow(at point: CGPoint, on page: PDFPage) -> EditableGeometricArrow? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)),
                  let arrowPoints = arrowPoints(fromSerializedPoints: parsed.points),
                  pointIsNearArrow(point, arrowPoints: arrowPoints, lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricArrow(
                page: page,
                annotation: annotation,
                points: arrowPoints,
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID()
            )
        }

        return nil
    }

    private func startUnderlineDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        clearSelection()
        activeUnderlineDrag = (
            page: drawingLocation.page,
            start: drawingLocation.point,
            style: activeInkStyle,
            tool: selectedAnnotationTool
        )
        refreshUnderlinePreview(to: drawingLocation.point)
    }

    private func updateUnderlineDrawing(with event: NSEvent) {
        guard let activeUnderlineDrag,
              let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === activeUnderlineDrag.page else {
            return
        }

        refreshUnderlinePreview(to: drawingLocation.point)
    }

    private func finishUnderlineDrawing(with event: NSEvent) {
        guard let activeUnderlineDrag else {
            return
        }

        let endPoint = drawingLocation(for: event)?.point ?? activeUnderlineDrag.start
        let selection = underlineSelection(from: activeUnderlineDrag.start, to: endPoint, on: activeUnderlineDrag.page)
        refreshUnderlinePreview(to: endPoint)
        self.activeUnderlineDrag = nil
        clearSelection()

        guard let selection else {
            discardUnderlinePreview()
            return
        }

        let addedItems = addUnderlineAnnotations(
            for: selection,
            style: activeUnderlineDrag.style,
            tool: activeUnderlineDrag.tool
        )

        guard !addedItems.isEmpty else {
            discardUnderlinePreview()
            return
        }

        annotationUndoStack.append(.addedAnnotations(addedItems))
        commitDrawingPreview(to: addedItems.map(\.annotation), on: activeUnderlineDrag.page)
        onDocumentModified?()
    }

    private func cancelUnderlineDrawing() {
        activeUnderlineDrag = nil
        discardUnderlinePreview()
        clearSelection()
    }

    private func refreshUnderlinePreview(to point: CGPoint) {
        guard let activeUnderlineDrag else {
            return
        }

        guard let selection = underlineSelection(from: activeUnderlineDrag.start, to: point, on: activeUnderlineDrag.page) else {
            discardUnderlinePreview()
            clearSelection()
            return
        }
        let selections = selection.selectionsByLine()
        let lines = selections.isEmpty ? [selection] : selections
        let items = lines.flatMap { line in
            line.pages.compactMap { page -> AnnotationDrawingItem? in
                let bounds = line.bounds(for: page).insetBy(dx: -1, dy: 0)
                guard bounds.width > 0, bounds.height > 0 else { return nil }
                if activeUnderlineDrag.tool == .highlighter {
                    return .highlight(on: page, rect: bounds, color: activeUnderlineDrag.style.color)
                }
                let y = bounds.minY + max(activeUnderlineDrag.style.lineWidth, 1)
                return .stroke(on: page, points: [CGPoint(x: bounds.minX, y: y), CGPoint(x: bounds.maxX, y: y)],
                               color: activeUnderlineDrag.style.color, lineWidth: activeUnderlineDrag.style.lineWidth)
            }
        }
        showDrawingPreview(items)
        clearSelection()
    }

    private func discardUnderlinePreview() {
        drawingOverlay?.discardActive()
    }

    private func underlineSelection(from start: CGPoint, to end: CGPoint, on page: PDFPage) -> PDFSelection? {
        guard distance(from: start, to: end) > 1 else {
            return nil
        }

        return page.selection(from: start, to: end)
    }

    @discardableResult
    private func addUnderlineAnnotations(
        for selection: PDFSelection,
        style: AnnotationStyle,
        tool: AnnotationTool
    ) -> [PDFAnnotationUndoItem] {
        let lineSelections = selection.selectionsByLine()
        let selectedLines = lineSelections.isEmpty ? [selection] : lineSelections
        var addedItems: [PDFAnnotationUndoItem] = []

        for lineSelection in selectedLines {
            for page in lineSelection.pages {
                let textBounds = lineSelection.bounds(for: page)
                let bounds = textBounds.insetBy(dx: -1, dy: 0)

                guard bounds.width > 0, bounds.height > 0 else {
                    continue
                }

                let underlineLineWidth = tool == .highlighter ? max(textBounds.height * 1.02, 1) : style.lineWidth
                let underlineY = tool == .highlighter
                    ? bounds.midY
                    : bounds.minY + max(style.lineWidth, 1)
                let points = [
                    CGPoint(x: bounds.minX, y: underlineY),
                    CGPoint(x: bounds.maxX, y: underlineY)
                ]
                let annotation = tool == .highlighter
                    ? makeHighlighterUnderlineAnnotation(
                        page: page,
                        bounds: bounds,
                        points: points,
                        color: style.color,
                        lineWidth: underlineLineWidth
                    )
                    : makeInkAnnotation(
                        page: page,
                        points: points,
                        color: style.color,
                        lineWidth: underlineLineWidth
                    )

                page.addAnnotation(annotation)
                trackedInkStrokes[ObjectIdentifier(annotation)] = TrackedInkStroke(
                    page: page, annotation: annotation, points: points,
                    color: style.color, lineWidth: underlineLineWidth
                )
                addedItems.append(PDFAnnotationUndoItem(
                    page: page,
                    annotation: annotation
                ))
            }
        }

        return addedItems
    }

    private func refreshActivePenPreview() {
        guard let page = activePenPage,
              activePenPoints.count > 0 else {
            return
        }

        let style = activePenStyle ?? activeInkStyle
        showDrawingPreview([.stroke(on: page, points: activePenPoints, color: style.color, lineWidth: style.lineWidth)])
    }

    private func makeInkAnnotation(
        page: PDFPage,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) -> PDFAnnotation {
        // Ink paths use annotation-local coordinates; tight bounds avoid whole-page redraws.
        let inkBounds = boundingRect(for: points).insetBy(dx: -lineWidth / 2 - 1, dy: -lineWidth / 2 - 1)
        let annotation = PDFAnnotation(
            bounds: inkBounds,
            forType: .ink,
            withProperties: nil
        )
        annotation.color = color

        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border

        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        if let firstPoint = points.first {
            path.move(to: CGPoint(x: firstPoint.x - inkBounds.minX, y: firstPoint.y - inkBounds.minY))

            for point in points.dropFirst() {
                path.line(to: CGPoint(x: point.x - inkBounds.minX, y: point.y - inkBounds.minY))
            }
            if points.count == 1 { path.line(to: CGPoint(x: firstPoint.x - inkBounds.minX + 0.01, y: firstPoint.y - inkBounds.minY)) }
        }

        annotation.add(path)
        PaperInkMetadata.write(serializedInkStroke(points: points, lineWidth: lineWidth), to: annotation)
        return annotation
    }

    private func makeHighlighterUnderlineAnnotation(
        page: PDFPage,
        bounds: CGRect,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) -> PDFAnnotation {
        let underlineRect = CGRect(
            x: bounds.minX,
            y: bounds.midY - lineWidth / 2,
            width: bounds.width,
            height: lineWidth
        )
        let annotation = PDFAnnotation(
            bounds: underlineRect,
            forType: .highlight,
            withProperties: nil
        )
        annotation.color = color
        annotation.quadrilateralPoints = [
            CGPoint(x: 0, y: underlineRect.height),
            CGPoint(x: underlineRect.width, y: underlineRect.height),
            .zero,
            CGPoint(x: underlineRect.width, y: 0)
        ].map { NSValue(point: $0) }
        PaperInkMetadata.write(serializedInkStroke(points: points, lineWidth: lineWidth), to: annotation)
        return annotation
    }

    func rebuildTrackedInkStrokes() {
        if let document { PaperImageAnnotation.restoreAnnotations(in: document) }
        trackedInkStrokes = [:]

        guard let document = document else {
            return
        }

        PaperTextAnnotation.restoreAnnotations(in: document)

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else {
                continue
            }

            for annotation in page.annotations {
                guard let stroke = trackedInkStroke(from: annotation, page: page) else {
                    continue
                }
                if annotation.type == "Square", isHighlighterUnderlineStroke(stroke) {
                    let replacement = makeHighlighterUnderlineAnnotation(
                        page: page, bounds: annotation.bounds, points: stroke.points,
                        color: stroke.color, lineWidth: stroke.lineWidth
                    )
                    PaperInkMetadata.write(PaperInkMetadata.read(from: annotation), to: replacement)
                    PaperInkMetadata.removeLegacyNote(from: annotation)
                    replacement.shouldDisplay = annotation.shouldDisplay
                    replacement.shouldPrint = annotation.shouldPrint
                    page.removeAnnotation(annotation)
                    page.addAnnotation(replacement)
                    trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                        page: page, annotation: replacement, points: stroke.points,
                        color: stroke.color, lineWidth: stroke.lineWidth
                    )
                } else {
                    PaperInkMetadata.removeLegacyNote(from: annotation)
                    trackedInkStrokes[ObjectIdentifier(annotation)] = stroke
                }
            }
        }
        annotationOverlay().synchronizeAnnotations()
    }

    private func trackedInkStroke(from annotation: PDFAnnotation, page: PDFPage) -> TrackedInkStroke? {
        guard let parsed = parseSerializedInkStroke(PaperInkMetadata.read(from: annotation)) else {
            return nil
        }

        return TrackedInkStroke(
            page: page,
            annotation: annotation,
            points: parsed.points,
            color: annotation.interiorColor ?? annotation.color,
            lineWidth: parsed.lineWidth
        )
    }

    private func isHighlighterUnderlineStroke(_ stroke: TrackedInkStroke) -> Bool {
        let isHighlight = stroke.annotation.type == "Highlight"
        let isLegacyRectangle = stroke.annotation.type == "Square" && stroke.annotation.interiorColor != nil && stroke.annotation.border?.lineWidth == 0
        guard isHighlight || isLegacyRectangle,
              stroke.points.count >= 2 else {
            return false
        }

        let bounds = stroke.annotation.bounds
        return abs(bounds.height - stroke.lineWidth) <= max(1, stroke.lineWidth * 0.12)
    }

    private func makeHighlighterUnderlineSegmentAnnotation(
        page: PDFPage,
        sourceStroke: TrackedInkStroke,
        points: [CGPoint]
    ) -> PDFAnnotation {
        let segmentBounds = boundingRect(for: points)
        let sourceBounds = sourceStroke.annotation.bounds
        let rect = CGRect(
            x: segmentBounds.minX,
            y: sourceBounds.midY - sourceStroke.lineWidth / 2,
            width: max(segmentBounds.width, 0.01),
            height: sourceStroke.lineWidth
        )
        let segmentPoints = [
            CGPoint(x: rect.minX, y: sourceBounds.midY),
            CGPoint(x: rect.maxX, y: sourceBounds.midY)
        ]

        return makeHighlighterUnderlineAnnotation(
            page: page,
            bounds: rect,
            points: segmentPoints,
            color: sourceStroke.color,
            lineWidth: sourceStroke.lineWidth
        )
    }

    private func serializedInkStroke(points: [CGPoint], lineWidth: CGFloat, annotationID: String? = nil) -> String {
        let pointsString = points
            .map { "\($0.x),\($0.y)" }
            .joined(separator: ";")

        if let annotationID {
            return "SimplePDFReaderInk|\(lineWidth)|\(annotationID)|\(pointsString)"
        }

        return "SimplePDFReaderInk|\(lineWidth)|\(pointsString)"
    }

    private func parseSerializedInkStroke(_ contents: String) -> (lineWidth: CGFloat, annotationID: String?, points: [CGPoint])? {
        let parts = contents.split(separator: "|", omittingEmptySubsequences: false)

        guard (parts.count == 3 || parts.count == 4),
              parts[0] == "SimplePDFReaderInk",
              let lineWidth = Double(parts[1]) else {
            return nil
        }

        let annotationID = parts.count == 4 ? String(parts[2]) : nil
        let pointsPart = parts.count == 4 ? parts[3] : parts[2]
        let points = pointsPart.split(separator: ";").compactMap { pair -> CGPoint? in
            let coordinates = pair.split(separator: ",")

            guard coordinates.count == 2,
                  let x = Double(coordinates[0]),
                  let y = Double(coordinates[1]) else {
                return nil
            }

            return CGPoint(x: x, y: y)
        }

        guard !points.isEmpty else {
            return nil
        }

        return (CGFloat(lineWidth), annotationID?.isEmpty == true ? nil : annotationID, points)
    }

    private func annotationID(for annotation: PDFAnnotation) -> String? {
        parseSerializedInkStroke(PaperInkMetadata.read(from: annotation))?.annotationID
    }

    private func annotation(withID annotationID: String, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first { annotation in
            self.annotationID(for: annotation) == annotationID
        }
    }

    private func eraseInkStrokes(with event: NSEvent) {
        guard let eraserLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        let erasedText = eraseTextBoxes(on: eraserLocation.page, at: eraserLocation.point)
        let erasedInk: Bool

        switch eraserStyle.mode {
        case .wholeStroke:
            erasedInk = eraseWholeInkStrokes(on: eraserLocation.page, at: eraserLocation.point)

        case .partial:
            erasedInk = erasePartialInkStrokes(on: eraserLocation.page, at: eraserLocation.point)
        }
        if erasedText || erasedInk { refreshAnnotationDisplay(on: eraserLocation.page) }
    }

    private func eraseWholeInkStrokes(on page: PDFPage, at point: CGPoint) -> Bool {
        let matchingStrokes = trackedInkStrokes.values.filter { stroke in
            stroke.page === page && strokeIntersectsEraser(stroke, at: point)
        }

        guard !matchingStrokes.isEmpty else {
            return false
        }

        recordEraserUndo(removedStrokes: matchingStrokes, addedStrokes: [])

        for stroke in matchingStrokes {
            page.removeAnnotation(stroke.annotation)
            trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
        }

        onDocumentModified?()
        return true
    }

    private func erasePartialInkStrokes(on page: PDFPage, at point: CGPoint) -> Bool {
        let matchingStrokes = trackedInkStrokes.values.filter { stroke in
            stroke.page === page && strokeIntersectsEraser(stroke, at: point)
        }

        guard !matchingStrokes.isEmpty else {
            return false
        }

        for stroke in matchingStrokes {
            page.removeAnnotation(stroke.annotation)
            trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))

            let remainingSegments = remainingInkSegments(afterErasing: stroke, at: point)
            var addedStrokes: [TrackedInkStroke] = []

            for segment in remainingSegments where segment.count >= 2 {
                let annotation = isHighlighterUnderlineStroke(stroke)
                    ? makeHighlighterUnderlineSegmentAnnotation(
                        page: page,
                        sourceStroke: stroke,
                        points: segment
                    )
                    : makeInkAnnotation(
                        page: page,
                        points: segment,
                        color: stroke.color,
                        lineWidth: stroke.lineWidth
                    )
                page.addAnnotation(annotation)
                let addedStroke = TrackedInkStroke(
                    page: page,
                    annotation: annotation,
                    points: segment,
                    color: stroke.color,
                    lineWidth: stroke.lineWidth
                )
                trackedInkStrokes[ObjectIdentifier(annotation)] = addedStroke
                addedStrokes.append(addedStroke)
            }

            recordEraserUndo(
                removedStrokes: [stroke],
                addedStrokes: addedStrokes
            )
        }

        onDocumentModified?()
        return true
    }

    private func eraseTextBoxes(on page: PDFPage, at point: CGPoint) -> Bool {
        let matchingTextBoxes = page.annotations.compactMap { annotation -> PDFAnnotationUndoItem? in
            guard (annotation.type == "FreeText" || annotation is PaperImageAnnotation),
                  textBoxIntersectsEraser(annotation, at: point) else {
                return nil
            }

            return PDFAnnotationUndoItem(page: page, annotation: annotation)
        }

        guard !matchingTextBoxes.isEmpty else {
            return false
        }

        recordEraserUndo(removedAnnotations: matchingTextBoxes)

        for item in matchingTextBoxes {
            page.removeAnnotation(item.annotation)
        }

        onDocumentModified?()
        return true
    }

    private func textBoxIntersectsEraser(_ annotation: PDFAnnotation, at point: CGPoint) -> Bool {
        annotation.bounds.insetBy(
            dx: -eraserEffectiveDiameter / 2,
            dy: -eraserEffectiveDiameter / 2
        ).contains(point)
    }

    private func beginEraserUndoGroup() {
        activeEraserUndoGroup = EraserUndoGroup()
    }

    private func finishEraserUndoGroup() {
        guard let group = activeEraserUndoGroup else {
            return
        }

        activeEraserUndoGroup = nil

        guard !group.removedStrokes.isEmpty || !group.addedStrokes.isEmpty || !group.removedAnnotations.isEmpty else {
            return
        }

        annotationUndoStack.append(.erasedAnnotations(
            removedStrokes: group.removedStrokes,
            addedStrokes: group.addedStrokes,
            removedAnnotations: group.removedAnnotations
        ))
    }

    private func recordEraserUndo(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke]) {
        if activeEraserUndoGroup == nil {
            beginEraserUndoGroup()
        }

        activeEraserUndoGroup?.record(removedStrokes: removedStrokes, addedStrokes: addedStrokes)
    }

    private func recordEraserUndo(removedAnnotations: [PDFAnnotationUndoItem]) {
        if activeEraserUndoGroup == nil {
            beginEraserUndoGroup()
        }

        activeEraserUndoGroup?.record(removedAnnotations: removedAnnotations)
    }

    private func strokeIntersectsEraser(_ stroke: TrackedInkStroke, at point: CGPoint) -> Bool {
        let hitRadius = eraserHitRadius(for: stroke)
        guard stroke.annotation.bounds.insetBy(dx: -hitRadius, dy: -hitRadius).contains(point) else { return false }
        guard stroke.points.count >= 2 else {
            return stroke.points.contains { distance(from: $0, to: point) <= eraserHitRadius(for: stroke) }
        }

        for index in 0..<(stroke.points.count - 1) {
            if distance(from: point, toSegmentStart: stroke.points[index], end: stroke.points[index + 1]) <= hitRadius {
                return true
            }
        }

        return false
    }

    private func remainingInkSegments(afterErasing stroke: TrackedInkStroke, at point: CGPoint) -> [[CGPoint]] {
        let hitRadius = eraserHitRadius(for: stroke)

        guard stroke.points.count >= 2 else {
            return []
        }

        var segments: [[CGPoint]] = []
        var currentSegment: [CGPoint] = [stroke.points[0]]

        for index in 0..<(stroke.points.count - 1) {
            let start = stroke.points[index]
            let end = stroke.points[index + 1]
            let keptPieces = keptPiecesForSegment(
                start: start,
                end: end,
                eraserPoint: point,
                hitRadius: hitRadius
            )

            if keptPieces.isEmpty {
                if currentSegment.count >= 2 {
                    segments.append(currentSegment)
                }
                currentSegment = []
                continue
            }

            for piece in keptPieces {
                if currentSegment.isEmpty {
                    currentSegment = [piece.start, piece.end]
                } else if distance(from: currentSegment.last ?? piece.start, to: piece.start) <= 0.01 {
                    currentSegment.append(piece.end)
                } else {
                    if currentSegment.count >= 2 {
                        segments.append(currentSegment)
                    }
                    currentSegment = [piece.start, piece.end]
                }
            }
        }

        if currentSegment.count >= 2 {
            segments.append(currentSegment)
        }

        return segments
    }

    private func keptPiecesForSegment(
        start: CGPoint,
        end: CGPoint,
        eraserPoint: CGPoint,
        hitRadius: CGFloat
    ) -> [(start: CGPoint, end: CGPoint)] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy

        guard lengthSquared > 0 else {
            return distance(from: start, to: eraserPoint) <= hitRadius ? [] : [(start: start, end: end)]
        }

        let fx = start.x - eraserPoint.x
        let fy = start.y - eraserPoint.y
        let a = lengthSquared
        let b = 2 * (fx * dx + fy * dy)
        let c = fx * fx + fy * fy - hitRadius * hitRadius
        let discriminant = b * b - 4 * a * c
        let startInside = distance(from: start, to: eraserPoint) <= hitRadius
        let endInside = distance(from: end, to: eraserPoint) <= hitRadius

        guard discriminant >= 0 else {
            return startInside || endInside ? [] : [(start: start, end: end)]
        }

        let sqrtDiscriminant = sqrt(discriminant)
        let intersections = [
            (-b - sqrtDiscriminant) / (2 * a),
            (-b + sqrtDiscriminant) / (2 * a)
        ]
        .filter { $0 > 0 && $0 < 1 }
        .sorted()

        if intersections.isEmpty {
            return startInside || endInside ? [] : [(start: start, end: end)]
        }

        func point(at t: CGFloat) -> CGPoint {
            CGPoint(x: start.x + dx * t, y: start.y + dy * t)
        }

        if intersections.count == 1 {
            let splitPoint = point(at: intersections[0])

            if startInside {
                return [(start: splitPoint, end: end)]
            }

            return [(start: start, end: splitPoint)]
        }

        let firstPoint = point(at: intersections[0])
        let secondPoint = point(at: intersections[1])

        return [
            (start: start, end: firstPoint),
            (start: secondPoint, end: end)
        ]
    }

    private func eraserHitRadius(for stroke: TrackedInkStroke) -> CGFloat {
        eraserEffectiveDiameter / 2 + min(stroke.lineWidth * 0.15, 0.25)
    }

    private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func distance(from point: CGPoint, toSegmentStart start: CGPoint, end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy

        guard lengthSquared > 0 else {
            return distance(from: point, to: start)
        }

        let projection = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
        let clampedProjection = min(max(projection, 0), 1)
        let nearest = CGPoint(
            x: start.x + clampedProjection * dx,
            y: start.y + clampedProjection * dy
        )

        return distance(from: point, to: nearest)
    }

    private func schedulePenStraightening() {
        cancelPenStraightening()

        let timer = Timer(
            timeInterval: straightenPenDelay,
            repeats: false
        ) { [weak self] _ in
            self?.straightenActivePenPath()
        }
        RunLoop.main.add(timer, forMode: .common)
        straightenPenTimer = timer
    }

    private func schedulePenShapeStandardization() {
        cancelPenStraightening()

        let timer = Timer(
            timeInterval: geometricShapeDelay,
            repeats: false
        ) { [weak self] _ in
            self?.straightenPenTimer = nil
            self?.standardizeActivePenShapeIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        straightenPenTimer = timer
    }

    private func scheduleActivePenPauseAction() {
        switch activeDrawingMode {
        case .freehand:
            schedulePenStraightening()

        case .geometricShape:
            schedulePenShapeStandardization()

        case .textUnderline, .laserPointer:
            cancelPenStraightening()
        }
    }

    private func cancelPenStraightening() {
        straightenPenTimer?.invalidate()
        straightenPenTimer = nil
    }

    private func straightenActivePenPath() {
        straightenPenTimer = nil

        guard activeDrawingMode == .freehand,
              !hasStraightenedActivePenPath,
              activePenPoints.count >= 2,
              let firstPoint = activePenPoints.first,
              let lastPoint = activePenPoints.last else {
            return
        }

        activePenPoints = [firstPoint, lastPoint]
        hasStraightenedActivePenPath = true
        refreshActivePenPreview()
    }

    private func undoLastAnnotation() {
        if lastDrawingEvent != nil { ignoresDrawingUntilMouseUp = true }
        drawingOverlay?.discardActive()
        if let page = activeUnderlineDrag?.page {
            cancelUnderlineDrawing()
            refreshAnnotationDisplay(on: page)
            return
        }
        finishPenDrawing()
        if let event = lastDrawingEvent {
            if activeGeometricInteraction != nil { handleRectangleMouseUp(with: event) }
            if activeTriangleInteraction != nil { handleTriangleMouseUp(with: event) }
            if activeEllipseInteraction != nil { handleEllipseMouseUp(with: event) }
            if activeArrowInteraction != nil { handleArrowMouseUp(with: event) }
        }
        finishEraserUndoGroup()
        guard let action = annotationUndoStack.popLast() else {
            return
        }

        switch action {
        case .addedAnnotations(let items):
            for item in items {
                let targetAnnotation = item.annotationID.flatMap {
                    self.annotation(withID: $0, on: item.page)
                } ?? item.annotation

                if let activeGeometricRectangle,
                   (targetAnnotation === activeGeometricRectangle.annotation || item.annotationID == activeGeometricRectangle.annotationID) {
                    finishActiveGeometricRectangleEditing()
                }

                if let activeGeometricTriangle,
                   (targetAnnotation === activeGeometricTriangle.annotation || item.annotationID == activeGeometricTriangle.annotationID) {
                    finishActiveGeometricTriangleEditing()
                }

                if let activeGeometricEllipse,
                   (targetAnnotation === activeGeometricEllipse.annotation || item.annotationID == activeGeometricEllipse.annotationID) {
                    finishActiveGeometricEllipseEditing()
                }

                if let activeGeometricArrow,
                   (targetAnnotation === activeGeometricArrow.annotation || item.annotationID == activeGeometricArrow.annotationID) {
                    finishActiveGeometricArrowEditing()
                }

                item.page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))
            }

        case .changedGeometricRectangle(let page, let annotation, let oldRect, let newRect):
            let actionAnnotationID = annotationID(for: annotation)
            if var rectangle = activeGeometricRectangle,
               rectangle.page === page,
               (actionAnnotationID == rectangle.annotationID || annotation === rectangle.annotation) {
                rectangle.rect = oldRect
                activeGeometricRectangle = rectangle
                refreshGeometricRectangle()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: rectanglePoints(for: newRect)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(PaperInkMetadata.read(from: targetAnnotation))?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeRectangleAnnotation(
                    page: page,
                    rect: oldRect,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: rectanglePoints(for: oldRect),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricTriangle(let page, let annotation, let oldPoints, let newPoints):
            let actionAnnotationID = annotationID(for: annotation)
            if var triangle = activeGeometricTriangle,
               triangle.page === page,
               (actionAnnotationID == triangle.annotationID || annotation === triangle.annotation) {
                triangle.points = oldPoints
                activeGeometricTriangle = triangle
                refreshGeometricTriangle()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: closedPoints(newPoints)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(PaperInkMetadata.read(from: targetAnnotation))?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeTriangleAnnotation(
                    page: page,
                    points: oldPoints,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: closedPoints(oldPoints),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricEllipse(let page, let annotation, let oldGeometry, let newGeometry):
            let actionAnnotationID = annotationID(for: annotation)
            if var ellipse = activeGeometricEllipse,
               ellipse.page === page,
               (actionAnnotationID == ellipse.annotationID || annotation === ellipse.annotation) {
                ellipse.geometry = oldGeometry
                activeGeometricEllipse = ellipse
                refreshGeometricEllipse()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: ellipsePoints(for: newGeometry)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(PaperInkMetadata.read(from: targetAnnotation))?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeEllipseAnnotation(
                    page: page,
                    geometry: oldGeometry,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: ellipsePoints(for: oldGeometry),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricArrow(let page, let annotation, let oldPoints, let newPoints):
            let actionAnnotationID = annotationID(for: annotation)
            if var arrow = activeGeometricArrow,
               arrow.page === page,
               (actionAnnotationID == arrow.annotationID || annotation === arrow.annotation) {
                arrow.points = oldPoints
                activeGeometricArrow = arrow
                refreshGeometricArrow()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: arrowPathPoints(
                        for: newPoints,
                        lineWidth: parseSerializedInkStroke(PaperInkMetadata.read(from: annotation))?.lineWidth ?? annotation.border?.lineWidth ?? penStyle.lineWidth
                    )
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(PaperInkMetadata.read(from: targetAnnotation))?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeArrowAnnotation(
                    page: page,
                    points: oldPoints,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: arrowPathPoints(for: oldPoints, lineWidth: lineWidth),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedTextAnnotation(let page, let annotation, let previous):
            page.removeAnnotation(annotation)
            annotation.restore(previous)
            page.addAnnotation(annotation)

        case .changedAnnotationBounds(_, let annotation, let previousBounds):
            annotation.bounds = previousBounds

        case .erasedStrokes(removedStrokes: let removedStrokes, addedStrokes: let addedStrokes):
            for stroke in addedStrokes {
                stroke.page.removeAnnotation(stroke.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
            }

            for stroke in removedStrokes {
                stroke.page.addAnnotation(stroke.annotation)
                trackedInkStrokes[ObjectIdentifier(stroke.annotation)] = stroke
            }

        case .erasedAnnotations(let removedStrokes, let addedStrokes, let removedAnnotations):
            for stroke in addedStrokes {
                stroke.page.removeAnnotation(stroke.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
            }

            for stroke in removedStrokes {
                stroke.page.addAnnotation(stroke.annotation)
                trackedInkStrokes[ObjectIdentifier(stroke.annotation)] = stroke
            }

            for item in removedAnnotations {
                let alreadyOnPage = item.page.annotations.contains { $0 === item.annotation }
                if !alreadyOnPage {
                    item.page.addAnnotation(item.annotation)
                }
            }

        }

        onDocumentModified?()
        refreshVisibleAnnotationDisplay()
    }

    private func drawingLocation(for event: NSEvent) -> (page: PDFPage, point: CGPoint)? {
        let viewPoint = convert(event.locationInWindow, from: nil)

        guard let page = page(for: viewPoint, nearest: true) else {
            return nil
        }

        return (page, convert(viewPoint, to: page))
    }

    private var internalScrollView: NSScrollView? {
        findScrollView(in: self)
    }

    private func isOverScroller(_ event: NSEvent) -> Bool {
        isOverScroller(at: event.locationInWindow)
    }

    private func isOverScroller(at windowPoint: CGPoint) -> Bool {
        guard let scrollView = internalScrollView else {
            return false
        }

        let scrollers = [
            scrollView.horizontalScroller,
            scrollView.verticalScroller
        ].compactMap { $0 }

        return scrollers.contains { scroller in
            guard !scroller.isHidden else {
                return false
            }

            let pointInScroller = scroller.convert(windowPoint, from: nil)
            return scroller.bounds.contains(pointInScroller)
        }
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }

        for subview in view.subviews {
            if let scrollView = findScrollView(in: subview) {
                return scrollView
            }
        }

        return nil
    }

    private func isOverToolOptions(_ point: CGPoint) -> Bool {
        guard let content = window?.contentView else { return false }
        return TextAnnotationFormattingRegionView.contains(point, in: content)
    }

    private var annotationCursor: NSCursor? {
        switch selectedAnnotationTool {
        case .pen, .highlighter:
            return isLaserPointer ? LaserPointerStyle.cursor : makePenCursor()
        case .eraser:
            return makeEraserCursor()
        case .textBox:
            return makeTextBoxCursor()
        case .areaSnapshot:
            return .crosshair
        default:
            return nil
        }
    }

    private func updateAnnotationCursor(at point: CGPoint? = nil) {
        guard let window, !keepArrowOutsidePDF(at: point ?? window.mouseLocationOutsideOfEventStream) else { return }
        annotationCursor?.set()
    }

    /// Cursor rects cannot follow floating controls dynamically; use the same page
    /// hit checks for cursor events and the laser gesture.
    func annotationPagePoint(at windowPoint: CGPoint) -> CGPoint? {
        let point = convert(windowPoint, from: nil)
        guard visiblePDFViewport.contains(point), visibleRect.contains(point),
              page(for: point, nearest: false) != nil, !isOverScroller(at: windowPoint) else { return nil }
        if let content = window?.contentView, TextAnnotationFormattingRegionView.contains(windowPoint, in: content) { return nil }
        return point
    }

    /// PDFKit also reports mouse movement outside this view, where the tool's cursor must not appear.
    private func isPointerOverReader(at point: CGPoint) -> Bool {
        guard let window, window.isKeyWindow, let content = window.contentView,
              // Views do not clip by default, so visibleRect can reach past the bounds.
              bounds.intersection(visibleRect).contains(convert(point, from: nil)) else { return false }
        let top = NSWindow.windowNumber(at: window.convertPoint(toScreen: point), belowWindowWithWindowNumber: 0)
        guard top == 0 || top == window.windowNumber else { return false }
        guard let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point) else { return false }
        return hit === self || hit.isDescendant(of: self)
    }

    @objc private func readerDidLoseFocus() {
        // No mouseExited arrives when the window loses focus with the pointer still over it.
        guard isAnnotationDrawingTool || [.eraser, .textBox, .areaSnapshot].contains(selectedAnnotationTool) else { return }
        NSCursor.arrow.set()
    }

    /// Whether the tool's cursor must not show at this point.
    private func keepArrowOutsidePDF(at point: CGPoint) -> Bool {
        guard selectedAnnotationTool != .browse else { return false }
        let isOverReader = isPointerOverReader(at: point)
        guard !isOverReader || annotationPagePoint(at: point) == nil else { return false }
        // Other controls, and other windows, choose their own cursor.
        guard isOverReader || isOverToolOptions(point) else { return true }
        NSCursor.arrow.set()
        return true
    }

    private func laserPoint(at windowPoint: CGPoint) -> CGPoint? {
        guard let point = annotationPagePoint(at: windowPoint) else { return nil }
        return laserPointer.map { $0.convert(point, from: self) } ?? point
    }

    private func laserOverlay() -> LaserPointerOverlay {
        if let laserPointer { return laserPointer }
        let overlay = LaserPointerOverlay(frame: bounds)
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay, positioned: .above, relativeTo: nil)
        laserPointer = overlay
        return overlay
    }

    private func regionSelectionController() -> PDFRegionSelectionController {
        if let regionSelection { return regionSelection }
        let controller = PDFRegionSelectionController(pdfView: self)
        controller.onAction = { [weak self] action, region in
            guard let self else { return }
            if action == .copy || action == .favorite {
                guard let snapshot = PDFRegionSnapshot.capture(region, in: self) else { NSSound.beep(); return }
                if action == .copy { snapshot.copy(to: self.regionCopyPasteboard) }
                else if let capture = self.onRegionFavoriteCaptured {
                    let point = self.window.map { self.convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) }
                        ?? self.convert(region.bounds.origin, from: region.page)
                    let capturedDocument = self.document
                    capture(snapshot, region) { [weak self, weak capturedDocument] in
                        guard let self, let capturedDocument, self.document === capturedDocument else { return }
                        let notice = self.favoriteNotice ?? PDFRegionFavoriteNotice()
                        self.favoriteNotice = notice
                        notice.show(in: self, near: point)
                    }
                }
            }
            self.onRegionSelectionAction?(action, region)
        }
        regionSelection = controller
        return controller
    }

    private func updateRegionSelectionCursor(with event: NSEvent) {
        guard isPointerOverReader(at: event.locationInWindow) else { return }
        guard let point = annotationPagePoint(at: event.locationInWindow) else { NSCursor.arrow.set(); return }
        (regionSelection?.cursor(at: point) ?? .crosshair).set()
    }

    @discardableResult private func updateFinalizedTextCursor(with event: NSEvent) -> Bool {
        guard !isLaserPointer, textAnnotations.isMoving || isPointerOverReader(at: event.locationInWindow) else { return false }
        let point = convert(event.locationInWindow, from: nil)
        if let cursor = imageInteraction.cursor(at: point) {
            cursor.set()
            return true
        }
        guard selectedAnnotationTool == .browse || selectedAnnotationTool == .textBox else { return false }
        if activeLinkPreviewDestination != nil {
            NSCursor.arrow.set()
            return true
        }
        if textAnnotations.isMoving || textAnnotations.hasFinalizedText(at: point) {
            textAnnotations.cursor(at: point, commandPressed: event.modifierFlags.contains(.command)).set()
            return true
        }
        return false
    }

    private func makePenCursor() -> NSCursor {
        let diameter: CGFloat = selectedAnnotationTool == .highlighter ? 4.8 * 1.3 : 4.8
        let size = NSSize(width: diameter, height: diameter)
        let image = NSImage(size: size)

        image.lockFocus()
        activeInkStyle.color.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()

        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }

    private func makeTextBoxCursor() -> NSCursor {
        guard let window else { return .iBeam }
        return textAnnotations.cursor(at: convert(window.mouseLocationOutsideOfEventStream, from: nil),
                                      commandPressed: NSEvent.modifierFlags.contains(.command))
    }

    private func makeEraserCursor() -> NSCursor {
        let diameter = max(eraserEffectiveDiameter, 6)
        let imageSize = NSSize(width: diameter + 4, height: diameter + 4)
        let image = NSImage(size: imageSize)

        image.lockFocus()
        NSColor.black.setStroke()
        let path = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: diameter, height: diameter))
        path.lineWidth = 1
        path.stroke()
        image.unlockFocus()

        return NSCursor(
            image: image,
            hotSpot: NSPoint(x: imageSize.width / 2, y: imageSize.height / 2)
        )
    }

    private var eraserEffectiveDiameter: CGFloat {
        eraserStyle.diameter * 1.2
    }
}

private struct PDFAnnotationUndoItem {
    let page: PDFPage
    let annotation: PDFAnnotation
    let annotationID: String?

    init(page: PDFPage, annotation: PDFAnnotation, annotationID: String? = nil) {
        self.page = page
        self.annotation = annotation
        self.annotationID = annotationID
    }

    func moved(by handover: PDFDocumentHandover) -> Self {
        Self(page: handover.page(for: page), annotation: handover.annotation(for: annotation), annotationID: annotationID)
    }
}

private enum AnnotationUndoAction {
    case addedAnnotations([PDFAnnotationUndoItem])
    case changedGeometricRectangle(page: PDFPage, annotation: PDFAnnotation, oldRect: CGRect, newRect: CGRect)
    case changedGeometricTriangle(page: PDFPage, annotation: PDFAnnotation, oldPoints: [CGPoint], newPoints: [CGPoint])
    case changedGeometricEllipse(page: PDFPage, annotation: PDFAnnotation, oldGeometry: GeometricEllipseGeometry, newGeometry: GeometricEllipseGeometry)
    case changedGeometricArrow(page: PDFPage, annotation: PDFAnnotation, oldPoints: GeometricArrowPoints, newPoints: GeometricArrowPoints)
    case changedTextAnnotation(page: PDFPage, annotation: PaperTextAnnotation, previous: TextAnnotationSnapshot)
    case changedAnnotationBounds(page: PDFPage, annotation: PDFAnnotation, previousBounds: CGRect)
    case erasedStrokes(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke])
    case erasedAnnotations(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke], removedAnnotations: [PDFAnnotationUndoItem])

    func moved(by handover: PDFDocumentHandover) -> Self {
        func move(_ page: PDFPage) -> PDFPage { handover.page(for: page) }
        func move(_ strokes: [TrackedInkStroke]) -> [TrackedInkStroke] { strokes.map { $0.moved(by: handover) } }
        func move(_ items: [PDFAnnotationUndoItem]) -> [PDFAnnotationUndoItem] { items.map { $0.moved(by: handover) } }
        switch self {
        case .addedAnnotations(let items):
            return .addedAnnotations(move(items))
        case .changedGeometricRectangle(let page, let annotation, let old, let new):
            return .changedGeometricRectangle(page: move(page), annotation: handover.annotation(for: annotation), oldRect: old, newRect: new)
        case .changedGeometricTriangle(let page, let annotation, let old, let new):
            return .changedGeometricTriangle(page: move(page), annotation: handover.annotation(for: annotation), oldPoints: old, newPoints: new)
        case .changedGeometricEllipse(let page, let annotation, let old, let new):
            return .changedGeometricEllipse(page: move(page), annotation: handover.annotation(for: annotation), oldGeometry: old, newGeometry: new)
        case .changedGeometricArrow(let page, let annotation, let old, let new):
            return .changedGeometricArrow(page: move(page), annotation: handover.annotation(for: annotation), oldPoints: old, newPoints: new)
        case .changedTextAnnotation(let page, let annotation, let previous):
            return .changedTextAnnotation(page: move(page), annotation: handover.annotation(for: annotation), previous: previous)
        case .changedAnnotationBounds(let page, let annotation, let previous):
            return .changedAnnotationBounds(page: move(page), annotation: handover.annotation(for: annotation), previousBounds: previous)
        case .erasedStrokes(let removed, let added):
            return .erasedStrokes(removedStrokes: move(removed), addedStrokes: move(added))
        case .erasedAnnotations(let removed, let added, let annotations):
            return .erasedAnnotations(removedStrokes: move(removed), addedStrokes: move(added), removedAnnotations: move(annotations))
        }
    }
}

private enum GeometricRectangleCorner {
    case topLeft
    case topRight
    case bottomRight
    case bottomLeft
}

private enum GeometricRectangleInteraction {
    case drawing(startPoint: CGPoint)
    case resizing(corner: GeometricRectangleCorner, originalRect: CGRect)
    case moving(startPoint: CGPoint, originalRect: CGRect)
}

private enum GeometricTriangleInteraction {
    case drawing(center: CGPoint)
    case resizing(vertexIndex: Int, originalPoints: [CGPoint])
    case moving(startPoint: CGPoint, originalPoints: [CGPoint])
}

private enum GeometricEllipseHandle {
    case left
    case right
    case top
    case bottom
}

private enum GeometricEllipseInteraction {
    case drawing(center: CGPoint)
    case resizing(handle: GeometricEllipseHandle, originalEllipse: GeometricEllipseGeometry)
    case moving(startPoint: CGPoint, originalEllipse: GeometricEllipseGeometry)
}

private struct GeometricEllipseGeometry: Equatable {
    var center: CGPoint
    var radiusX: CGFloat
    var radiusY: CGFloat
}

private enum GeometricArrowEndpoint {
    case start
    case end
}

private enum GeometricArrowInteraction {
    case drawing(startPoint: CGPoint)
    case resizing(endpoint: GeometricArrowEndpoint, originalPoints: GeometricArrowPoints)
    case moving(startPoint: CGPoint, originalPoints: GeometricArrowPoints)
}

private struct GeometricArrowPoints: Equatable {
    var start: CGPoint
    var end: CGPoint
}

private struct EditableGeometricRectangle {
    let page: PDFPage
    var annotation: PDFAnnotation
    var rect: CGRect
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
}

private struct EditableGeometricTriangle {
    let page: PDFPage
    var annotation: PDFAnnotation
    var points: [CGPoint]
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
}

private struct EditableGeometricEllipse {
    let page: PDFPage
    var annotation: PDFAnnotation
    var geometry: GeometricEllipseGeometry
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
}

private struct EditableGeometricArrow {
    let page: PDFPage
    var annotation: PDFAnnotation
    var points: GeometricArrowPoints
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
}



private final class EraserUndoGroup {
    private(set) var removedStrokes: [TrackedInkStroke] = []
    private(set) var addedStrokes: [TrackedInkStroke] = []
    private(set) var removedAnnotations: [PDFAnnotationUndoItem] = []

    func record(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke]) {
        for stroke in removedStrokes {
            let strokeID = ObjectIdentifier(stroke.annotation)

            if let addedIndex = self.addedStrokes.firstIndex(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.addedStrokes.remove(at: addedIndex)
            } else if !self.removedStrokes.contains(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.removedStrokes.append(stroke)
            }
        }

        for stroke in addedStrokes {
            let strokeID = ObjectIdentifier(stroke.annotation)

            if !self.addedStrokes.contains(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.addedStrokes.append(stroke)
            }
        }
    }

    func record(removedAnnotations: [PDFAnnotationUndoItem]) {
        for item in removedAnnotations {
            let annotationID = ObjectIdentifier(item.annotation)

            if !self.removedAnnotations.contains(where: { ObjectIdentifier($0.annotation) == annotationID }) {
                self.removedAnnotations.append(item)
            }
        }
    }
}

private struct TrackedInkStroke {
    let page: PDFPage
    let annotation: PDFAnnotation
    let points: [CGPoint]
    let color: NSColor
    let lineWidth: CGFloat

    func moved(by handover: PDFDocumentHandover) -> Self {
        Self(page: handover.page(for: page), annotation: handover.annotation(for: annotation), points: points, color: color, lineWidth: lineWidth)
    }
}

struct ZoomCommand {
    let action: ZoomAction
    let id: Int
}

enum ZoomAction {
    case none
    case zoomIn
    case zoomOut
    case fitWidth
}

struct PageCommand {
    let action: PageAction
    let pageNumber: Int
    let recordsHistory: Bool
    let id: Int
}

enum PageAction {
    case none
    case goToPage
    case restore(PDFReadingPosition)
}

struct SearchNavigationCommand {
    let selection: PDFSelection?
    let id: Int
}
