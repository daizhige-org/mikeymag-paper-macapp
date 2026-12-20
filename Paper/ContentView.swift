//
//  ContentView.swift
//  Paper
//

import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import AppKit

private enum PendingPDFCloseAction: Equatable {
    case closePDFTab(String)
    case replaceOldestTabForNewPDF
    case quitApp
}

private struct OpenPDFTab: Identifiable {
    var id: String
    var url: URL
    var document: PDFDocument
    var access: PDFFileAccess? = nil
    var realtime: RtexPreviewSession? = nil
    var livePreview: PDFLivePreview? = nil
    var sessionBookmark: Data? = nil
    var currentPageNumber: Int
    var totalPageCount: Int
    var pageHistory: [PDFReadingPosition]
    var hasUnsavedChanges: Bool
    var favorites: [PDFPageFavorite]

    /// The reader shows a PDF made from this file. Never write that PDF back over the DjVu file.
    var isDjVu: Bool { realtime == nil && DjVuDocument.matches(url) }
    /// Set until `document` is the complete book. Such a document must not be saved.
    var conversion: DjVuTabConversion? = nil
}

/// The unfinished part of a DjVu tab.
private struct DjVuTabConversion {
    let book: DjVuConversion
    /// What the tab shows now.
    var shown: DjVuConversion.Version
    /// The complete book, waiting for a moment when the reader is not drawing, typing or scrolling.
    var final: DjVuConversion.Version?
    var hasFailed = false
}

/// A DjVu file whose first pages are not ready yet.
private struct PendingDjVu: Identifiable {
    let id: String
    let url: URL
    var access: PDFFileAccess
    var savedPage: Int?
    var bookmark: Data?
    /// Show the tab when it is ready. Off for background tabs restored from the last session.
    var selects: Bool
}

private struct PDFSearchMatch: Identifiable {
    let id: String
    let pageNumber: Int
    let snippet: String
    let matchedText: String
    let selection: PDFSelection
}

private struct PDFSearchPageGroup: Identifiable {
    var id: Int { pageNumber }
    let pageNumber: Int
    let matches: [PDFSearchMatch]
}

private struct PDFSearchQuery: Equatable {
    let document: PDFDocument?
    let text: String
    let mode: PDFSearchMode

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.document === rhs.document && lhs.text == rhs.text && lhs.mode == rhs.mode
    }
}

private struct SearchResultRestoreCommand {
    let targetID: String?
    let id: Int
}

struct ContentView: View {
    private let readingPositionStore = ReadingPositionStore()
    private let annotationSettingsStore = AnnotationSettingsStore()
    private let pageFavoriteStore = PDFPageFavoriteStore()
    private let recentFileStore = RecentFileStore()
    private let maximumOpenPDFTabCount = 16
    @StateObject private var regionLibrary = RegionFavoriteLibrary.shared
    @State private var selectedFavoriteKind: ReaderFavoriteKind = .pages

    @State private var pdfDocument: PDFDocument?
    @State private var currentPDFURL: URL?
    @State private var currentPDFIdentifier: String?
    @State private var openPDFTabs: [OpenPDFTab] = []
    @State private var selectedPDFTabID: String?
    @State private var completedSearch: PDFSearchQuery?
    @State private var searchResults: [PDFSearchMatch] = []
    @State private var zoomCommand = ZoomCommand(action: .none, id: 0)
    @State private var pageCommand = PageCommand(
        action: .none,
        pageNumber: 0,
        recordsHistory: true,
        id: 0
    )

    @State private var currentPageNumber: Int = 0
    @State private var totalPageCount: Int = 0

    @State private var pageHistory: [PDFReadingPosition] = []
    @State private var selectedAnnotationTool: AnnotationTool = .browse
    @State private var penStyle: AnnotationStyle = .defaultPen
    @State private var penColorSlots: [NSColor] = AnnotationStyle.defaultPenColorSlots
    @State private var penLineWidths: [CGFloat] = AnnotationStyle.defaultPenLineWidths
    @State private var highlighterStyle: AnnotationStyle = .defaultHighlighter
    @State private var highlighterColorSlots: [NSColor] = AnnotationStyle.defaultHighlighterColorSlots
    @State private var highlighterLineWidths: [CGFloat] = AnnotationStyle.defaultHighlighterLineWidths
    @State private var selectedHighlighterColorIndex: Int = 0
    @State private var selectedHighlighterLineWidthIndex: Int = 0
    @State private var selectedHighlighterMode: PenMode = .freehand
    @State private var highlighterOpacity: CGFloat = 0.35
    @State private var textBoxStyle: TextBoxStyle = .defaultStyle
    @State private var textBoxColorSlots: [NSColor] = TextBoxStyle.defaultColorSlots
    @State private var selectedTextBoxColorIndex: Int = 0
    @State private var textBoxFontSize: CGFloat = TextBoxStyle.defaultStyle.fontSize
    @State private var selectedPenColorIndex: Int = 0
    @State private var selectedPenLineWidthIndex: Int = 0
    @State private var selectedPenMode: PenMode = .freehand
    @State private var selectedGeometricShape: GeometricShape = .rectangle
    @State private var eraserStyle: EraserStyle = .defaultStyle
    @State private var eraserDiameters: [CGFloat] = EraserStyle.defaultDiameters
    @State private var selectedEraserDiameterIndex: Int = 0
    @State private var suppressNextPenDrawingClick: Bool = false
    @State private var isShowingSaveConfirmation: Bool = false
    @State private var fileError: FileError?
    private struct FileError: Identifiable {
        var id: String { title + message }
        let title: String
        let message: String
        var saveAsTabID: String? = nil
    }
    @State private var pendingCloseAction: PendingPDFCloseAction?
    @State private var isSidebarVisible: Bool = false
    @State private var isShowingRenamePDFDialog: Bool = false
    @State private var renamingPDFTabID: String?
    @State private var pendingPDFName: String = ""
    @State private var pendingTabLimitNewTab: OpenPDFTab?
    @State private var pendingTabLimitOldestTabID: String?
    @State private var pendingQuitTabIDs: [String] = []
    @State private var discardedQuitTabIDs: Set<String> = []
    @State private var sidebarWidth: CGFloat = 220
    @State private var sidebarDragStartWidth: CGFloat?
    @State private var selectedSidebarMode: ReaderSidebarMode = .bookmarks
    @State private var pageFavorites: [PDFPageFavorite] = []
    @State private var sidebarEditingDismissSignal: Int = 0
    @State private var searchText: String = ""
    @State private var searchMode: PDFSearchMode = .exact
    @State private var searchDismissSignal: Int = 0
    @State private var searchNavigationCommand = SearchNavigationCommand(selection: nil, id: 0)
    @State private var searchResultScrollPositions: [String: String] = [:]
    @State private var searchResultRestoreCommand = SearchResultRestoreCommand(targetID: nil, id: 0)
    @State private var readerBackground = ReaderBackgroundSettings.load()
    @State private var presentation = PDFPresentationController()
    @State private var displaySession = PDFDisplaySession()
    @State private var realtimeBridge = RtexBridge()
    @State private var restoredSession = false
    @State private var isSavingPDF = false
    @State private var sessionBeforeQuit: ReaderSession?
    @State private var pendingDjVu: [PendingDjVu] = []
    /// Converts the rest of the books that are already open.
    @State private var djvuRestTask: Task<Void, Never>?
    /// The tab that waits for its complete book in order to be saved.
    @State private var djvuSavingTabID: String?
    @State private var djvuPercent = 0
    @State private var recentFiles = RecentFileStore().load()
    @State private var djvuTask: Task<Void, Never>?
    /// Tab order from the last session, because DjVu tabs arrive later than the others.
    @State private var restoredTabOrder: [String: Int] = [:]

    init() {
        let annotationSettings = AnnotationSettingsStore().load()
        _penStyle = State(initialValue: annotationSettings.penStyle)
        _penColorSlots = State(initialValue: annotationSettings.penColorSlots)
        _penLineWidths = State(initialValue: annotationSettings.penLineWidths)
        _highlighterStyle = State(initialValue: annotationSettings.highlighterStyle)
        _highlighterColorSlots = State(initialValue: annotationSettings.highlighterColorSlots)
        _highlighterLineWidths = State(initialValue: annotationSettings.highlighterLineWidths)
        _selectedHighlighterColorIndex = State(initialValue: annotationSettings.clampedSelectedHighlighterColorIndex)
        _selectedHighlighterLineWidthIndex = State(initialValue: annotationSettings.clampedSelectedHighlighterLineWidthIndex)
        _selectedHighlighterMode = State(initialValue: annotationSettings.highlighterMode)
        _highlighterOpacity = State(initialValue: annotationSettings.clampedHighlighterOpacity)
        _textBoxStyle = State(initialValue: annotationSettings.textBoxStyle)
        _textBoxColorSlots = State(initialValue: annotationSettings.textBoxColorSlots)
        _selectedTextBoxColorIndex = State(initialValue: annotationSettings.clampedSelectedTextBoxColorIndex)
        _textBoxFontSize = State(initialValue: annotationSettings.clampedTextBoxFontSize)
        _selectedPenColorIndex = State(initialValue: annotationSettings.clampedSelectedPenColorIndex)
        _selectedPenLineWidthIndex = State(initialValue: annotationSettings.clampedSelectedPenLineWidthIndex)
        _selectedPenMode = State(initialValue: annotationSettings.penMode)
        _selectedGeometricShape = State(initialValue: annotationSettings.selectedGeometricShape)
        _eraserStyle = State(initialValue: annotationSettings.eraserStyle)
        _eraserDiameters = State(initialValue: annotationSettings.eraserDiameters)
        _selectedEraserDiameterIndex = State(initialValue: annotationSettings.clampedSelectedEraserDiameterIndex)
    }

    private var readerLayout: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
            PDFTabBarView(
                tabs: visiblePDFTabs,
                selectedTabID: selectedPDFTabID,
                openPDF: requestOpenPDF,
                saveCurrentPDF: saveCurrentPDFFromToolbarMenu,
                saveCurrentPDFAs: saveCurrentPDFAsFromToolbarMenu,
                quitApp: requestQuitApplication,
                startPresentation: startPresentation,
                readerBackground: $readerBackground,
                selectTab: { tab in
                    switchToPDFTab(tab.id)
                },
                closeTab: { tab in
                    requestClosePDFTab(tab.id)
                },
                renameTab: { tab in
                    requestRenamePDFTab(tab.id)
                },
                revealTabInFinder: { tab in
                    revealPDFTabInFinder(tab.id)
                }
            )
            .simultaneousGesture(
                TapGesture().onEnded {
                    dismissSearchFocus()
                }
            )

            ReaderToolbarView(
                selectedAnnotationTool: $selectedAnnotationTool,
                searchText: $searchText,
                searchMode: $searchMode,
                dismissSignal: searchDismissSignal,
                dismissSearch: dismissSearchFocus,
                showsSearchField: pdfDocument != nil,
                isSidebarVisible: isSidebarVisible,
                toggleSidebar: {
                    isSidebarVisible.toggle()
                    DispatchQueue.main.async { sendZoomCommand(.fitWidth) }
                },
                zoomOut: { sendZoomCommand(.zoomOut) },
                zoomIn: { sendZoomCommand(.zoomIn) },
                fitWidth: { sendZoomCommand(.fitWidth) }
            )

            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    if isSidebarVisible {
                        ReaderSidebarView(
                            selectedMode: $selectedSidebarMode,
                            selectedFavoriteKind: $selectedFavoriteKind,
                            regionLibrary: regionLibrary,
                            documentURL: currentPDFURL,
                            bookmarks: sidebarBookmarks,
                            favorites: $pageFavorites,
                            currentPageNumber: currentPageNumber,
                            totalPageCount: totalPageCount,
                            dismissEditingSignal: sidebarEditingDismissSignal,
                            onFavoritesChanged: markFavoritesAsModified,
                            jumpToPage: { pageNumber in
                                sendPageCommand(.goToPage, pageNumber: pageNumber)
                            }
                        )
                            .frame(width: clampedSidebarWidth(for: geometry.size.width))
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    dismissSearchFocus()
                                }
                            )

                        SidebarResizeHandleView(
                            onDragStarted: {
                                sidebarDragStartWidth = clampedSidebarWidth(for: geometry.size.width)
                            },
                            onDragEnded: { translation in
                                let startWidth = sidebarDragStartWidth ?? clampedSidebarWidth(for: geometry.size.width)
                                let finalWidth = clampedSidebarWidth(
                                    startWidth + translation,
                                    totalWidth: geometry.size.width
                                )
                                sidebarWidth = finalWidth
                                sidebarDragStartWidth = nil
                                DispatchQueue.main.async {
                                    sendZoomCommand(.fitWidth)
                                }
                            }
                        )
                    }

                    VStack(spacing: 0) {
                        if let document = pdfDocument {
                            ZStack(alignment: .bottomTrailing) {
                                PDFKitView(
                                    document: document,
                                    zoomCommand: $zoomCommand,
                                    pageCommand: $pageCommand,
                                    searchNavigationCommand: $searchNavigationCommand,
                                    currentPageNumber: $currentPageNumber,
                                    totalPageCount: $totalPageCount,
                                    suppressNextPenDrawingClick: $suppressNextPenDrawingClick,
                                    selectedAnnotationTool: selectedAnnotationTool,
                                    penStyle: penStyle,
                                    highlighterStyle: highlighterStyle,
                                    penMode: selectedPenMode,
                                    highlighterMode: selectedHighlighterMode,
                                    selectedGeometricShape: selectedGeometricShape,
                                    eraserStyle: eraserStyle,
                                    textBoxStyle: textBoxStyle,
                                    onTextStyleChanged: synchronizeTextAnnotationStyle,
                                    searchSelections: searchMatches.map(\.selection),
                                    onPDFBrowseInteraction: {
                                        sidebarEditingDismissSignal += 1
                                        dismissSearchFocus()
                                    },
                                    onDocumentModified: { markPDFAsModified(document: document) },
                                    onNavigationJump: { position in
                                        pageHistory.append(position)
                                        storeCurrentPDFTabState()
                                    },
                                    onRegionFavoriteCaptured: { snapshot, selection, completion in
                                        guard let tab = openPDFTabs.first(where: { $0.document === document }) else { return }
                                        let index = document.index(for: selection.page)
                                        guard index != NSNotFound else { return }
                                        regionLibrary.add(snapshot, url: tab.url, pageNumber: index + 1, completion: completion)
                                    },
                                    readerPaperColor: readerBackground.color,
                                    readerPaperInverted: readerBackground.presets[readerBackground.selected].inverted == true,
                                    sourceURL: currentPDFURL,
                                    documentKey: currentPDFIdentifier,
                                    displaySession: displaySession,
                                    realtime: openPDFTabs.first(where: { $0.id == selectedPDFTabID })?.realtime,
                                    onReadingPositionChanged: { position in
                                        guard pdfDocument === document, let id = currentPDFIdentifier else { return }
                                        readingPositionStore.save(viewport: position, for: id)
                                    }
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .overlay(alignment: .bottomTrailing) {
                                    PageFloatingControlsView(
                                        currentPageNumber: currentPageNumber,
                                        totalPageCount: totalPageCount,
                                        jumpToPage: { pageNumber in
                                            sendPageCommand(.goToPage, pageNumber: pageNumber)
                                        }
                                    )
                                }
                                .overlay(alignment: .bottomLeading) {
                                    PageMemoryControlView(
                                        rememberedPageNumber: pageHistory.last?.pageNumber,
                                        jumpToRememberedPage: jumpToRememberedPage
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                sidebarEditingDismissSignal += 1
                                dismissSearchFocus()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isSearchResultsVisible {
                        SearchResultsSidebarView(
                            groups: searchPageGroups,
                            scrollPositionID: searchResultScrollPositionBinding,
                            restoreCommand: searchResultRestoreCommand,
                            jumpToMatch: jumpToSearchMatch
                        )
                            .frame(width: 230)
                            .id(searchScrollMemoryKey ?? "search-results")
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    dismissSearchFocus()
                                }
                            )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                AnnotationOptionsBarView(
                    selectedAnnotationTool: selectedAnnotationTool,
                    penStyle: $penStyle,
                    penColorSlots: $penColorSlots,
                    penLineWidths: $penLineWidths,
                    highlighterStyle: $highlighterStyle,
                    highlighterColorSlots: $highlighterColorSlots,
                    highlighterLineWidths: $highlighterLineWidths,
                    selectedHighlighterColorIndex: $selectedHighlighterColorIndex,
                    selectedHighlighterLineWidthIndex: $selectedHighlighterLineWidthIndex,
                    selectedHighlighterMode: $selectedHighlighterMode,
                    highlighterOpacity: $highlighterOpacity,
                    textBoxStyle: $textBoxStyle,
                    textBoxColorSlots: $textBoxColorSlots,
                    selectedTextBoxColorIndex: $selectedTextBoxColorIndex,
                    textBoxFontSize: $textBoxFontSize,
                    applyTextFormatting: { action in
                        guard let document = pdfDocument else { return }
                        NotificationCenter.default.post(name: .paperFormatTextAnnotation,
                                                        object: document, userInfo: ["action": action])
                    },
                    selectedPenColorIndex: $selectedPenColorIndex,
                    selectedPenLineWidthIndex: $selectedPenLineWidthIndex,
                    selectedPenMode: $selectedPenMode,
                    selectedGeometricShape: $selectedGeometricShape,
                    eraserStyle: $eraserStyle,
                    eraserDiameters: $eraserDiameters,
                    selectedEraserDiameterIndex: $selectedEraserDiameterIndex,
                    onSettingsChanged: saveAnnotationSettings,
                    suppressNextPDFClick: {
                        suppressNextPenDrawingClick = true
                    }
                )
                .offset(x: ReaderToolbarLayout.toolCenter(for: geometry.size.width) - geometry.size.width / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if let id = djvuSavingTabID {
                    DjVuOpeningView(title: "正在转换其余页面，完成后保存", percent: djvuPercent, cancel: { djvuSavingTabID = nil })
                        .id(id)
                } else if let item = pendingDjVu.first {
                    DjVuOpeningView(title: "正在打开 \(item.url.lastPathComponent)", percent: nil,
                                    waitingCount: pendingDjVu.count - 1, cancel: cancelCurrentDjVu)
                        .id(item.id)
                }
            }
            }
        }
        .frame(minWidth: 800, minHeight: 600)
    }

    var body: some View {
        readerLayout
        .background(ReaderWindowCloseGuard {
            // Closing the only window quits the app. Quit instead, so that the window stays if quitting is cancelled.
            requestQuitApplication()
            return false
        })
        .onChange(of: fileMenuState, initial: true) { _, state in ReaderFileMenu.shared.state = state }
        .onChange(of: currentPageNumber) { _, newPageNumber in
            saveCurrentReadingPosition(newPageNumber)
            storeCurrentPDFTabState(captureViewport: false)
        }
        .onChange(of: sessionRecord) { _, record in
            if restoredSession && sessionBeforeQuit == nil {
                record.save()
            }
        }
        .task(id: searchQuery) { @MainActor in
            let query = searchQuery
            guard let document = query.document, !query.text.isEmpty else {
                completedSearch = nil
                searchResults = []
                return
            }
            guard completedSearch != query else { return }
            try? await Task.sleep(for: .milliseconds(130))
            guard !Task.isCancelled, searchQuery == query else { return }
            let matches = await findSearchMatches(in: document, query: query)
            guard !Task.isCancelled, searchQuery == query else { return }
            searchResults = matches
            completedSearch = query
            scheduleSearchResultScrollRestoration()
        }
        .onAppear {
            restoreReaderSession()
            AppLifecycleCoordinator.shouldCancelTermination = {
                handleAppTerminationRequest()
            }
            AppLifecycleCoordinator.onOpenFiles = openExternalFiles
            ReaderFileMenu.shared.actions = fileMenuActions
            realtimeBridge.start(receive: receiveRealtimeFrame, disconnect: disconnectRealtime)
        }
        .onDisappear {
            AppLifecycleCoordinator.shouldCancelTermination = nil
            AppLifecycleCoordinator.onOpenFiles = nil
            ReaderFileMenu.shared.actions = nil
            realtimeBridge.stop()
            openPDFTabs.forEach { $0.livePreview?.stop() }
            presentation.close()
        }
        .onChange(of: readerBackground) { _, settings in settings.save() }
        .alert("是否保存修改", isPresented: $isShowingSaveConfirmation) {
            Button("保存") {
                saveAndContinuePendingClose()
            }

            Button("不保存", role: .destructive) {
                discardAndContinuePendingClose()
            }

            Button("取消", role: .cancel) {
                cancelPendingClose()
            }
        } message: {
            Text("要关闭的 PDF 有未保存的修改。")
        }
        .alert(fileError?.title ?? "", isPresented: Binding(
            get: { fileError != nil }, set: { if !$0 { fileError = nil } }
        ), presenting: fileError) { error in
            if let tabID = error.saveAsTabID {
                Button("另存为…") {
                    DispatchQueue.main.async { savePDFCopy(tabID: tabID) }
                }
                Button("继续编辑", role: .cancel) {}
            } else {
                Button("好", role: .cancel) {}
            }
        } message: { error in
            Text(error.message)
        }
        .alert("重命名", isPresented: $isShowingRenamePDFDialog) {
            TextField("PDF 名称", text: $pendingPDFName)

            Button("确定") {
                confirmRenamePDFTab()
            }

            Button("取消", role: .cancel) {
                cancelRenamePDFTab()
            }
        } message: {
            Text("输入新的 PDF 文件名称。")
        }
    }

    private func clampedSidebarWidth(for totalWidth: CGFloat) -> CGFloat {
        clampedSidebarWidth(sidebarWidth, totalWidth: totalWidth)
    }

    private func clampedSidebarWidth(_ width: CGFloat, totalWidth: CGFloat) -> CGFloat {
        let minimumWidth: CGFloat = 170
        let maximumWidth = max(minimumWidth, totalWidth * 0.25)
        return min(max(width, minimumWidth), maximumWidth)
    }

    private var fileMenuState: ReaderFileMenu.State {
        let tab = openPDFTabs.first { $0.id == selectedPDFTabID }
        return ReaderFileMenu.State(isBusy: isSavingPDF || pendingCloseAction != nil, hasTab: tab != nil,
                                    isDjVu: tab?.isDjVu == true, isLivePreview: tab?.realtime != nil,
                                    recentFiles: recentFiles)
    }

    private var fileMenuActions: ReaderFileMenu.Actions {
        ReaderFileMenu.Actions(
            open: requestOpenPDF,
            openRecent: { entry in
                finishCurrentTextAnnotationEditing()
                let url = ReaderSession.Tab(path: entry.path, page: 1, bookmark: entry.bookmark).resolve()
                openPDF(at: url, access: PDFFileAccess([url]))
            },
            clearRecent: {
                recentFiles = []
                recentFileStore.save([])
            },
            closeTabOrWindow: closeFrontTabOrWindow,
            save: saveCurrentPDFFromToolbarMenu,
            saveAs: saveCurrentPDFAsFromToolbarMenu,
            rename: { if let id = selectedPDFTabID { requestRenamePDFTab(id) } },
            revealInFinder: { if let id = selectedPDFTabID { revealPDFTabInFinder(id) } })
    }

    private func closeFrontTabOrWindow() {
        let front = NSApp.keyWindow
        if let reader = displaySession.view?.window, let front, front !== reader {
            front.performClose(nil) // for example a favorite preview
        } else if let id = selectedPDFTabID {
            requestClosePDFTab(id)
        } else {
            front?.performClose(nil)
        }
    }

    private func noteRecentFile(_ url: URL) {
        recentFiles = recentFileStore.adding(url, to: recentFiles)
    }

    private func requestOpenPDF() {
        dismissSearchFocus()
        finishCurrentTextAnnotationEditing()
        presentOpenPDFPanel()
    }

    private func saveCurrentPDFFromToolbarMenu() {
        guard !isSavingPDF, let id = selectedPDFTabID, let document = pdfDocument else { return }
        finishAnnotationEdits(for: document)
        storeCurrentPDFTabState()
        if let tab = openPDFTabs.first(where: { $0.id == id }), tab.isDjVu {
            if tab.hasUnsavedChanges { Task { await saveDjVuTabAsPDF(id) } }
            return
        }
        afterRendering(document) { _ = savePDFTabChanges(id) }
    }

    private func saveCurrentPDFAsFromToolbarMenu() {
        guard let id = selectedPDFTabID else { return }
        savePDFCopy(tabID: id)
    }

    private func savePDFCopy(tabID: String) {
        guard !isSavingPDF, let tab = openPDFTabs.first(where: { $0.id == tabID }) else { return }
        finishAnnotationEdits(for: tab.document)
        storeCurrentPDFTabState()
        if tab.isDjVu {
            Task { await saveDjVuTabAsPDF(tabID) }
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = defaultSaveAsFilename(for: tab.url)
        panel.directoryURL = tab.url.deletingLastPathComponent()

        guard panel.runModal() == .OK,
              let targetURL = panel.url else {
            return
        }

        let access = PDFFileAccess([targetURL])
        afterRendering(tab.document) {
            if targetURL.resolvingSymlinksInPath() == tab.url.resolvingSymlinksInPath() {
                _ = savePDFTabChanges(tab.id)
                return
            }
            do {
                try withExtendedLifetime(access) { try PDFDocumentStore.write(tab.document, to: targetURL) }
            } catch {
                showSaveError(error, for: targetURL)
                return
            }
            let targetIdentifier = readingPositionStore.identifier(for: targetURL)
            pageFavoriteStore.save(favorites: tab.favorites, for: targetIdentifier, maxPageCount: tab.totalPageCount)
        }
    }

    /// Saves a DjVu tab as a new PDF and moves the tab to that PDF. Returns the new tab ID, or nil if nothing was saved.
    @discardableResult
    private func saveDjVuTabAsPDF(_ tabID: String) async -> String? {
        guard !isSavingPDF, var document = openPDFTabs.first(where: { $0.id == tabID })?.document else { return nil }
        isSavingPDF = true
        defer { isSavingPDF = false }
        finishAnnotationEdits(for: document)
        await FinalTextRendering.wait(for: document)
        guard let source = openPDFTabs.first(where: { $0.id == tabID })?.url else { return nil }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.message = "DjVu 文件不能写入批注，请保存为 PDF。原文件不会改动。"
        panel.nameFieldStringValue = defaultPDFFilename(forDjVu: source)
        panel.directoryURL = source.deletingLastPathComponent()
        let response: NSApplication.ModalResponse
        if let window = displaySession.view?.window ?? NSApp.mainWindow {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = await panel.begin()
        }
        guard response == .OK, let target = panel.url else { return nil }

        let newID = readingPositionStore.identifier(for: target)
        guard !DjVuDocument.matches(target), !openPDFTabs.contains(where: {
            $0.id == newID || $0.url.resolvingSymlinksInPath() == target.resolvingSymlinksInPath()
        }) else {
            fileError = FileError(title: "无法保存 PDF", message: "\(target.lastPathComponent) 已在另一个标签中打开，请换一个名称。")
            return nil
        }
        let access = PDFFileAccess([target])
        guard let complete = await completeDjVu(tabID) else { return nil }
        document = complete
        do {
            try PDFDocumentStore.write(document, to: target)
        } catch {
            showSaveError(error, for: target)
            return nil
        }
        if selectedPDFTabID == tabID { storeCurrentPDFTabState() }
        guard let index = openPDFTabs.firstIndex(where: { $0.id == tabID }) else { return nil }

        let tab = openPDFTabs[index]
        pageFavoriteStore.save(favorites: tab.favorites, for: newID, maxPageCount: tab.totalPageCount)
        readingPositionStore.save(pageNumber: tab.currentPageNumber, for: newID, maxPageCount: tab.totalPageCount)
        if let position = readingPositionStore.viewport(for: tabID, maxPageCount: tab.totalPageCount) {
            readingPositionStore.save(viewport: position, for: newID)
        }
        regionLibrary.registerDocument(target)
        noteRecentFile(target)
        openPDFTabs[index].id = newID
        openPDFTabs[index].url = target
        openPDFTabs[index].access = access
        openPDFTabs[index].sessionBookmark = ReaderSession.Tab.bookmark(for: target)
        openPDFTabs[index].hasUnsavedChanges = false
        openPDFTabs[index].livePreview = makeLivePreview(for: target, revision: PDFFileRevision(url: target))
        if selectedPDFTabID == tabID {
            selectedPDFTabID = newID
            currentPDFIdentifier = newID
            currentPDFURL = target
        }
        if let session = sessionBeforeQuit {
            // The session was recorded before the question about saving, so it still names the DjVu file.
            sessionBeforeQuit = ReaderSession(tabs: session.tabs.map {
                $0.path == source.path
                    ? ReaderSession.Tab(path: target.path, page: $0.page, bookmark: openPDFTabs[index].sessionBookmark) : $0
            }, selectedPath: session.selectedPath == source.path ? target.path : session.selectedPath)
        }
        return newID
    }

    private func defaultPDFFilename(forDjVu url: URL) -> String {
        let pdf = url.deletingPathExtension().appendingPathExtension("pdf")
        return FileManager.default.fileExists(atPath: pdf.path) ? defaultSaveAsFilename(for: pdf) : pdf.lastPathComponent
    }

    private func defaultSaveAsFilename(for url: URL) -> String {
        let folderURL = url.deletingLastPathComponent()
        let baseName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension.isEmpty ? "pdf" : url.pathExtension
        var copyIndex = 1

        while true {
            let candidate = "\(baseName) (\(copyIndex)).\(fileExtension)"
            let candidateURL = folderURL.appendingPathComponent(candidate)

            if !FileManager.default.fileExists(atPath: candidateURL.path) {
                return candidate
            }

            copyIndex += 1
        }
    }

    private func requestQuitApplication() {
        NSApp.terminate(nil)
    }

    private func beginQuitConfirmation(for tabIDs: [String]) {
        pendingQuitTabIDs = tabIDs
        discardedQuitTabIDs.removeAll()
        promptNextPendingQuitTab()
    }

    private func promptNextPendingQuitTab() {
        guard let nextTabID = pendingQuitTabIDs.first else {
            pendingCloseAction = nil
            NSApp.terminate(nil)
            return
        }

        guard let tab = openPDFTabs.first(where: { $0.id == nextTabID }) else {
            pendingQuitTabIDs.removeFirst()
            promptNextPendingQuitTab()
            return
        }

        if selectedPDFTabID != nextTabID {
            loadPDFTab(tab)
        }

        pendingCloseAction = .quitApp
        DispatchQueue.main.async {
            isShowingSaveConfirmation = true
        }
    }

    private func continuePendingQuitAfterCurrentChoice() {
        if !pendingQuitTabIDs.isEmpty {
            pendingQuitTabIDs.removeFirst()
        }

        pendingCloseAction = nil
        isShowingSaveConfirmation = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            promptNextPendingQuitTab()
        }
    }

    private func presentOpenPDFPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf] + DjVuDocument.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            openPDF(at: url, access: PDFFileAccess([url]))
        }
    }

    private func startPresentation() {
        guard let document = pdfDocument else { return }
        dismissSearchFocus()
        finishCurrentTextAnnotationEditing()
        presentation.show(document, pageNumber: currentPageNumber, from: NSApp.keyWindow ?? NSApp.mainWindow,
                          laserEnabled: selectedAnnotationTool == .pen && selectedPenMode == .laserPointer)
    }

    private func openExternalFiles(_ urls: [URL]) {
        let access = PDFFileAccess(urls)
        for url in urls where url.pathExtension.lowercased() == "pdf" || DjVuDocument.matches(url) {
            openPDF(at: url, access: access)
        }
    }

    private var sessionRecord: ReaderSession {
        var tabs = openPDFTabs.filter { $0.realtime == nil }.map {
            (id: $0.id, tab: ReaderSession.Tab(path: $0.url.path, page: $0.currentPageNumber, bookmark: $0.sessionBookmark))
        }
        // Files still being converted belong to the session too, or quitting now would lose them.
        for item in pendingDjVu {
            tabs.insert((item.id, ReaderSession.Tab(path: item.url.path, page: item.savedPage ?? savedPageNumber(for: item.id),
                                                    bookmark: item.bookmark)),
                        at: restoredIndex(for: item.id, among: tabs.map(\.id)))
        }
        let selected = pendingDjVu.last(where: \.selects)?.url
            ?? openPDFTabs.first(where: { $0.id == selectedPDFTabID })?.url
        return ReaderSession(tabs: tabs.map(\.tab), selectedPath: selected?.path)
    }

    private func savedPageNumber(for id: String) -> Int {
        readingPositionStore.pageNumber(for: id, maxPageCount: .max) ?? 1
    }

    private func restoredIndex(for id: String, among ids: [String]) -> Int {
        guard let order = restoredTabOrder[id] else { return ids.count }
        return ids.firstIndex { (restoredTabOrder[$0] ?? -1) > order } ?? ids.count
    }

    private func restoreReaderSession() {
        guard !restoredSession else { return }
        restoredSession = true
        guard let record = ReaderSession.load() else { return }
        var previousSelection: String?
        for (order, item) in record.tabs.prefix(maximumOpenPDFTabCount).enumerated() {
            let url = item.resolve()
            let access = PDFFileAccess([url])
            guard FileManager.default.isReadableFile(atPath: url.path) else { continue }
            restoredTabOrder[readingPositionStore.identifier(for: url)] = order
            if DjVuDocument.matches(url) {
                queueDjVu(PendingDjVu(id: readingPositionStore.identifier(for: url), url: url, access: access,
                                      savedPage: item.page, bookmark: item.bookmark, selects: item.path == record.selectedPath))
                continue
            }
            guard let tab = makePDFTab(at: url, access: access, savedPage: item.page, bookmark: item.bookmark) else { continue }
            if !openPDFTabs.contains(where: { $0.id == tab.id }) { openPDFTabs.append(tab) }
            if item.path == record.selectedPath { previousSelection = tab.id }
        }
        if let tab = openPDFTabs.first(where: { $0.id == previousSelection }) ?? openPDFTabs.first {
            loadPDFTab(tab)
        }
    }

    private func openPDF(at url: URL, access: PDFFileAccess) {
        let id = readingPositionStore.identifier(for: url)
        if let index = openPDFTabs.firstIndex(where: {
            $0.id == id || $0.url.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath()
        }) {
            openPDFTabs[index].access = access
            let tabURL = openPDFTabs[index].url
            if let bookmark = ReaderSession.Tab.bookmark(for: tabURL) {
                openPDFTabs[index].sessionBookmark = bookmark
            }
            switchToPDFTab(openPDFTabs[index].id)
            return
        }
        if DjVuDocument.matches(url) {
            queueDjVu(PendingDjVu(id: id, url: url, access: access, selects: true))
            return
        }
        guard let tab = makePDFTab(at: url, access: access) else {
            if let view = displaySession.view {
                view.showSyncNotice("无法打开 PDF，请在编译结束后重试")
            } else {
                fileError = FileError(title: "无法打开 PDF", message: "无法读取 \(url.lastPathComponent)。如果文件正在编译，请在编译完成后重试。")
            }
            return
        }
        addPDFTab(tab)
    }

    private func queueDjVu(_ item: PendingDjVu) {
        if let index = pendingDjVu.firstIndex(where: { $0.id == item.id }) {
            pendingDjVu[index].access = item.access
            pendingDjVu[index].selects = pendingDjVu[index].selects || item.selects
        } else if item.selects, let index = pendingDjVu.indices.dropFirst().first(where: { !pendingDjVu[$0].selects }) {
            // Files the reader is waiting for go before background tabs.
            pendingDjVu.insert(item, at: index)
        } else {
            pendingDjVu.append(item)
        }
        openNextDjVu()
    }

    /// Opens one file at a time, with the pages around the reading position first.
    private func openNextDjVu() {
        guard djvuTask == nil, let item = pendingDjVu.first else { return }
        djvuTask = Task { @MainActor in
            do {
                let page = item.savedPage ?? savedPageNumber(for: item.id)
                let (book, version) = try await DjVuDocument.open(item.url, at: page)
                // Do not change tabs under a save or close question.
                while pendingCloseAction != nil || isSavingPDF { try await Task.sleep(for: .milliseconds(150)) }
                guard let document = PDFDocument(data: version.pdf), document.pageCount > 0 else {
                    throw DjVuDocument.ConversionError.unreadable
                }
                finishDjVu(item.id, document: document, book: book, version: version)
            } catch is CancellationError {
                pendingDjVu.removeAll { $0.id == item.id }
            } catch {
                pendingDjVu.removeAll { $0.id == item.id }
                fileError = FileError(title: "无法打开 DjVu", message: "\(item.url.lastPathComponent)\n\(error.localizedDescription)")
            }
            djvuTask = nil
            openNextDjVu()
        }
    }

    private func finishDjVu(_ id: String, document: PDFDocument, book: DjVuConversion, version: DjVuConversion.Version) {
        // Read the item again: the reader may have asked for a background tab meanwhile.
        guard let index = pendingDjVu.firstIndex(where: { $0.id == id }) else { return }
        let item = pendingDjVu.remove(at: index)
        let page = item.savedPage ?? savedPageNumber(for: id)
        let tab = OpenPDFTab(id: id, url: item.url, document: document, access: item.access,
                             sessionBookmark: ReaderSession.Tab.bookmark(for: item.url) ?? item.bookmark,
                             currentPageNumber: min(max(1, page), document.pageCount), totalPageCount: document.pageCount,
                             pageHistory: [], hasUnsavedChanges: false,
                             favorites: pageFavoriteStore.favorites(for: id, maxPageCount: document.pageCount),
                             conversion: version.isFinal ? nil : DjVuTabConversion(book: book, shown: version))
        if restoredTabOrder[id] != nil, openPDFTabs.count < maximumOpenPDFTabCount {
            openPDFTabs.insert(tab, at: restoredIndex(for: id, among: openPDFTabs.map(\.id)))
            if item.selects || selectedPDFTabID == nil {
                if let document = pdfDocument { finishAnnotationEdits(for: document) }
                storeCurrentPDFTabState()
                loadPDFTab(tab)
            }
        } else if item.selects {
            addPDFTab(tab)
        }
        reportDamagedPages(in: version, of: document, at: item.url)
        convertRestOfDjVus()
    }

    private func reportDamagedPages(in version: DjVuConversion.Version, of document: PDFDocument, at url: URL) {
        guard version.failedPageCount > 0 else { return }
        fileError = FileError(title: "部分页面无法读取",
                              message: "\(url.lastPathComponent) 已损坏，\(document.pageCount) 页中有 \(version.failedPageCount) 页空白或不完整。")
    }

    /// Converts the remaining pages of all open books in small steps: first the book that is being saved,
    /// then the one on screen, starting at the page being read.
    private func convertRestOfDjVus() {
        guard djvuRestTask == nil else { return }
        djvuRestTask = Task { @MainActor in
            while true {
                let open = openPDFTabs.filter { $0.conversion?.hasFailed == false }
                guard !open.isEmpty else { break }
                let unfinished = open.filter { $0.conversion?.final == nil }
                if let tab = unfinished.first(where: { $0.id == djvuSavingTabID })
                    ?? unfinished.first(where: { $0.id == selectedPDFTabID }) ?? unfinished.first,
                   let book = tab.conversion?.book {
                    book.setFocus(visibleDjVuPages(of: tab).first ?? tab.currentPageNumber)
                    let urgent = tab.id == djvuSavingTabID
                    await book.convert(pages: DjVuConversion.allThreads * (urgent ? 4 : 1), urgently: urgent)
                    if urgent { djvuPercent = book.percent }
                    await updateDjVu(book)
                } else {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                for id in openPDFTabs.filter({ $0.conversion?.final != nil }).map(\.id) { showFinalDjVu(id) }
            }
            djvuRestTask = nil
        }
    }

    private func visibleDjVuPages(of tab: OpenPDFTab) -> [Int] {
        guard tab.id == selectedPDFTabID else { return [] }
        if let page = presentation.pageNumber(in: tab.document) { return [page] }
        guard let view = displaySession.view, view.document === tab.document else { return [] }
        return view.visiblePages.map { tab.document.index(for: $0) + 1 }
    }

    /// Finishes the book when all pages are converted. Before that, makes a new version only if the
    /// reader is at, or next to, a page that is converted but not shown yet.
    private func updateDjVu(_ book: DjVuConversion) async {
        func tab() -> OpenPDFTab? { openPDFTabs.first { $0.conversion?.book === book } }
        guard let current = tab(), let shown = current.conversion?.shown else { return }
        let visible = visibleDjVuPages(of: current)
        let nearby = visible.isEmpty ? [] : Set(visible + [visible.min()! - 1, visible.max()! + 1])
        let canShow = !isSavingPDF && pendingCloseAction == nil && displaySession.view?.canContinueInOtherVersion == true
        guard book.isComplete || (canShow && nearby.contains { !shown.shows($0) && book.isConverted($0) }) else { return }
        let version = await book.makeVersion()
        guard let index = openPDFTabs.firstIndex(where: { $0.conversion?.book === book }) else { return }
        if let version, version.isFinal {
            openPDFTabs[index].conversion?.final = version
        } else if let version {
            if canExchangeDjVu(openPDFTabs[index]) { showDjVuVersion(version, in: openPDFTabs[index].id) }
        } else if book.isComplete {
            openPDFTabs[index].conversion?.hasFailed = true
            fileError = FileError(title: "无法转换 DjVu", message: "\(openPDFTabs[index].url.lastPathComponent)\n请关闭后重新打开。")
        }
    }

    private func canExchangeDjVu(_ tab: OpenPDFTab) -> Bool {
        guard !FinalTextRendering.isPending(for: tab.document) else { return false }
        if tab.id == djvuSavingTabID { return true }
        guard !isSavingPDF, pendingCloseAction == nil else { return false }
        return tab.id != selectedPDFTabID || displaySession.view?.document !== tab.document
            || displaySession.view?.canContinueInOtherVersion == true
    }

    private func showFinalDjVu(_ id: String) {
        guard let tab = openPDFTabs.first(where: { $0.id == id }), let final = tab.conversion?.final,
              canExchangeDjVu(tab) else { return }
        showDjVuVersion(final, in: id)
    }

    /// Exchanges the document of a tab. Everything the reader did in it moves to the new one.
    private func showDjVuVersion(_ version: DjVuConversion.Version, in id: String) {
        guard let index = openPDFTabs.firstIndex(where: { $0.id == id }) else { return }
        let old = openPDFTabs[index].document
        guard let next = PDFDocument(data: version.pdf), next.pageCount == old.pageCount else {
            openPDFTabs[index].conversion?.hasFailed = true
            return
        }
        let view = displaySession.view?.document === old ? displaySession.view : nil
        let handover = view?.continueInOtherVersion(next) ?? PDFDocumentHandover(from: old, to: next)
        presentation.replace(old, with: next)
        openPDFTabs[index].document = next
        if version.isFinal {
            openPDFTabs[index].conversion = nil
            reportDamagedPages(in: version, of: next, at: openPDFTabs[index].url)
        } else {
            openPDFTabs[index].conversion?.shown = version
        }
        guard pdfDocument === old else { return }
        if let query = completedSearch, query == searchQuery {
            searchResults = searchResults.map {
                PDFSearchMatch(id: $0.id, pageNumber: $0.pageNumber, snippet: $0.snippet, matchedText: $0.matchedText,
                               selection: handover.selection(for: $0.selection))
            }
            completedSearch = PDFSearchQuery(document: next, text: query.text, mode: query.mode)
        }
        pdfDocument = next
    }

    /// Waits until a tab has the complete book. nil if the reader cancelled or it could not be converted.
    private func completeDjVu(_ id: String) async -> PDFDocument? {
        djvuPercent = openPDFTabs.first { $0.id == id }?.conversion?.book.percent ?? 100
        djvuSavingTabID = id
        defer { djvuSavingTabID = nil }
        while let tab = openPDFTabs.first(where: { $0.id == id }) {
            guard let conversion = tab.conversion else { return tab.document }
            guard djvuSavingTabID == id, !conversion.hasFailed else { return nil }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return nil
    }

    private func cancelCurrentDjVu() {
        djvuTask?.cancel()
    }

    private func makePDFTab(at url: URL, access: PDFFileAccess,
                            savedPage: Int? = nil, bookmark: Data? = nil) -> OpenPDFTab? {
        let id = readingPositionStore.identifier(for: url)
        let revision = PDFFileRevision(url: url)
        guard let revision, let data = revision.readCompletePDF(at: url),
              let document = PDFDocument(data: data), document.pageCount > 0 else { return nil }
        let page = savedPage ?? readingPositionStore.pageNumber(for: id, maxPageCount: document.pageCount) ?? 1
        let favorites = pageFavoriteStore.favorites(for: id, maxPageCount: document.pageCount)
        return OpenPDFTab(id: id, url: url, document: document, access: access,
                          livePreview: makeLivePreview(for: url, revision: revision),
                          sessionBookmark: ReaderSession.Tab.bookmark(for: url) ?? bookmark,
                          currentPageNumber: min(max(1, page), document.pageCount), totalPageCount: document.pageCount,
                          pageHistory: [], hasUnsavedChanges: false, favorites: favorites)
    }

    private func makeLivePreview(for url: URL, revision: PDFFileRevision?) -> PDFLivePreview {
        let id = readingPositionStore.identifier(for: url)
        let preview = PDFLivePreview(url: url)
        preview.start(from: revision, canReload: {
            guard !isSavingPDF, let tab = openPDFTabs.first(where: { $0.id == id }),
                  !tab.hasUnsavedChanges, pendingCloseAction == nil else { return false }
            return id != selectedPDFTabID || displaySession.view?.canReloadFromDisk != false
        }, apply: { data in
            guard let index = openPDFTabs.firstIndex(where: { $0.id == id }),
                  let next = PDFDocument(data: data), next.pageCount > 0 else { return false }
            openPDFTabs[index].document = next
            openPDFTabs[index].totalPageCount = next.pageCount
            openPDFTabs[index].currentPageNumber = max(1, min(openPDFTabs[index].currentPageNumber, next.pageCount))
            if selectedPDFTabID == id {
                searchNavigationCommand = SearchNavigationCommand(selection: nil, id: searchNavigationCommand.id + 1)
                pdfDocument = next
            }
            return true
        })
        return preview
    }

    private func addPDFTab(_ newTab: OpenPDFTab) {
        guard pendingCloseAction == nil else { return }
        if let document = pdfDocument { finishAnnotationEdits(for: document) }
        storeCurrentPDFTabState()
        if newTab.realtime == nil { noteRecentFile(newTab.url) }

        guard openPDFTabs.count >= maximumOpenPDFTabCount,
              let oldestTab = openPDFTabs.first else {
            appendAndShowPDFTab(newTab)
            return
        }

        if oldestTab.hasUnsavedChanges {
            pendingTabLimitNewTab = newTab
            pendingTabLimitOldestTabID = oldestTab.id
            pendingCloseAction = .replaceOldestTabForNewPDF
            isShowingSaveConfirmation = true
            return
        }

        replaceOldestPDFTab(with: newTab, removing: oldestTab.id)
    }

    private func receiveRealtimeFrame(_ message: RtexMessage, _ connection: RtexConnection) {
        let id = "rtex:" + message.session.uuidString
        if let index = openPDFTabs.firstIndex(where: { $0.id == id }),
           let session = openPDFTabs[index].realtime, session.connection === connection {
            if message.type == "show" {
                showRealtimeTab(id)
                return
            }
            if message.type == "caret", session.setCaret(message), selectedPDFTabID == id {
                if let view = displaySession.view, view.document === openPDFTabs[index].document {
                    view.showRealtimeCaret(session.caret, reveal: true)
                }
            } else if message.type == "frame", let document = session.apply(message) {
                openPDFTabs[index].document = document
                openPDFTabs[index].totalPageCount = document.pageCount
                openPDFTabs[index].currentPageNumber = min(openPDFTabs[index].currentPageNumber, document.pageCount)
                if selectedPDFTabID == id {
                    pdfDocument = document
                    searchNavigationCommand = SearchNavigationCommand(selection: nil, id: searchNavigationCommand.id + 1)
                }
            }
            return
        }
        guard message.type == "frame", let name = message.name, message.base != nil else { return }
        guard pendingCloseAction == nil else { connection.stopPreview(); return }
        let session = RtexPreviewSession(id: message.session, connection: connection, name: name)
        guard let document = session.apply(message) else { return }
        addPDFTab(OpenPDFTab(id: id, url: session.fileURL, document: document, realtime: session, currentPageNumber: 1,
                             totalPageCount: document.pageCount, pageHistory: [], hasUnsavedChanges: false, favorites: []))
    }

    private func disconnectRealtime(_ connection: RtexConnection) {
        if pendingTabLimitNewTab?.realtime?.connection === connection {
            isShowingSaveConfirmation = false
            cancelPendingClose()
        }
        for id in openPDFTabs.filter({ $0.realtime?.connection === connection }).map(\.id) {
            closePDFTab(id)
        }
    }

    private func appendAndShowPDFTab(_ tab: OpenPDFTab) {
        openPDFTabs.append(tab)
        loadPDFTab(tab)
        if let session = tab.realtime {
            session.connection.acknowledge(session: session.id, revision: session.revision)
            showRealtimeTab(tab.id)
        }
    }

    private func showRealtimeTab(_ id: String) {
        switchToPDFTab(id)
        DispatchQueue.main.async {
            guard selectedPDFTabID == id else { return }
            NSApp.activate(ignoringOtherApps: true)
            let window = displaySession.view?.window ?? NSApp.mainWindow
            if window?.isMiniaturized == true { window?.deminiaturize(nil) }
            window?.makeKeyAndOrderFront(nil)
        }
    }

    private func replaceOldestPDFTab(with newTab: OpenPDFTab, removing oldestTabID: String) {
        if let oldestIndex = openPDFTabs.firstIndex(where: { $0.id == oldestTabID }) {
            let realtime = openPDFTabs[oldestIndex].realtime
            openPDFTabs[oldestIndex].livePreview?.stop()
            openPDFTabs[oldestIndex].conversion?.book.stop()
            openPDFTabs.remove(at: oldestIndex)
            realtime?.connection.stopPreview()
        }

        appendAndShowPDFTab(newTab)
        clearPendingTabLimitReplacement()
    }

    private func sendZoomCommand(_ action: ZoomAction) {
        zoomCommand = ZoomCommand(
            action: action,
            id: zoomCommand.id + 1
        )
    }

    private func switchToPDFTab(_ tabID: String) {
        guard tabID != selectedPDFTabID,
              let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        if let document = pdfDocument { finishAnnotationEdits(for: document) }
        storeCurrentPDFTabState()
        loadPDFTab(tab)
    }

    private func requestClosePDFTab(_ tabID: String) {
        guard !isSavingPDF, pendingCloseAction == nil else { return }
        if let document = pdfDocument { finishAnnotationEdits(for: document) }
        storeCurrentPDFTabState()

        guard let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        if tab.hasUnsavedChanges {
            if tabID != selectedPDFTabID {
                loadPDFTab(tab)
            }
            pendingCloseAction = .closePDFTab(tabID)
            isShowingSaveConfirmation = true
            return
        }

        closePDFTab(tabID)
    }

    private func closePDFTab(_ tabID: String) {
        storeCurrentPDFTabState()

        guard let closingIndex = openPDFTabs.firstIndex(where: { $0.id == tabID }) else {
            return
        }

        let wasSelected = selectedPDFTabID == tabID
        let replacementIndex: Int?
        if openPDFTabs.indices.contains(closingIndex + 1) {
            replacementIndex = closingIndex + 1
        } else if openPDFTabs.indices.contains(closingIndex - 1) {
            replacementIndex = closingIndex - 1
        } else {
            replacementIndex = nil
        }
        let replacementTab = replacementIndex.map { openPDFTabs[$0] }

        let closedRealtime = openPDFTabs[closingIndex].realtime
        openPDFTabs[closingIndex].livePreview?.stop()
        openPDFTabs[closingIndex].conversion?.book.stop()
        openPDFTabs.remove(at: closingIndex)

        if wasSelected {
            if let replacementTab {
                loadPDFTab(replacementTab)
            } else {
                clearDisplayedPDF()
            }
        }
        closedRealtime?.connection.stopPreview()
    }

    private func requestRenamePDFTab(_ tabID: String) {
        guard !isSavingPDF, pendingCloseAction == nil,
              let tab = openPDFTabs.first(where: { $0.id == tabID }), tab.realtime == nil else {
            return
        }

        renamingPDFTabID = tabID
        pendingPDFName = tab.url.deletingPathExtension().lastPathComponent
        isShowingRenamePDFDialog = true
    }

    private func confirmRenamePDFTab() {
        guard !isSavingPDF, pendingCloseAction == nil, let renamingPDFTabID,
              let index = openPDFTabs.firstIndex(where: { $0.id == renamingPDFTabID }) else {
            cancelRenamePDFTab()
            return
        }

        let trimmedName = pendingPDFName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            cancelRenamePDFTab()
            return
        }

        let oldURL = openPDFTabs[index].url
        let newBaseName = URL(fileURLWithPath: trimmedName).deletingPathExtension().lastPathComponent
        let newURL = oldURL
            .deletingLastPathComponent()
            .appendingPathComponent(newBaseName)
            .appendingPathExtension(oldURL.pathExtension.isEmpty ? "pdf" : oldURL.pathExtension)

        guard oldURL != newURL else {
            cancelRenamePDFTab()
            return
        }

        let newIdentifier = readingPositionStore.identifier(for: newURL)
        guard !openPDFTabs.contains(where: { $0.id == newIdentifier }),
              !FileManager.default.fileExists(atPath: newURL.path) else {
            cancelRenamePDFTab()
            return
        }

        guard movePDFFile(from: oldURL, to: newURL) else {
            cancelRenamePDFTab()
            return
        }
        regionLibrary.relocateDocument(from: oldURL, to: newURL)
        pageFavoriteStore.save(favorites: openPDFTabs[index].favorites, for: newIdentifier, maxPageCount: openPDFTabs[index].totalPageCount)
        pageFavoriteStore.save(favorites: [], for: renamingPDFTabID, maxPageCount: openPDFTabs[index].totalPageCount)
        readingPositionStore.save(pageNumber: openPDFTabs[index].currentPageNumber, for: newIdentifier, maxPageCount: openPDFTabs[index].totalPageCount)
        if let position = readingPositionStore.viewport(for: renamingPDFTabID, maxPageCount: openPDFTabs[index].totalPageCount) {
            readingPositionStore.save(viewport: position, for: newIdentifier)
        }

        openPDFTabs[index].id = newIdentifier
        openPDFTabs[index].url = newURL
        openPDFTabs[index].sessionBookmark = ReaderSession.Tab.bookmark(for: newURL)
        openPDFTabs[index].livePreview?.stop()
        openPDFTabs[index].livePreview = openPDFTabs[index].isDjVu
            ? nil : makeLivePreview(for: newURL, revision: PDFFileRevision(url: newURL))

        if selectedPDFTabID == renamingPDFTabID {
            selectedPDFTabID = newIdentifier
            currentPDFIdentifier = newIdentifier
            currentPDFURL = newURL
            saveCurrentReadingPosition(currentPageNumber)
        }

        cancelRenamePDFTab()
    }

    private func cancelRenamePDFTab() {
        renamingPDFTabID = nil
        pendingPDFName = ""
    }

    private func movePDFFile(from oldURL: URL, to newURL: URL) -> Bool {
        let oldAccessGranted = oldURL.startAccessingSecurityScopedResource()
        let folderURL = oldURL.deletingLastPathComponent()
        let folderAccessGranted = folderURL.startAccessingSecurityScopedResource()
        defer {
            if oldAccessGranted {
                oldURL.stopAccessingSecurityScopedResource()
            }
            if folderAccessGranted {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        var coordinationError: NSError?
        var moveError: Error?
        var didMove = false

        NSFileCoordinator().coordinate(
            writingItemAt: oldURL,
            options: .forMoving,
            writingItemAt: newURL,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedOldURL, coordinatedNewURL in
            do {
                try FileManager.default.moveItem(at: coordinatedOldURL, to: coordinatedNewURL)
                didMove = true
            } catch {
                moveError = error
            }
        }

        return didMove && coordinationError == nil && moveError == nil
    }

    private func revealPDFTabInFinder(_ tabID: String) {
        guard let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([tab.url])
    }

    private func loadPDFTab(_ tab: OpenPDFTab) {
        regionLibrary.registerDocument(tab.url)
        selectedPDFTabID = tab.id
        currentPDFIdentifier = tab.id
        currentPDFURL = tab.url
        pdfDocument = tab.document
        currentPageNumber = tab.currentPageNumber
        totalPageCount = tab.totalPageCount
        pageHistory = tab.pageHistory
        pageFavorites = tab.favorites
        selectedAnnotationTool = .browse
        suppressNextPenDrawingClick = false
        if tab.realtime == nil, let position = readingPositionStore.viewport(for: tab.id, maxPageCount: tab.totalPageCount) {
            sendPageCommand(.restore(position), pageNumber: position.pageNumber, recordsHistory: false)
        } else {
            sendZoomCommand(.fitWidth)
            sendPageCommand(.goToPage, pageNumber: tab.currentPageNumber, recordsHistory: false)
        }
        scheduleSearchResultScrollRestoration()
    }

    private func storeCurrentPDFTabState(captureViewport: Bool = true) {
        guard let selectedPDFTabID,
              let index = openPDFTabs.firstIndex(where: { $0.id == selectedPDFTabID }) else {
            return
        }

        openPDFTabs[index].currentPageNumber = currentPageNumber
        openPDFTabs[index].totalPageCount = totalPageCount
        openPDFTabs[index].pageHistory = pageHistory
        openPDFTabs[index].favorites = pageFavorites
        if captureViewport { saveDisplayedViewport() }
    }

    private func sendPageCommand(
        _ action: PageAction,
        pageNumber: Int,
        recordsHistory: Bool = true
    ) {
        pageCommand = PageCommand(
            action: action,
            pageNumber: pageNumber,
            recordsHistory: recordsHistory,
            id: pageCommand.id + 1
        )
    }

    private func jumpToRememberedPage() {
        while let position = pageHistory.popLast() {
            guard position.pageNumber > 0, position.pageNumber <= totalPageCount else { continue }
            storeCurrentPDFTabState(captureViewport: false)
            sendPageCommand(.restore(position), pageNumber: position.pageNumber, recordsHistory: false)
            return
        }
        storeCurrentPDFTabState(captureViewport: false)
    }

    private func saveDisplayedViewport() {
        guard let id = currentPDFIdentifier, let view = displaySession.view,
              view.documentKey == id, view.document === pdfDocument,
              let position = view.readingViewport() else { return }
        readingPositionStore.save(viewport: position, for: id)
    }

    private func saveCurrentReadingPosition(_ pageNumber: Int) {
        guard let currentPDFIdentifier = currentPDFIdentifier,
              pageNumber >= 1,
              pageNumber <= totalPageCount else {
            return
        }

        readingPositionStore.save(
            pageNumber: pageNumber,
            for: currentPDFIdentifier,
            maxPageCount: totalPageCount
        )
    }

    private func dismissSearchFocus() {
        searchDismissSignal += 1
    }

    private func jumpToSearchMatch(_ match: PDFSearchMatch) {
        searchNavigationCommand = SearchNavigationCommand(
            selection: match.selection,
            id: searchNavigationCommand.id + 1
        )
    }

    private func scheduleSearchResultScrollRestoration() {
        let targetID: String?
        if let searchScrollMemoryKey {
            targetID = searchResultScrollPositions[searchScrollMemoryKey]
        } else {
            targetID = nil
        }

        DispatchQueue.main.async {
            searchResultRestoreCommand = SearchResultRestoreCommand(
                targetID: targetID,
                id: searchResultRestoreCommand.id + 1
            )
        }
    }

    private func finishCurrentTextAnnotationEditing() {
        guard let document = pdfDocument else { return }
        NotificationCenter.default.post(name: .paperFinishTextEditing, object: document)
    }

    private func finishAnnotationEdits(for document: PDFDocument) {
        if let view = displaySession.view, view.document === document {
            view.finishAnnotationEditsForSave()
        } else {
            NotificationCenter.default.post(name: .paperFinishTextEditing, object: document)
        }
    }

    private func synchronizeTextAnnotationStyle(_ style: TextBoxStyle) {
        guard selectedAnnotationTool == .textBox else { return }
        if textBoxFontSize != style.fontSize { textBoxFontSize = style.fontSize }
        if textBoxStyle.fontSize != style.fontSize || !textBoxStyle.color.isEqual(style.color) || textBoxStyle.fill != style.fill {
            textBoxStyle = style
        }
        if let index = textBoxColorSlots.firstIndex(where: { $0.isEqual(style.color) }) {
            if selectedTextBoxColorIndex != index { selectedTextBoxColorIndex = index }
        } else if textBoxColorSlots.indices.contains(selectedTextBoxColorIndex) {
            if !textBoxColorSlots[selectedTextBoxColorIndex].isEqual(style.color) {
                textBoxColorSlots[selectedTextBoxColorIndex] = style.color
            }
        }
    }

    private func markPDFAsModified(document: PDFDocument) {
        guard let index = openPDFTabs.firstIndex(where: { $0.document === document }),
              openPDFTabs[index].realtime == nil, !openPDFTabs[index].hasUnsavedChanges else { return }
        openPDFTabs[index].hasUnsavedChanges = true
    }

    private func markFavoritesAsModified() {
        guard let document = pdfDocument else { return }
        if let tab = openPDFTabs.first(where: { $0.id == selectedPDFTabID }), tab.isDjVu {
            // Favorites live outside the document, so they need no new PDF.
            pageFavoriteStore.save(favorites: pageFavorites, for: tab.id, maxPageCount: tab.totalPageCount)
            storeCurrentPDFTabState()
            return
        }
        markPDFAsModified(document: document)
        storeCurrentPDFTabState()
    }

    private func handleAppTerminationRequest() -> Bool {
        if isSavingPDF || pendingCloseAction != nil || !pendingQuitTabIDs.isEmpty { return true }
        if let document = pdfDocument { finishAnnotationEdits(for: document) }
        storeCurrentPDFTabState()
        (sessionBeforeQuit ?? sessionRecord).save()
        let unsavedTabIDs = openPDFTabs.filter { $0.hasUnsavedChanges && !discardedQuitTabIDs.contains($0.id) }.map(\.id)
        guard !unsavedTabIDs.isEmpty else {
            // Keep the dirty flags until termination succeeds, including if the
            // separate favorites flush later prevents the app from quitting.
            discardedQuitTabIDs.removeAll()
            return false
        }

        if sessionBeforeQuit == nil { sessionBeforeQuit = sessionRecord }
        beginQuitConfirmation(for: unsavedTabIDs)
        return true
    }

    private func saveAndContinuePendingClose() {
        guard !isSavingPDF, let action = pendingCloseAction else {
            return
        }
        let target: String?
        switch action {
        case .closePDFTab(let id): target = id
        case .replaceOldestTabForNewPDF: target = pendingTabLimitOldestTabID
        case .quitApp: target = pendingQuitTabIDs.first
        }
        if let target, let tab = openPDFTabs.first(where: { $0.id == target }), tab.isDjVu {
            Task {
                guard let newID = await saveDjVuTabAsPDF(target) else { cancelPendingClose(); return }
                // The tab now has the ID of the new PDF.
                var next = action
                switch action {
                case .closePDFTab: next = .closePDFTab(newID)
                case .replaceOldestTabForNewPDF: pendingTabLimitOldestTabID = newID
                case .quitApp: if !pendingQuitTabIDs.isEmpty { pendingQuitTabIDs[0] = newID }
                }
                pendingCloseAction = next
                completePendingClose(next, saving: true)
            }
            return
        }
        if let doc = openPDFTabs.first(where: { $0.id == target })?.document {
            finishAnnotationEdits(for: doc)
            afterRendering(doc) { completePendingClose(action, saving: true) }
        } else {
            cancelPendingClose()
        }
    }

    private func afterRendering(_ document: PDFDocument, action: @escaping @MainActor () -> Void) {
        isSavingPDF = true
        Task { @MainActor in
            await FinalTextRendering.wait(for: document)
            isSavingPDF = false
            action()
        }
    }

    private func discardAndContinuePendingClose() {
        guard let action = pendingCloseAction else { return }
        completePendingClose(action, saving: false)
    }

    private func completePendingClose(_ action: PendingPDFCloseAction, saving: Bool) {
        guard pendingCloseAction == action else { return }
        let target: String?
        switch action {
        case .closePDFTab(let id): target = id
        case .replaceOldestTabForNewPDF: target = pendingTabLimitOldestTabID
        case .quitApp: target = pendingQuitTabIDs.first
        }
        guard let target, !saving || savePDFTabChanges(target) else { cancelPendingClose(); return }
        if !saving, let index = openPDFTabs.firstIndex(where: { $0.id == target }) {
            if action == .quitApp { discardedQuitTabIDs.insert(target) }
            else { openPDFTabs[index].hasUnsavedChanges = false }
        }
        pendingCloseAction = nil
        switch action {
        case .closePDFTab: closePDFTab(target)
        case .replaceOldestTabForNewPDF:
            guard let newTab = pendingTabLimitNewTab else { clearPendingTabLimitReplacement(); return }
            replaceOldestPDFTab(with: newTab, removing: target)
        case .quitApp: continuePendingQuitAfterCurrentChoice()
        }
    }

    private func cancelPendingClose() {
        pendingCloseAction = nil
        sessionBeforeQuit = nil
        let preview = pendingTabLimitNewTab?.realtime
        clearPendingTabLimitReplacement()
        preview?.connection.stopPreview()
        pendingQuitTabIDs = []
        discardedQuitTabIDs.removeAll()
    }

    private func clearPendingTabLimitReplacement() {
        pendingTabLimitNewTab = nil
        pendingTabLimitOldestTabID = nil
    }

    private func savePDFTabChanges(_ tabID: String) -> Bool {
        guard let index = openPDFTabs.firstIndex(where: { $0.id == tabID }) else { return false }
        let tab = openPDFTabs[index]
        guard tab.realtime == nil else { return false }
        guard tab.hasUnsavedChanges else { return true }
        guard !tab.isDjVu else { return false }
        do {
            try withExtendedLifetime(tab.access) {
                try PDFDocumentStore.write(tab.document, to: tab.url, replacing: tab.livePreview?.loadedRevision)
            }
        } catch {
            showSaveError(error, for: tab.url, saveAsTabID: tab.id)
            return false
        }
        tab.livePreview?.didSave()
        if let bookmark = ReaderSession.Tab.bookmark(for: tab.url) {
            openPDFTabs[index].sessionBookmark = bookmark
        }
        regionLibrary.registerDocument(tab.url)
        pageFavoriteStore.save(favorites: tab.favorites, for: tab.id, maxPageCount: tab.totalPageCount)
        openPDFTabs[index].hasUnsavedChanges = false
        return true
    }

    private func showSaveError(_ error: Error, for url: URL, saveAsTabID: String? = nil) {
        DispatchQueue.main.async {
            let recovery = saveAsTabID == nil ? "" : "\n当前批注仍保留在窗口中，可以另存为 PDF。"
            fileError = FileError(title: "无法保存 PDF", message: "\(url.lastPathComponent)\n\(error.localizedDescription)\(recovery)",
                                  saveAsTabID: saveAsTabID)
        }
    }

    private func clearDisplayedPDF() {
        pdfDocument = nil
        currentPDFURL = nil
        currentPDFIdentifier = nil
        selectedPDFTabID = nil
        currentPageNumber = 0
        totalPageCount = 0
        pageHistory = []
        pageFavorites = []
        searchText = ""
        searchNavigationCommand = SearchNavigationCommand(selection: nil, id: searchNavigationCommand.id + 1)
        selectedAnnotationTool = .browse
        suppressNextPenDrawingClick = false
    }

    private func saveAnnotationSettings() {
        annotationSettingsStore.save(
            penColorSlots: penColorSlots,
            penLineWidths: penLineWidths,
            selectedPenColorIndex: selectedPenColorIndex,
            selectedPenLineWidthIndex: selectedPenLineWidthIndex,
            penMode: selectedPenMode,
            selectedGeometricShape: selectedGeometricShape,
            highlighterColorSlots: highlighterColorSlots,
            highlighterLineWidths: highlighterLineWidths,
            selectedHighlighterColorIndex: selectedHighlighterColorIndex,
            selectedHighlighterLineWidthIndex: selectedHighlighterLineWidthIndex,
            highlighterMode: selectedHighlighterMode,
            highlighterOpacity: highlighterOpacity,
            textBoxColorSlots: textBoxColorSlots,
            textBoxFontSize: textBoxFontSize,
            selectedTextBoxColorIndex: selectedTextBoxColorIndex,
            eraserDiameters: eraserDiameters,
            selectedEraserDiameterIndex: selectedEraserDiameterIndex,
            eraserMode: eraserStyle.mode,
            textBoxFill: textBoxStyle.fill
        )
    }

    private var visiblePDFTabs: [PDFTabItem] {
        openPDFTabs.map { tab in
            PDFTabItem(
                id: tab.id,
                title: tab.url.deletingPathExtension().lastPathComponent
            )
        }
    }

    private var isSearchResultsVisible: Bool {
        pdfDocument != nil && !trimmedSearchText.isEmpty
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchScrollMemoryKey: String? {
        guard let currentPDFIdentifier,
              !trimmedSearchText.isEmpty else {
            return nil
        }

        return [currentPDFIdentifier, searchMode.rawValue, trimmedSearchText.lowercased()].joined(separator: "\u{1F}")
    }

    private var searchResultScrollPositionBinding: Binding<String?> {
        let key = searchScrollMemoryKey
        return Binding(
            get: {
                key.flatMap { searchResultScrollPositions[$0] }
            },
            set: { newValue in
                if let key, key == searchScrollMemoryKey, let newValue {
                    searchResultScrollPositions[key] = newValue
                }
            }
        )
    }

    private var searchQuery: PDFSearchQuery {
        PDFSearchQuery(document: pdfDocument, text: trimmedSearchText, mode: searchMode)
    }

    private var searchMatches: [PDFSearchMatch] {
        completedSearch == searchQuery ? searchResults : []
    }

    @MainActor
    private func findSearchMatches(in document: PDFDocument, query: PDFSearchQuery) async -> [PDFSearchMatch] {
        let search = PDFTextSearch(query.text, mode: query.mode)
        var matches: [PDFSearchMatch] = []
        for pageIndex in 0..<document.pageCount {
            if pageIndex % 8 == 0 { await Task.yield() }
            guard !Task.isCancelled else { return [] }
            guard let page = document.page(at: pageIndex), let text = page.string else { continue }
            let source = text as NSString
            for (resultIndex, range) in search.ranges(in: text).enumerated() {
                if resultIndex > 0, resultIndex % 64 == 0 {
                    await Task.yield()
                    guard !Task.isCancelled else { return [] }
                }
                guard let selection = page.selection(for: range) else { continue }
                let matchedText = source.substring(with: range)
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
                matches.append(PDFSearchMatch(
                    id: "\(pageIndex + 1)-\(resultIndex)",
                    pageNumber: pageIndex + 1,
                    snippet: searchSnippet(for: selection, on: page, keyword: matchedText),
                    matchedText: matchedText,
                    selection: selection
                ))
            }
        }
        return matches
    }

    private var searchPageGroups: [PDFSearchPageGroup] {
        let matches = searchMatches
        let groupedMatches = Dictionary(grouping: matches, by: \.pageNumber)

        return groupedMatches
            .keys
            .sorted()
            .compactMap { pageNumber in
                guard let matches = groupedMatches[pageNumber] else {
                    return nil
                }

                return PDFSearchPageGroup(pageNumber: pageNumber, matches: matches)
            }
    }

    private func searchSnippet(for selection: PDFSelection, on page: PDFPage, keyword: String) -> String {
        let bounds = selection.bounds(for: page)
        let expandedBounds = bounds.insetBy(dx: -150, dy: -18)
        let rawSnippet = page.selection(for: expandedBounds)?.string ?? selection.string ?? keyword
        let collapsed = rawSnippet
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard collapsed.count > 220 else {
            return collapsed
        }

        return clippedSnippet(collapsed, keyword: keyword, maxLength: 220)
    }

    private func clippedSnippet(_ text: String, keyword: String, maxLength: Int) -> String {
        guard text.count > maxLength else {
            return text
        }

        let keywordRange = text.range(of: keyword, options: .caseInsensitive)
        let keywordOffset = keywordRange.map { text.distance(from: text.startIndex, to: $0.lowerBound) } ?? text.count / 2
        let startOffset = max(0, keywordOffset - maxLength / 2)
        let endOffset = min(text.count, startOffset + maxLength)
        let startIndex = text.index(text.startIndex, offsetBy: startOffset)
        let endIndex = text.index(text.startIndex, offsetBy: endOffset)
        let prefix = startOffset > 0 ? "..." : ""
        let suffix = endOffset < text.count ? "..." : ""
        return prefix + String(text[startIndex..<endIndex]) + suffix
    }

    private var sidebarBookmarks: [PDFBookmarkItem] {
        guard let pdfDocument,
              let outlineRoot = pdfDocument.outlineRoot else {
            return []
        }

        return bookmarkItems(
            from: outlineRoot,
            document: pdfDocument,
            prefix: [],
            depth: 0,
            maxDepth: 3
        )
    }

    private func bookmarkItems(
        from outline: PDFOutline,
        document: PDFDocument,
        prefix: [Int],
        depth: Int,
        maxDepth: Int
    ) -> [PDFBookmarkItem] {
        guard depth < maxDepth else {
            return []
        }

        var items: [PDFBookmarkItem] = []
        for index in 0..<outline.numberOfChildren {
            guard let child = outline.child(at: index) else {
                continue
            }

            let numberPath = prefix + [index + 1]
            if let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty,
               let page = outlinePage(for: child, document: document) {
                let pageIndex = document.index(for: page)
                if pageIndex != NSNotFound {
                    items.append(
                        PDFBookmarkItem(
                            numberPath: numberPath,
                            title: title,
                            pageNumber: pageIndex + 1,
                            level: depth
                        )
                    )
                }
            }

            items.append(
                contentsOf: bookmarkItems(
                    from: child,
                    document: document,
                    prefix: numberPath,
                    depth: depth + 1,
                    maxDepth: maxDepth
                )
            )
        }

        return items
    }

    private func outlinePage(for outline: PDFOutline, document: PDFDocument) -> PDFPage? {
        if let page = outline.destination?.page {
            return page
        }

        if let action = outline.action as? PDFActionGoTo {
            return action.destination.page
        }

        return nil
    }
}

private struct SearchResultsSidebarView: View {
    let groups: [PDFSearchPageGroup]
    @Binding var scrollPositionID: String?
    let restoreCommand: SearchResultRestoreCommand
    let jumpToMatch: (PDFSearchMatch) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            searchResultsScrollView
                .scrollPosition(id: $scrollPositionID, anchor: .top)
                .onAppear {
                    restoreScrollPosition(with: proxy)
                }
                .onChange(of: restoreCommand.id) { _, _ in
                    restoreScrollPosition(with: proxy)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.opacity(0.08))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1)
        }
    }

    private var searchResultsScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    searchPageHeader(group.pageNumber)

                    ForEach(Array(group.matches.enumerated()), id: \.element.id) { index, match in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.20))
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                        }

                        searchResultButton(for: match)
                    }
                }
            }
            .scrollTargetLayout()
        }
    }

    private func searchPageHeader(_ pageNumber: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.48))
                .frame(height: 2.4)
                .padding(.top, 10)

            Text("\(pageNumber)")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.primary.opacity(0.86))
                .padding(.top, 9)
                .padding(.horizontal, 10)
        }
    }

    private func searchResultButton(for match: PDFSearchMatch) -> some View {
        Button {
            jumpToMatch(match)
        } label: {
            Text(highlightedSnippet(match.snippet, keyword: match.matchedText))
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.82))
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(match.id)
    }

    private func restoreScrollPosition(with proxy: ScrollViewProxy) {
        guard let targetID = restoreCommand.targetID,
              groups.contains(where: { group in
                  group.matches.contains(where: { $0.id == targetID })
              }) else {
            return
        }

        DispatchQueue.main.async {
            proxy.scrollTo(targetID, anchor: .top)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                proxy.scrollTo(targetID, anchor: .top)
            }
        }
    }

    private func highlightedSnippet(_ snippet: String, keyword: String) -> AttributedString {
        var attributed = AttributedString(snippet)
        guard !keyword.isEmpty else {
            return attributed
        }

        var searchStart = snippet.startIndex

        while let range = snippet.range(of: keyword, options: .caseInsensitive, range: searchStart..<snippet.endIndex) {
            if let attributedRange = Range(range, in: attributed) {
                attributed[attributedRange].backgroundColor = Color(nsColor: .selectedTextBackgroundColor)
            }
            searchStart = range.upperBound
        }

        return attributed
    }
}

private struct SidebarResizeHandleView: View {
    let onDragStarted: () -> Void
    let onDragEnded: (CGFloat) -> Void

    @State private var isDragging = false
    @State private var isHovering = false

    var body: some View {
        ZStack {
            Color.clear

            Rectangle()
                .fill(Color.primary.opacity(isHovering || isDragging ? 0.32 : 0.16))
                .frame(width: isHovering || isDragging ? 2 : 1.2)
        }
            .frame(width: 18)
            .contentShape(Rectangle())
            .onHover { isHovering in
                self.isHovering = isHovering
                if isHovering || isDragging {
                    NSCursor.resizeLeftRight.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            onDragStarted()
                        }
                        NSCursor.resizeLeftRight.set()
                    }
                    .onEnded { value in
                        isDragging = false
                        onDragEnded(value.translation.width)
                        if isHovering {
                            NSCursor.resizeLeftRight.set()
                        } else {
                            NSCursor.arrow.set()
                        }
                    }
            )
    }
}

#if DEBUG
#Preview {
    ContentView()
}
#endif
