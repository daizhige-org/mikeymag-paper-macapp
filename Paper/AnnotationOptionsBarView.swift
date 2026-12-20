//
//  AnnotationOptionsBarView.swift
//  Paper
//

import SwiftUI
import AppKit

struct AnnotationOptionsBarView: View {
    let selectedAnnotationTool: AnnotationTool

    @Binding var penStyle: AnnotationStyle
    @Binding var penColorSlots: [NSColor]
    @Binding var penLineWidths: [CGFloat]
    @Binding var highlighterStyle: AnnotationStyle
    @Binding var highlighterColorSlots: [NSColor]
    @Binding var highlighterLineWidths: [CGFloat]
    @Binding var selectedHighlighterColorIndex: Int
    @Binding var selectedHighlighterLineWidthIndex: Int
    @Binding var selectedHighlighterMode: PenMode
    @Binding var highlighterOpacity: CGFloat
    @Binding var textBoxStyle: TextBoxStyle
    @Binding var textBoxColorSlots: [NSColor]
    @Binding var selectedTextBoxColorIndex: Int
    @Binding var textBoxFontSize: CGFloat
    let applyTextFormatting: (TextAnnotationFormattingAction) -> Void
    @Binding var selectedPenColorIndex: Int
    @Binding var selectedPenLineWidthIndex: Int
    @Binding var selectedPenMode: PenMode
    @Binding var selectedGeometricShape: GeometricShape
    @Binding var eraserStyle: EraserStyle
    @Binding var eraserDiameters: [CGFloat]
    @Binding var selectedEraserDiameterIndex: Int

    let onSettingsChanged: () -> Void
    let suppressNextPDFClick: () -> Void

    @State private var colorPickerHue: CGFloat = 0
    @State private var colorPickerSaturation: CGFloat = 1
    @State private var colorPickerBrightness: CGFloat = 1
    @State private var activeColorPickerIndex: Int?
    @State private var activeHighlighterColorPickerIndex: Int?
    @State private var activeTextBoxColorPickerIndex: Int?
    @State private var activeLineWidthPopoverIndex: Int?
    @State private var activeHighlighterLineWidthPopoverIndex: Int?
    @State private var activeEraserDiameterPopoverIndex: Int?
    @State private var isShowingGeometricShapePopover: Bool = false
    @State private var isShowingHighlighterOpacityPopover: Bool = false
    @State private var isShowingTextFillColorPopover = false
    @State private var isShowingTextFillOpacityPopover = false

    var body: some View {
        if selectedAnnotationTool.showsOptionsBar {
            HStack(spacing: 14.4) {
                switch selectedAnnotationTool {
                case .pen:
                    penOptionsView

                case .eraser:
                    eraserOptionsView

                case .highlighter:
                    highlighterOptionsView

                case .textBox:
                    textBoxOptionsView

                default:
                    EmptyView()
                }
            }
            .frame(height: 47)
            .padding(.horizontal, 21.6)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 8.4,
                    bottomTrailingRadius: 8.4,
                    topTrailingRadius: 0
                )
                .fill(Color(nsColor: NSColor(name: nil) { appearance in
                    let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    return NSColor(srgbRed: dark ? 0.22 : 0.91, green: dark ? 0.22 : 0.91,
                                   blue: dark ? 0.22 : 0.91, alpha: 1)
                }))
            )
            .background(TextAnnotationFormattingRegion())
            .frame(maxWidth: .infinity)
        }
    }

    private var eraserOptionsView: some View {
        HStack(spacing: 14.4) {
            HStack(spacing: 11.5) {
                ForEach(eraserDiameters.indices, id: \.self) { index in
                    eraserDiameterDot(index: index)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.4)

            HStack(spacing: 10) {
                eraserModeButton(.wholeStroke)
                eraserModeButton(.partial)
            }
        }
    }

    private var penOptionsView: some View {
        HStack(spacing: 12.2) {
            ForEach(penColorSlots.indices, id: \.self) { index in
                colorDot(index: index)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            HStack(spacing: 5.85) {
                ForEach(0..<3, id: \.self) { index in
                    lineWidthDot(index: index)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            HStack(spacing: 8.5) {
                penModeButton(.freehand)
                penModeButton(.textUnderline)
                penModeButton(.geometricShape)
                penModeButton(.laserPointer)
            }
        }
    }

    private var highlighterOptionsView: some View {
        HStack(spacing: 12.2) {
            HStack(spacing: 10.4) {
                ForEach(highlighterColorSlots.indices, id: \.self) { index in
                    highlighterColorDot(index: index)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            HStack(spacing: 5.85) {
                highlighterLineWidthDot(index: 0)
                highlighterLineWidthDot(index: 1)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            HStack(spacing: 8.5) {
                highlighterModeButton(.freehand)
                highlighterModeButton(.textUnderline)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            highlighterOpacityButton
        }
    }

    private var textBoxOptionsView: some View {
        HStack(spacing: 12.2) {
            HStack(spacing: 10.4) {
                ForEach(textBoxColorSlots.indices, id: \.self) { index in
                    textBoxColorDot(index: index)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.0)

            HStack(spacing: 6) {
                textBoxFontSizeStepButton(step: -1, symbol: "minus")
                Text("\(Int(textBoxFontSize))")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .frame(width: 24, height: 28.8)
                textBoxFontSizeStepButton(step: 1, symbol: "plus")
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2)

            textFillColorButton
            textFillOpacityButton
        }
    }

    private var textFillColorButton: some View {
        Button {
            let color = textBoxStyle.fill.color.usingColorSpace(.deviceRGB) ?? .white
            var alpha: CGFloat = 0
            color.getHue(&colorPickerHue, saturation: &colorPickerSaturation,
                         brightness: &colorPickerBrightness, alpha: &alpha)
            suppressNextPDFClick()
            isShowingTextFillColorPopover = true
        } label: {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(nsColor: textBoxStyle.fill.color))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.primary.opacity(0.46), lineWidth: 1))
                .frame(width: 25, height: 18)
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("文本框填充颜色")
        .popover(isPresented: $isShowingTextFillColorPopover, arrowEdge: .bottom) {
            PenColorPickerPopover(hue: $colorPickerHue, saturation: $colorPickerSaturation,
                brightness: $colorPickerBrightness, selectedColor: selectedPickerColor,
                updateColor: {
                    textBoxStyle.fill = TextAnnotationFill(color: selectedPickerColor, opacity: textBoxStyle.fill.clampedOpacity)
                    applyTextFormatting(.fillColor(textBoxStyle.fill.color))
                    suppressNextPDFClick()
                    onSettingsChanged()
                }, onEditingChanged: { editing in
                    applyTextFormatting(editing ? .beginColorChange : .endColorChange)
                })
        }
    }

    private var textFillOpacityButton: some View {
        Button {
            suppressNextPDFClick()
            isShowingTextFillOpacityPopover = true
        } label: {
            CheckerboardView()
                .overlay(Color(nsColor: textBoxStyle.fill.color).opacity(textBoxStyle.fill.clampedOpacity))
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.primary.opacity(0.46), lineWidth: 1))
                .frame(width: 25, height: 18)
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("文本框填充不透明度")
        .popover(isPresented: $isShowingTextFillOpacityPopover, arrowEdge: .bottom) {
            HighlighterOpacityPickerPopover(
                opacity: Binding(get: { textBoxStyle.fill.clampedOpacity }, set: { textBoxStyle.fill.opacity = $0 }),
                color: Color(nsColor: textBoxStyle.fill.color),
                updateOpacity: {
                    applyTextFormatting(.fillOpacity(textBoxStyle.fill.clampedOpacity))
                    suppressNextPDFClick()
                    onSettingsChanged()
                }, onEditingChanged: { editing in
                    applyTextFormatting(editing ? .beginColorChange : .endColorChange)
                }, rectangularPreview: true
            )
        }
    }

    private func eraserDiameterDot(index: Int) -> some View {
        Button {
            if selectedEraserDiameterIndex == index {
                suppressNextPDFClick()
                activeEraserDiameterPopoverIndex = index
            } else {
                selectEraserDiameter(index)
            }
        } label: {
            Circle()
                .stroke(
                    Color.primary.opacity(selectedEraserDiameterIndex == index ? 0.86 : 0.62),
                    lineWidth: selectedEraserDiameterIndex == index ? 1.8 : 0.8
                )
                .frame(
                    width: eraserDiameterDotSize(for: index),
                    height: eraserDiameterDotSize(for: index)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { activeEraserDiameterPopoverIndex == index },
                set: { isPresented in
                    if !isPresented, activeEraserDiameterPopoverIndex == index {
                        activeEraserDiameterPopoverIndex = nil
                    }
                }
            ),
            arrowEdge: .top
        ) {
            EraserDiameterPickerPopover(
                diameter: Binding(
                    get: { eraserDiameter(for: index) },
                    set: { newDiameter in
                        setEraserDiameter(newDiameter, for: index)
                    }
                ),
                updateDiameter: {
                    eraserStyle.diameter = eraserDiameter(for: selectedEraserDiameterIndex)
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private func eraserModeButton(_ mode: EraserMode) -> some View {
        Button {
            eraserStyle.mode = mode
            onSettingsChanged()
        } label: {
            EraserModeIconView(
                mode: mode,
                isSelected: eraserStyle.mode == mode
            )
            .frame(width: 28.8, height: 28.8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode == .wholeStroke ? "整条擦除" : "局部擦除")
    }

    private func eraserDiameterDotSize(for index: Int) -> CGFloat {
        guard eraserDiameters.indices.contains(index) else {
            return 8
        }

        return eraserDiameters[index] * 1.6
    }

    private func selectEraserDiameter(_ index: Int) {
        selectedEraserDiameterIndex = index
        eraserStyle.diameter = eraserDiameter(for: index)
        onSettingsChanged()
    }

    private func eraserDiameter(for index: Int) -> CGFloat {
        guard eraserDiameters.indices.contains(index) else {
            return EraserStyle.defaultDiameters[index]
        }

        return eraserDiameters[index]
    }

    private func setEraserDiameter(_ diameter: CGFloat, for index: Int) {
        guard eraserDiameters.indices.contains(index) else {
            return
        }

        eraserDiameters[index] = min(max(diameter, 3), 16.8)
    }

    private func colorDot(index: Int) -> some View {
        Button {
            if selectedPenColorIndex == index {
                prepareColorPickerFromSelectedSlot()
                suppressNextPDFClick()
                activeColorPickerIndex = index
            } else {
                selectPenColor(index)
            }
        } label: {
            Circle()
                .fill(Color(nsColor: penColorSlots[index]))
                .frame(
                    width: selectedPenColorIndex == index ? 24 : 17.3,
                    height: selectedPenColorIndex == index ? 24 : 17.3
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { activeColorPickerIndex == index },
                set: { isPresented in
                    if !isPresented, activeColorPickerIndex == index {
                        activeColorPickerIndex = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            PenColorPickerPopover(
                hue: $colorPickerHue,
                saturation: $colorPickerSaturation,
                brightness: $colorPickerBrightness,
                selectedColor: selectedPickerColor,
                updateColor: {
                    applyPickerColor()
                    suppressNextPDFClick()
                }
            )
        }
    }

    private func colorSlotIndexForPicker() -> Int {
        if let activeColorPickerIndex,
           penColorSlots.indices.contains(activeColorPickerIndex) {
            return activeColorPickerIndex
        }

        return selectedPenColorIndex
    }

    private func highlighterColorDot(index: Int) -> some View {
        Button {
            if selectedHighlighterColorIndex == index {
                prepareColorPickerFromHighlighterSlot(index)
                suppressNextPDFClick()
                activeHighlighterColorPickerIndex = index
            } else {
                selectHighlighterColor(index)
            }
        } label: {
            Circle()
                .fill(Color(nsColor: highlighterColorSlots[index]).opacity(0.72))
                .frame(
                    width: selectedHighlighterColorIndex == index ? 24 : 17.3,
                    height: selectedHighlighterColorIndex == index ? 24 : 17.3
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("荧光笔颜色")
        .popover(
            isPresented: Binding(
                get: { activeHighlighterColorPickerIndex == index },
                set: { isPresented in
                    if !isPresented, activeHighlighterColorPickerIndex == index {
                        activeHighlighterColorPickerIndex = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            PenColorPickerPopover(
                hue: $colorPickerHue,
                saturation: $colorPickerSaturation,
                brightness: $colorPickerBrightness,
                selectedColor: selectedPickerColor,
                updateColor: {
                    applyHighlighterPickerColor()
                    suppressNextPDFClick()
                }
            )
        }
    }

    private func highlighterLineWidthDot(index: Int) -> some View {
        Button {
            if selectedHighlighterLineWidthIndex == index {
                suppressNextPDFClick()
                activeHighlighterLineWidthPopoverIndex = index
            } else {
                selectHighlighterLineWidth(index)
            }
        } label: {
            Circle()
                .fill(Color.primary.opacity(selectedHighlighterLineWidthIndex == index ? 0.86 : 0.62))
                .frame(
                    width: highlighterLineWidthDotDiameter(for: index),
                    height: highlighterLineWidthDotDiameter(for: index)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("荧光笔粗细")
        .popover(
            isPresented: Binding(
                get: { activeHighlighterLineWidthPopoverIndex == index },
                set: { isPresented in
                    if !isPresented, activeHighlighterLineWidthPopoverIndex == index {
                        activeHighlighterLineWidthPopoverIndex = nil
                    }
                }
            ),
            arrowEdge: .top
        ) {
            HighlighterLineWidthPickerPopover(
                lineWidth: Binding(
                    get: { highlighterLineWidth(for: index) },
                    set: { newLineWidth in
                        setHighlighterLineWidth(newLineWidth, for: index)
                    }
                ),
                updateLineWidth: {
                    updateHighlighterLineWidth()
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private func highlighterModeButton(_ mode: PenMode) -> some View {
        Button {
            selectedHighlighterMode = mode
            onSettingsChanged()
        } label: {
            PenModeIconView(
                mode: mode,
                isSelected: selectedHighlighterMode == mode,
                strokeScale: 1.44
            )
            .frame(width: 28.8, height: 28.8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode == .freehand ? "荧光笔自由绘制" : "荧光笔文字下划线")
    }

    private var highlighterOpacityButton: some View {
        Button {
            suppressNextPDFClick()
            isShowingHighlighterOpacityPopover = true
        } label: {
            HighlighterOpacityIconView(
                color: currentHighlighterDisplayColor,
                opacity: highlighterOpacity
            )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("荧光笔透明度")
        .popover(
            isPresented: $isShowingHighlighterOpacityPopover,
            arrowEdge: .top
        ) {
            HighlighterOpacityPickerPopover(
                opacity: $highlighterOpacity,
                color: currentHighlighterDisplayColor,
                updateOpacity: {
                    updateHighlighterStyle()
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private func textBoxColorDot(index: Int) -> some View {
        Button {
            applyTextFormatting(.color(textBoxColorSlots[index]))
            if selectedTextBoxColorIndex == index {
                prepareColorPickerFromTextBoxSlot(index)
                suppressNextPDFClick()
                activeTextBoxColorPickerIndex = index
            } else {
                selectTextBoxColor(index)
            }
        } label: {
            Circle()
                .fill(Color(nsColor: textBoxColorSlots[index]))
                .frame(
                    width: selectedTextBoxColorIndex == index ? 24 : 17.3,
                    height: selectedTextBoxColorIndex == index ? 24 : 17.3
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("文本颜色")
        .popover(
            isPresented: Binding(
                get: { activeTextBoxColorPickerIndex == index },
                set: { isPresented in
                    if !isPresented, activeTextBoxColorPickerIndex == index {
                        activeTextBoxColorPickerIndex = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            PenColorPickerPopover(
                hue: $colorPickerHue,
                saturation: $colorPickerSaturation,
                brightness: $colorPickerBrightness,
                selectedColor: selectedPickerColor,
                updateColor: {
                    applyTextBoxPickerColor()
                    suppressNextPDFClick()
                },
                onEditingChanged: { editing in
                    applyTextFormatting(editing ? .beginColorChange : .endColorChange)
                }
            )
        }
    }

    private func textBoxFontSizeStepButton(step: Int, symbol: String) -> some View {
        Button {
            textBoxFontSize = TextBoxStyle.clampedFontSize(textBoxFontSize + CGFloat(step))
            updateTextBoxStyle()
            applyTextFormatting(.changeFontSize(step))
            onSettingsChanged()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.7))
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(step > 0 ? "增大整段文字字号" : "减小整段文字字号")
        .accessibilityLabel(step > 0 ? "增大文字字号" : "减小文字字号")
        .disabled(step > 0 ? textBoxFontSize >= TextBoxStyle.fontSizeRange.upperBound : textBoxFontSize <= TextBoxStyle.fontSizeRange.lowerBound)
    }

    private func lineWidthDot(index: Int) -> some View {
        Button {
            if selectedPenLineWidthIndex == index {
                suppressNextPDFClick()
                activeLineWidthPopoverIndex = index
            } else {
                selectPenLineWidth(index)
            }
        } label: {
            Circle()
                .fill(Color.primary.opacity(selectedPenLineWidthIndex == index ? 0.78 : 0.42))
                .frame(
                    width: lineWidthDotDiameter(for: index),
                    height: lineWidthDotDiameter(for: index)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { activeLineWidthPopoverIndex == index },
                set: { isPresented in
                    if !isPresented, activeLineWidthPopoverIndex == index {
                        activeLineWidthPopoverIndex = nil
                    }
                }
            ),
            arrowEdge: .top
        ) {
            LineWidthPickerPopover(
                lineWidth: Binding(
                    get: { lineWidth(for: index) },
                    set: { newLineWidth in
                        setLineWidth(newLineWidth, for: index)
                    }
                ),
                updateLineWidth: {
                    updatePenLineWidth()
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private var selectedPickerColor: NSColor {
        NSColor(
            calibratedHue: colorPickerHue,
            saturation: colorPickerSaturation,
            brightness: colorPickerBrightness,
            alpha: 1
        )
    }

    private func selectPenColor(_ index: Int) {
        selectedPenColorIndex = index
        updatePenColor()
        onSettingsChanged()
    }

    private func updatePenColor() {
        guard penColorSlots.indices.contains(selectedPenColorIndex) else {
            return
        }

        penStyle.color = penColorSlots[selectedPenColorIndex]
    }

    private func updatePenLineWidth() {
        guard penLineWidths.indices.contains(selectedPenLineWidthIndex) else {
            return
        }

        penStyle.lineWidth = penLineWidths[selectedPenLineWidthIndex]
    }

    private func selectHighlighterColor(_ index: Int) {
        selectedHighlighterColorIndex = index
        updateHighlighterStyle()
        onSettingsChanged()
    }

    private func selectHighlighterLineWidth(_ index: Int) {
        selectedHighlighterLineWidthIndex = index
        updateHighlighterLineWidth()
        onSettingsChanged()
    }

    private func updateHighlighterStyle() {
        guard highlighterColorSlots.indices.contains(selectedHighlighterColorIndex),
              highlighterLineWidths.indices.contains(selectedHighlighterLineWidthIndex) else {
            return
        }

        highlighterStyle = AnnotationStyle(
            color: highlighterColorSlots[selectedHighlighterColorIndex].withAlphaComponent(highlighterOpacity),
            lineWidth: highlighterLineWidths[selectedHighlighterLineWidthIndex]
        )
    }

    private func updateHighlighterLineWidth() {
        guard highlighterLineWidths.indices.contains(selectedHighlighterLineWidthIndex) else {
            return
        }

        updateHighlighterStyle()
    }

    private func selectTextBoxColor(_ index: Int) {
        selectedTextBoxColorIndex = index
        updateTextBoxStyle()
        onSettingsChanged()
    }

    private func updateTextBoxStyle() {
        guard textBoxColorSlots.indices.contains(selectedTextBoxColorIndex) else {
            return
        }

        textBoxFontSize = TextBoxStyle.clampedFontSize(textBoxFontSize)
        textBoxStyle = TextBoxStyle(
            color: textBoxColorSlots[selectedTextBoxColorIndex],
            fontSize: textBoxFontSize,
            fill: textBoxStyle.fill
        )
    }

    private var currentHighlighterDisplayColor: Color {
        guard highlighterColorSlots.indices.contains(selectedHighlighterColorIndex) else {
            return Color(nsColor: AnnotationStyle.defaultHighlighterColorSlots[0])
        }

        return Color(nsColor: highlighterColorSlots[selectedHighlighterColorIndex])
    }

    private func selectPenLineWidth(_ index: Int) {
        selectedPenLineWidthIndex = index
        updatePenLineWidth()
        onSettingsChanged()
    }

    private func lineWidth(for index: Int) -> CGFloat {
        guard penLineWidths.indices.contains(index) else {
            return AnnotationStyle.defaultPenLineWidths[index]
        }

        return penLineWidths[index]
    }

    private func setLineWidth(_ lineWidth: CGFloat, for index: Int) {
        guard penLineWidths.indices.contains(index) else {
            return
        }

        penLineWidths[index] = min(max(lineWidth, 0.2), 5)
    }

    private func highlighterLineWidth(for index: Int) -> CGFloat {
        guard highlighterLineWidths.indices.contains(index) else {
            return AnnotationStyle.defaultHighlighterLineWidths[min(index, AnnotationStyle.defaultHighlighterLineWidths.count - 1)]
        }

        return highlighterLineWidths[index]
    }

    private func setHighlighterLineWidth(_ lineWidth: CGFloat, for index: Int) {
        guard highlighterLineWidths.indices.contains(index) else {
            return
        }

        highlighterLineWidths[index] = min(max(lineWidth, 1.2), 18)
    }

    private func lineWidthDotDiameter(for index: Int) -> CGFloat {
        let sortedIndexes = penLineWidths.indices.sorted { firstIndex, secondIndex in
            let firstWidth = lineWidth(for: firstIndex)
            let secondWidth = lineWidth(for: secondIndex)

            if firstWidth == secondWidth {
                return firstIndex < secondIndex
            }

            return firstWidth < secondWidth
        }

        guard let rank = sortedIndexes.firstIndex(of: index) else {
            return 2
        }

        return [CGFloat(8), 13.5, 19][rank]
    }

    private func highlighterLineWidthDotDiameter(for index: Int) -> CGFloat {
        let sortedIndexes = highlighterLineWidths.indices.sorted { firstIndex, secondIndex in
            let firstWidth = highlighterLineWidth(for: firstIndex)
            let secondWidth = highlighterLineWidth(for: secondIndex)

            if firstWidth == secondWidth {
                return firstIndex < secondIndex
            }

            return firstWidth < secondWidth
        }

        guard let rank = sortedIndexes.firstIndex(of: index) else {
            return 13.5
        }

        return [CGFloat(13.5), 19][rank]
    }

    private func penModeButton(_ mode: PenMode) -> some View {
        Button {
            if mode == .geometricShape {
                selectedPenMode = mode
                suppressNextPDFClick()
                isShowingGeometricShapePopover = true
                onSettingsChanged()
            } else {
                selectedPenMode = mode
                isShowingGeometricShapePopover = false
                onSettingsChanged()
            }
        } label: {
            PenModeIconView(
                mode: mode,
                isSelected: selectedPenMode == mode
            )
            .frame(width: 28.8, height: 28.8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText(for: mode))
        .accessibilityLabel(helpText(for: mode))
        .popover(
            isPresented: Binding(
                get: { mode == .geometricShape && isShowingGeometricShapePopover },
                set: { isPresented in
                    if !isPresented {
                        isShowingGeometricShapePopover = false
                    }
                }
            ),
            arrowEdge: .top
        ) {
            GeometricShapePickerPopover(
                selectedShape: $selectedGeometricShape,
                selectShape: { shape in
                    selectedGeometricShape = shape
                    selectedPenMode = .geometricShape
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private func helpText(for mode: PenMode) -> String {
        switch mode {
        case .freehand:
            return "自由绘制"

        case .textUnderline:
            return "文字下划线"

        case .geometricShape:
            return "几何图形"

        case .laserPointer:
            return "激光笔"
        }
    }

    private func interpolate(value: CGFloat, from input: ClosedRange<CGFloat>, to output: ClosedRange<CGFloat>) -> CGFloat {
        let progress = (value - input.lowerBound) / (input.upperBound - input.lowerBound)
        return output.lowerBound + progress * (output.upperBound - output.lowerBound)
    }

    private func prepareColorPickerFromSelectedSlot() {
        let colorIndex = colorSlotIndexForPicker()

        guard penColorSlots.indices.contains(colorIndex) else {
            return
        }

        let color = penColorSlots[colorIndex].usingColorSpace(.deviceRGB) ?? .systemRed
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        colorPickerHue = hue
        colorPickerSaturation = saturation
        colorPickerBrightness = brightness
    }

    private func prepareColorPickerFromHighlighterSlot(_ index: Int) {
        guard highlighterColorSlots.indices.contains(index) else {
            return
        }

        let color = highlighterColorSlots[index].usingColorSpace(.deviceRGB) ?? .systemYellow
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        colorPickerHue = hue
        colorPickerSaturation = saturation
        colorPickerBrightness = brightness
    }

    private func prepareColorPickerFromTextBoxSlot(_ index: Int) {
        guard textBoxColorSlots.indices.contains(index) else {
            return
        }

        let color = textBoxColorSlots[index].usingColorSpace(.deviceRGB) ?? .systemRed
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        colorPickerHue = hue
        colorPickerSaturation = saturation
        colorPickerBrightness = brightness
    }

    private func applyPickerColor() {
        let colorIndex = colorSlotIndexForPicker()

        guard penColorSlots.indices.contains(colorIndex) else {
            return
        }

        penColorSlots[colorIndex] = selectedPickerColor
        updatePenColor()
        suppressNextPDFClick()
        onSettingsChanged()
    }

    private func applyHighlighterPickerColor() {
        guard let activeHighlighterColorPickerIndex,
              highlighterColorSlots.indices.contains(activeHighlighterColorPickerIndex) else {
            return
        }

        highlighterColorSlots[activeHighlighterColorPickerIndex] = selectedPickerColor
        updateHighlighterStyle()
        suppressNextPDFClick()
        onSettingsChanged()
    }

    private func applyTextBoxPickerColor() {
        guard let activeTextBoxColorPickerIndex,
              textBoxColorSlots.indices.contains(activeTextBoxColorPickerIndex) else {
            return
        }

        textBoxColorSlots[activeTextBoxColorPickerIndex] = selectedPickerColor
        updateTextBoxStyle()
        applyTextFormatting(.color(selectedPickerColor))
        suppressNextPDFClick()
        onSettingsChanged()
    }
}

private struct TextAnnotationFormattingRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TextAnnotationFormattingRegionView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct PenModeIconView: View {
    let mode: PenMode
    let isSelected: Bool
    let strokeScale: CGFloat

    init(mode: PenMode, isSelected: Bool, strokeScale: CGFloat = 1) {
        self.mode = mode
        self.isSelected = isSelected
        self.strokeScale = strokeScale
    }

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = ReaderToolbarPalette.toolIcon(isSelected: isSelected)

            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isSelected ? Color.blue.opacity(0.10) : Color.clear)

                if mode == .freehand {
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.16, y: size * 0.56))
                        path.addCurve(
                            to: CGPoint(x: size * 0.82, y: size * 0.44),
                            control1: CGPoint(x: size * 0.32, y: size * 0.30),
                            control2: CGPoint(x: size * 0.58, y: size * 0.70)
                        )
                    }
                    .stroke(
                        color,
                        style: StrokeStyle(lineWidth: 2.2 * strokeScale, lineCap: .round, lineJoin: .round)
                    )
                } else if mode == .textUnderline {
                    Text("a")
                        .font(.system(size: size * 0.58, weight: .semibold, design: .serif))
                        .foregroundColor(color)
                        .position(x: size * 0.50, y: size * 0.42)

                    Path { path in
                        path.move(to: CGPoint(x: size * 0.24, y: size * 0.74))
                        path.addLine(to: CGPoint(x: size * 0.76, y: size * 0.74))
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.8 * strokeScale, lineCap: .round))
                } else if mode == .laserPointer {
                    Circle()
                        .fill(RadialGradient(colors: [.red.opacity(0.42), .red.opacity(0)],
                                             center: .center, startRadius: size * 0.10, endRadius: size * 0.35))
                        .frame(width: size * 0.70, height: size * 0.70)
                    Circle()
                        .fill(Color(nsColor: LaserPointerStyle.color))
                        .frame(width: size * 0.24, height: size * 0.24)
                } else {
                    RoundedRectangle(cornerRadius: size * 0.08)
                        .stroke(color, lineWidth: 1.7)
                        .frame(width: size * 0.42, height: size * 0.42)
                        .position(x: size * 0.42, y: size * 0.58)

                    Circle()
                        .stroke(color, lineWidth: 1.7)
                        .frame(width: size * 0.36, height: size * 0.36)
                        .position(x: size * 0.62, y: size * 0.38)
                }
            }
        }
    }
}

private struct GeometricShapePickerPopover: View {
    @Binding var selectedShape: GeometricShape

    let selectShape: (GeometricShape) -> Void

    private let shapes: [GeometricShape] = [
        .rectangle,
        .triangle,
        .ellipse,
        .arrow
    ]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(shapes.enumerated()), id: \.offset) { _, shape in
                Button {
                    selectShape(shape)
                } label: {
                    GeometricShapeIconView(
                        shape: shape,
                        isSelected: selectedShape == shape
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(helpText(for: shape))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(TextAnnotationFormattingRegion())
    }

    private func helpText(for shape: GeometricShape) -> String {
        switch shape {
        case .rectangle:
            return "矩形"

        case .triangle:
            return "三角形"

        case .ellipse:
            return "圆/椭圆"

        case .arrow:
            return "长箭头"
        }
    }
}

private struct GeometricShapeIconView: View {
    let shape: GeometricShape
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = ReaderToolbarPalette.toolIcon(isSelected: isSelected)

            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isSelected ? Color.blue.opacity(0.10) : Color.clear)

                switch shape {
                case .rectangle:
                    RoundedRectangle(cornerRadius: size * 0.06)
                        .stroke(color, lineWidth: 1.8)
                        .frame(width: size * 0.58, height: size * 0.42)

                case .triangle:
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.50, y: size * 0.20))
                        path.addLine(to: CGPoint(x: size * 0.78, y: size * 0.74))
                        path.addLine(to: CGPoint(x: size * 0.22, y: size * 0.74))
                        path.closeSubpath()
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))

                case .ellipse:
                    Ellipse()
                        .stroke(color, lineWidth: 1.8)
                        .frame(width: size * 0.62, height: size * 0.44)

                case .arrow:
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.20, y: size * 0.62))
                        path.addLine(to: CGPoint(x: size * 0.76, y: size * 0.34))
                        path.move(to: CGPoint(x: size * 0.60, y: size * 0.28))
                        path.addLine(to: CGPoint(x: size * 0.76, y: size * 0.34))
                        path.addLine(to: CGPoint(x: size * 0.70, y: size * 0.50))
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

private struct HighlighterOpacityIconView: View {
    let color: Color
    let opacity: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let circleSize = size * 0.66

            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.clear)

                CheckerboardView()
                    .clipShape(Circle())
                    .frame(width: circleSize, height: circleSize)
                    .overlay(
                        Circle()
                            .fill(color.opacity(opacity))
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.46), lineWidth: 1.2)
                    )
            }
        }
    }
}


private struct CheckerboardView: View {
    var body: some View {
        GeometryReader { geometry in
            let tile = max(geometry.size.width / 4, 1)

            Canvas { context, size in
                for row in 0..<4 {
                    for column in 0..<4 {
                        let isDark = (row + column).isMultiple(of: 2)
                        let rect = CGRect(
                            x: CGFloat(column) * tile,
                            y: CGFloat(row) * tile,
                            width: tile,
                            height: tile
                        )
                        var path = Path()
                        path.addRect(rect)
                        context.fill(
                            path,
                            with: .color(isDark ? Color.primary.opacity(0.18) : Color.white.opacity(0.92))
                        )
                    }
                }
            }
        }
    }
}

private struct PenColorPickerPopover: View {
    @Binding var hue: CGFloat
    @Binding var saturation: CGFloat
    @Binding var brightness: CGFloat

    let selectedColor: NSColor
    let updateColor: () -> Void
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ColorWheelControl(
                hue: $hue,
                saturation: $saturation,
                updateColor: updateColor,
                onEditingChanged: onEditingChanged
            )
            .frame(width: 190, height: 190)

            BrightnessSlider(
                brightness: $brightness,
                updateColor: updateColor,
                onEditingChanged: onEditingChanged
            )
            .frame(width: 190, height: 22)

            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: selectedColor))
                .frame(width: 34, height: 30)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 0.8)
                )
        }
        .padding(14)
        .background(TextAnnotationFormattingRegion())
        .onDisappear { onEditingChanged(false) }
    }
}

private struct HighlighterOpacityPickerPopover: View {
    @Binding var opacity: CGFloat

    let color: Color
    let updateOpacity: () -> Void
    var onEditingChanged: (Bool) -> Void = { _ in }
    var rectangularPreview = false

    var body: some View {
        HStack(spacing: 16.8) {
            HighlighterOpacitySlider(
                opacity: $opacity,
                color: color,
                updateOpacity: updateOpacity,
                onEditingChanged: onEditingChanged
            )
            .frame(width: 180, height: 40.8)

            if rectangularPreview {
                VStack(spacing: 4) {
                    CheckerboardView()
                        .overlay(color.opacity(opacity))
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.primary.opacity(0.36), lineWidth: 1))
                        .frame(width: 32, height: 22)
                    Text("\(Int((opacity * 100).rounded()))%")
                        .font(.system(size: 11).monospacedDigit())
                        .frame(width: 36)
                }
            } else {
                CheckerboardView()
                .clipShape(Circle())
                .frame(width: 30, height: 30)
                .overlay(
                    Circle()
                        .fill(color.opacity(opacity))
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.36), lineWidth: 1)
                )
                .frame(width: 36, height: 36)
            }
        }
        .padding(.horizontal, 16.8)
        .padding(.vertical, 14.4)
        .background(TextAnnotationFormattingRegion())
        .onDisappear { onEditingChanged(false) }
    }
}

private struct HighlighterOpacitySlider: View {
    @Binding var opacity: CGFloat

    let color: Color
    let updateOpacity: () -> Void
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var isEditing = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobDiameter: CGFloat = 19.8
            let knobRadius = knobDiameter / 2
            let usableWidth = max(width - knobDiameter, 1)
            let x = knobRadius + min(max(opacity, 0), 1) * usableWidth

            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [
                        color.opacity(0.12),
                        color.opacity(0.9)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 4.8)
                .clipShape(Capsule())
                .padding(.horizontal, knobRadius)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.28), lineWidth: 0.8)
                    )
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isEditing { isEditing = true; onEditingChanged(true) }
                        opacity = min(max((value.location.x - knobRadius) / usableWidth, 0), 1)
                        updateOpacity()
                    }
                    .onEnded { _ in isEditing = false; onEditingChanged(false) }
            )
        }
    }
}

struct BrightnessSlider: View {
    @Binding var brightness: CGFloat

    let updateColor: () -> Void
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var isEditing = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = (1 - brightness) * width

            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [.white, .black],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 6)
                .clipShape(Capsule())

                Circle()
                    .fill(Color.primary.opacity(0.7))
                    .frame(width: 7, height: 7)
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isEditing { isEditing = true; onEditingChanged(true) }
                        let normalized = min(max(value.location.x / width, 0), 1)
                        brightness = 1 - normalized
                        updateColor()
                    }
                    .onEnded { _ in isEditing = false; onEditingChanged(false) }
            )
        }
    }
}

private struct LineWidthPickerPopover: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        HStack(spacing: 16.8) {
            LineWidthSlider(
                lineWidth: $lineWidth,
                updateLineWidth: updateLineWidth
            )
            .frame(width: 180, height: 40.8)

            Circle()
                .fill(Color.primary.opacity(0.72))
                .frame(width: previewDiameter, height: previewDiameter)
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16.8)
        .padding(.vertical, 14.4)
        .background(TextAnnotationFormattingRegion())
    }

    private var previewDiameter: CGFloat {
        min(max(lineWidth * 4.8, 3.6), 24)
    }
}

private struct HighlighterLineWidthPickerPopover: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        HStack(spacing: 16.8) {
            HighlighterLineWidthSlider(
                lineWidth: $lineWidth,
                updateLineWidth: updateLineWidth
            )
            .frame(width: 180, height: 40.8)

            Circle()
                .fill(Color.primary.opacity(0.72))
                .frame(width: previewDiameter, height: previewDiameter)
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16.8)
        .padding(.vertical, 14.4)
        .background(TextAnnotationFormattingRegion())
    }

    private var previewDiameter: CGFloat {
        min(max(lineWidth * 2.4, 5), 28)
    }
}


private struct EraserModeIconView: View {
    let mode: EraserMode
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = ReaderToolbarPalette.toolIcon(isSelected: isSelected)

            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isSelected ? Color.blue.opacity(0.10) : Color.clear)

                if mode == .wholeStroke {
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.12, y: size * 0.62))
                        path.addCurve(
                            to: CGPoint(x: size * 0.88, y: size * 0.38),
                            control1: CGPoint(x: size * 0.34, y: size * 0.28),
                            control2: CGPoint(x: size * 0.64, y: size * 0.72)
                        )
                    }
                    .stroke(
                        color,
                        style: StrokeStyle(
                            lineWidth: 2.2,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )

                    Path { path in
                        path.move(to: CGPoint(x: size * 0.34, y: size * 0.30))
                        path.addLine(to: CGPoint(x: size * 0.66, y: size * 0.70))
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                } else {
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.12, y: size * 0.66))
                        path.addCurve(
                            to: CGPoint(x: size * 0.88, y: size * 0.34),
                            control1: CGPoint(x: size * 0.32, y: size * 0.16),
                            control2: CGPoint(x: size * 0.64, y: size * 0.84)
                        )
                    }
                    .stroke(
                        color,
                        style: StrokeStyle(
                            lineWidth: 2.2,
                            lineCap: .round,
                            lineJoin: .round,
                            dash: [4, 3]
                        )
                    )

                    Circle()
                        .stroke(color, lineWidth: 1.4)
                        .frame(width: size * 0.31, height: size * 0.31)
                        .position(x: size * 0.50, y: size * 0.50)
                }
            }
        }
    }
}

private struct EraserDiameterPickerPopover: View {
    @Binding var diameter: CGFloat

    let updateDiameter: () -> Void

    var body: some View {
        HStack(spacing: 16.8) {
            EraserDiameterSlider(
                diameter: $diameter,
                updateDiameter: updateDiameter
            )
            .frame(width: 180, height: 40.8)

            Circle()
                .stroke(Color.primary.opacity(0.72), lineWidth: 1.2)
                .frame(width: previewDiameter, height: previewDiameter)
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16.8)
        .padding(.vertical, 14.4)
        .background(TextAnnotationFormattingRegion())
    }

    private var previewDiameter: CGFloat {
        min(max(diameter * 1.8, 7), 33.6)
    }
}

private struct EraserDiameterSlider: View {
    @Binding var diameter: CGFloat

    let updateDiameter: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobDiameter: CGFloat = 19.8
            let knobRadius = knobDiameter / 2
            let usableWidth = max(width - knobDiameter, 1)
            let normalized = (diameter - 3) / (16.8 - 3)
            let x = knobRadius + min(max(normalized, 0), 1) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(height: 4.8)
                    .padding(.horizontal, knobRadius)

                Circle()
                    .fill(Color.clear)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.62), lineWidth: 1.2)
                    )
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalized = min(max((value.location.x - knobRadius) / usableWidth, 0), 1)
                        diameter = 3 + normalized * (16.8 - 3)
                        updateDiameter()
                    }
            )
        }
    }
}

private struct LineWidthSlider: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobDiameter: CGFloat = 19.8
            let knobRadius = knobDiameter / 2
            let usableWidth = max(width - knobDiameter, 1)
            let normalized = (lineWidth - 0.2) / (5 - 0.2)
            let x = knobRadius + min(max(normalized, 0), 1) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(height: 4.8)
                    .padding(.horizontal, knobRadius)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.28), lineWidth: 0.8)
                    )
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalized = min(max((value.location.x - knobRadius) / usableWidth, 0), 1)
                        lineWidth = 0.2 + normalized * (5 - 0.2)
                        updateLineWidth()
                    }
            )
        }
    }
}

private struct HighlighterLineWidthSlider: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobDiameter: CGFloat = 19.8
            let knobRadius = knobDiameter / 2
            let usableWidth = max(width - knobDiameter, 1)
            let normalized = (lineWidth - 1.2) / (18 - 1.2)
            let x = knobRadius + min(max(normalized, 0), 1) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(height: 4.8)
                    .padding(.horizontal, knobRadius)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.28), lineWidth: 0.8)
                    )
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalized = min(max((value.location.x - knobRadius) / usableWidth, 0), 1)
                        lineWidth = 1.2 + normalized * (18 - 1.2)
                        updateLineWidth()
                    }
            )
        }
    }
}


struct ColorWheelControl: View {
    @Binding var hue: CGFloat
    @Binding var saturation: CGFloat

    let updateColor: () -> Void
    var onEditingChanged: (Bool) -> Void = { _ in }
    @State private var isEditing = false

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let radius = size / 2
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)

            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .overlay(
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [.white, .white.opacity(0)],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: radius
                                )
                            )
                    )

                Circle()
                    .stroke(Color.primary.opacity(0.55), lineWidth: 1)
                    .frame(width: 11, height: 11)
                    .position(selectorPosition(center: center, radius: radius))
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isEditing { isEditing = true; onEditingChanged(true) }
                        updateSelection(
                            at: value.location,
                            center: center,
                            radius: radius
                        )
                    }
                    .onEnded { _ in isEditing = false; onEditingChanged(false) }
            )
        }
    }

    private func selectorPosition(center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = hue * 2 * .pi
        let distance = saturation * radius

        return CGPoint(
            x: center.x + cos(angle) * distance,
            y: center.y + sin(angle) * distance
        )
    }

    private func updateSelection(at location: CGPoint, center: CGPoint, radius: CGFloat) {
        let dx = location.x - center.x
        let dy = location.y - center.y
        let distance = min(sqrt(dx * dx + dy * dy), radius)
        var angle = atan2(dy, dx) / (2 * .pi)

        if angle < 0 {
            angle += 1
        }

        hue = angle
        saturation = distance / radius
        updateColor()
    }
}
