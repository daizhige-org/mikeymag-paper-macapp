//
//  ReaderToolbarView.swift
//  Paper
//

import SwiftUI

enum ReaderToolbarLayout {
    static let toolWidth: CGFloat = 45.6
    static let height: CGFloat = 47.88

    static func toolSpacing(for width: CGFloat) -> CGFloat {
        // Reserve space for the file controls and search in the smallest supported window.
        min(26.4, max(0, (width - 492 - 5 * toolWidth) / 4))
    }

    static func toolCenter(for width: CGFloat) -> CGFloat {
        let toolsWidth = 5 * toolWidth + 4 * toolSpacing(for: width)
        return min(width / 2 + 57.5, width - 242 - toolsWidth / 2) - 13
    }
}

struct ReaderToolbarView: View {
    @Binding var selectedAnnotationTool: AnnotationTool
    @Binding var searchText: String
    @Binding var searchMode: PDFSearchMode
    let dismissSignal: Int
    let dismissSearch: () -> Void
    let showsSearchField: Bool

    let isSidebarVisible: Bool
    let toggleSidebar: () -> Void
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let fitWidth: () -> Void

    var body: some View {
        GeometryReader { geometry in
            toolbar(width: geometry.size.width)
        }
        .frame(height: ReaderToolbarLayout.height)
        .background(Color.gray.opacity(0.12))
    }

    private func toolbar(width: CGFloat) -> some View {
        return ZStack {
            HStack(spacing: 9) {
                sidebarButton
                    .padding(.horizontal, 9)

                Divider()
                    .frame(height: 24)

                Button {
                    dismissSearch()
                    zoomOut()
                } label: {
                    ZoomSymbolIcon(kind: .minus)
                        .stroke(ReaderToolbarPalette.icon, lineWidth: 1.86 * 1.2)
                        .frame(width: 14.4 * 1.2, height: 14.4 * 1.2)
                        .frame(width: 37.8, height: 28)
                        .contentShape(Rectangle())
                }
                .help("缩小")
                .accessibilityLabel("缩小")

                Button {
                    dismissSearch()
                    zoomIn()
                } label: {
                    ZoomSymbolIcon(kind: .plus)
                        .stroke(ReaderToolbarPalette.icon, lineWidth: 1.86 * 1.2)
                        .frame(width: 14.4 * 1.2, height: 14.4 * 1.2)
                        .frame(width: 37.8, height: 28)
                        .contentShape(Rectangle())
                }
                .help("放大")
                .accessibilityLabel("放大")

                Button {
                    dismissSearch()
                    fitWidth()
                } label: {
                    FitWidthIcon()
                        .stroke(ReaderToolbarPalette.icon, lineWidth: 1.74 * 1.2)
                        .frame(width: 26.22 * 1.2, height: 19.32 * 1.2)
                        .frame(width: 42.3, height: 28)
                        .contentShape(Rectangle())
                }
                .help("适应宽度")
                .accessibilityLabel("适应宽度")

                Spacer()
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)

            HStack(spacing: ReaderToolbarLayout.toolSpacing(for: width)) {
                annotationToolButton(.pen) {
                    PenToolIconView(isSelected: selectedAnnotationTool == .pen)
                }

                annotationToolButton(.highlighter) {
                    HighlighterToolIconView(isSelected: selectedAnnotationTool == .highlighter)
                }

                annotationToolButton(.eraser) {
                    EraserToolIconView(isSelected: selectedAnnotationTool == .eraser)
                }

                annotationToolButton(.textBox) {
                    TextBoxToolIconView(isSelected: selectedAnnotationTool == .textBox)
                }

                annotationToolButton(.areaSnapshot) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .stroke(ReaderToolbarPalette.toolIcon(isSelected: selectedAnnotationTool == .areaSnapshot),
                                style: StrokeStyle(lineWidth: 2.56, dash: [3.5, 2.5]))
                        .frame(width: 27, height: 21)
                }
            }
            .position(x: ReaderToolbarLayout.toolCenter(for: width), y: ReaderToolbarLayout.height / 2)

            if showsSearchField {
                HStack {
                    Spacer()

                    SearchFieldView(
                        searchText: $searchText,
                        searchMode: $searchMode,
                        dismissSignal: dismissSignal
                    )
                        .frame(width: 214, height: 28)
                }
                .padding(.trailing, 14)
            }
        }
    }

    private var sidebarButton: some View {
        Button {
            toggleSidebar()
        } label: {
            SidebarToggleIcon(isActive: isSidebarVisible)
                .frame(width: 24, height: 24)
                .frame(width: 42, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSidebarVisible ? "隐藏侧边栏" : "显示侧边栏")
        .help(isSidebarVisible ? "隐藏侧边栏" : "显示侧边栏")

    }

    private func annotationToolButton<Icon: View>(
        _ tool: AnnotationTool,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button {
            toggleAnnotationTool(tool)
        } label: {
            icon()
                .frame(width: 33.06, height: 33.06)
                .frame(width: ReaderToolbarLayout.toolWidth, height: 38.76)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText(for: tool))
        .accessibilityLabel(helpText(for: tool))
    }

    private func helpText(for tool: AnnotationTool) -> String {
        switch tool {
        case .pen:
            return "笔"
        case .eraser:
            return "橡皮"
        case .highlighter:
            return "荧光笔"
        case .textBox:
            return "文本框"
        case .areaSnapshot:
            return "矩形套索"
        default:
            return ""
        }
    }

    private func toggleAnnotationTool(_ tool: AnnotationTool) {
        dismissSearch()
        selectedAnnotationTool = selectedAnnotationTool == tool ? .browse : tool
    }
}

struct OpenPDFIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let pageRect = CGRect(
            x: rect.minX + rect.width * 0.22,
            y: rect.minY + rect.height * 0.10,
            width: rect.width * 0.56,
            height: rect.height * 0.78
        )
        let foldSize = min(pageRect.width, pageRect.height) * 0.22

        path.move(to: CGPoint(x: pageRect.minX, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.minY + foldSize))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.maxY))
        path.addLine(to: CGPoint(x: pageRect.minX, y: pageRect.maxY))
        path.closeSubpath()

        path.move(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY + foldSize))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.minY + foldSize))
        return path
    }
}

private struct ZoomSymbolIcon: Shape {
    enum Kind {
        case minus
        case plus
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.midY))

        if kind == .plus {
            path.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.18))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18))
        }

        return path
    }
}

private struct FitWidthIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let sideInset = rect.width * 0.10
        let arrowInset = rect.width * 0.26
        let centerY = rect.midY
        let topY = rect.minY + rect.height * 0.16
        let bottomY = rect.maxY - rect.height * 0.16

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + sideInset, y: topY))
        path.addLine(to: CGPoint(x: rect.minX + sideInset, y: bottomY))
        path.move(to: CGPoint(x: rect.maxX - sideInset, y: topY))
        path.addLine(to: CGPoint(x: rect.maxX - sideInset, y: bottomY))

        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))

        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.minX + arrowInset + rect.width * 0.09, y: centerY - rect.height * 0.13))
        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.minX + arrowInset + rect.width * 0.09, y: centerY + rect.height * 0.13))

        path.move(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset - rect.width * 0.09, y: centerY - rect.height * 0.13))
        path.move(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset - rect.width * 0.09, y: centerY + rect.height * 0.13))
        return path
    }
}

private struct SearchFieldView: View {
    @Binding var searchText: String
    @Binding var searchMode: PDFSearchMode
    let dismissSignal: Int

    @FocusState private var isSearchFocused: Bool

    private static let modeIndicator: NSImage = {
        let image = NSImage(size: NSSize(width: 12, height: 15), flipped: false) { rect in
            let triangle = NSBezierPath()
            triangle.move(to: NSPoint(x: rect.midX - 5.25, y: rect.midY + 2.25))
            triangle.line(to: NSPoint(x: rect.midX + 5.25, y: rect.midY + 2.25))
            triangle.line(to: NSPoint(x: rect.midX, y: rect.midY - 2.25))
            triangle.close()
            NSColor.secondaryLabelColor.withAlphaComponent(0.38).setFill()
            triangle.fill()
            return true
        }
        image.isTemplate = false
        return image
    }()

    var body: some View {
        HStack(spacing: 7) {
            HStack(spacing: 0) {
                SearchMagnifierIcon()
                    .stroke(Color.primary.opacity(0.48), lineWidth: 1.4)
                    .frame(width: 14, height: 14)
                Menu {
                    Picker("搜索模式", selection: $searchMode) {
                        ForEach(PDFSearchMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(nsImage: Self.modeIndicator)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("搜索模式")
                .accessibilityValue(searchMode.title)
                .help(searchMode.title)
            }

            TextField("", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(.primary.opacity(0.86))
                .focused($isSearchFocused)
                .lineLimit(1)

            ZStack {
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        isSearchFocused = true
                    } label: {
                        SearchClearIcon()
                            .stroke(Color.primary.opacity(0.54), lineWidth: 1.35)
                            .frame(width: 9.5, height: 9.5)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 18, height: 22)
        }
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.white.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture {
            isSearchFocused = true
        }
        .onChange(of: dismissSignal) { _, _ in
            isSearchFocused = false
        }
    }
}

private struct SearchMagnifierIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) * 0.32
        let center = CGPoint(
            x: rect.minX + rect.width * 0.43,
            y: rect.minY + rect.height * 0.43
        )
        var path = Path()
        path.addEllipse(
            in: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
        path.move(
            to: CGPoint(
                x: center.x + radius * 0.68,
                y: center.y + radius * 0.68
            )
        )
        path.addLine(
            to: CGPoint(
                x: rect.maxX - rect.width * 0.12,
                y: rect.maxY - rect.height * 0.12
            )
        )
        return path
    }
}

private struct SearchClearIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

private struct SidebarToggleIcon: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.primary.opacity(isActive ? 0.88 : 0.72), lineWidth: 1.3)

            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.primary.opacity(isActive ? 0.72 : 0.46))
                    .frame(width: 7)

                Spacer()
            }
            .padding(4)
        }
    }
}
