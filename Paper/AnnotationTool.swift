//
//  AnnotationTool.swift
//  Paper
//

import AppKit

enum AnnotationTool: String, CaseIterable, Identifiable {
    case browse
    case pen
    case eraser
    case highlighter
    case underline
    case selectionHighlight
    case strikeThrough
    case rectangle
    case textBox
    case areaSnapshot

    var id: String {
        rawValue
    }

    var showsOptionsBar: Bool {
        self != .browse && self != .areaSnapshot
    }
}

struct AnnotationStyle {
    var color: NSColor
    var lineWidth: CGFloat

    static let defaultPen = AnnotationStyle(
        color: .systemRed,
        lineWidth: 1.2
    )

    static let defaultPenColorSlots: [NSColor] = [
        .systemRed,
        .systemGreen,
        .black,
        .systemBlue
    ]

    static let defaultPenLineWidths: [CGFloat] = [
        1.2,
        2.4,
        3.2
    ]

    static let defaultHighlighter = AnnotationStyle(
        color: NSColor.systemYellow.withAlphaComponent(0.35),
        lineWidth: 4.8
    )

    static let defaultHighlighterColorSlots: [NSColor] = [
        .systemYellow,
        .systemGreen,
        .systemPink
    ]

    static let defaultHighlighterLineWidths: [CGFloat] = [
        4.8,
        18
    ]
}

struct TextBoxStyle {
    var color: NSColor
    var fontSize: CGFloat
    var fill: TextAnnotationFill = .transparent

    static let defaultColorSlots: [NSColor] = [
        .black,
        .systemRed,
        .systemBlue
    ]

    static let defaultStyle = TextBoxStyle(
        color: .black,
        fontSize: 12
    )

    static let fontSizeRange: ClosedRange<CGFloat> = 6...96

    static func clampedFontSize(_ size: CGFloat) -> CGFloat {
        min(max(size.rounded(), fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }
}

struct TextAnnotationFill: Equatable, Codable {
    var color: NSColor = .white
    var opacity: CGFloat = 0

    static let transparent = TextAnnotationFill()
    var clampedOpacity: CGFloat { opacity.isFinite ? min(max(opacity, 0), 1) : 0 }
    var displayColor: NSColor { color.withAlphaComponent(clampedOpacity) }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.color.isEqual(rhs.color) && lhs.clampedOpacity == rhs.clampedOpacity
    }

    private enum CodingKeys: String, CodingKey { case red, green, blue, opacity }

    init(color: NSColor = .white, opacity: CGFloat = 0) {
        let rgb = color.usingColorSpace(.sRGB) ?? .white.usingColorSpace(.sRGB)!
        func component(_ value: CGFloat) -> CGFloat { value.isFinite ? min(max(value, 0), 1) : 0 }
        self.color = NSColor(srgbRed: component(rgb.redComponent), green: component(rgb.greenComponent),
                            blue: component(rgb.blueComponent), alpha: 1)
        self.opacity = opacity.isFinite ? min(max(opacity, 0), 1) : 0
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let r = try values.decode(Double.self, forKey: .red)
        let g = try values.decode(Double.self, forKey: .green)
        let b = try values.decode(Double.self, forKey: .blue)
        let alpha = try values.decode(Double.self, forKey: .opacity)
        guard [r, g, b, alpha].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw DecodingError.dataCorruptedError(forKey: .opacity, in: values, debugDescription: "Invalid text fill")
        }
        self.init(color: NSColor(srgbRed: r, green: g, blue: b, alpha: 1), opacity: CGFloat(alpha))
    }

    func encode(to encoder: Encoder) throws {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Double(rgb.redComponent), forKey: .red)
        try values.encode(Double(rgb.greenComponent), forKey: .green)
        try values.encode(Double(rgb.blueComponent), forKey: .blue)
        try values.encode(Double(clampedOpacity), forKey: .opacity)
    }
}

enum TextAnnotationFormattingAction {
    case none
    case changeFontSize(Int)
    case color(NSColor)
    case fillColor(NSColor)
    case fillOpacity(CGFloat)
    case beginColorChange
    case endColorChange
}

enum PenMode {
    case freehand
    case textUnderline
    case geometricShape
    case laserPointer
}

enum GeometricShape {
    case rectangle
    case triangle
    case ellipse
    case arrow
}

enum EraserMode {
    case wholeStroke
    case partial
}

struct EraserStyle {
    var diameter: CGFloat
    var mode: EraserMode

    static let defaultStyle = EraserStyle(
        diameter: 6,
        mode: .wholeStroke
    )

    static let defaultDiameters: [CGFloat] = [6, 8, 10]
}

struct AnnotationSettings {
    var penColorSlots: [NSColor]
    var penLineWidths: [CGFloat]
    var highlighterColorSlots: [NSColor]
    var highlighterLineWidths: [CGFloat]
    var highlighterOpacity: CGFloat
    var textBoxColorSlots: [NSColor]
    var textBoxFontSize: CGFloat
    var eraserDiameters: [CGFloat]
    var selectedPenColorIndex: Int
    var selectedPenLineWidthIndex: Int
    var selectedHighlighterColorIndex: Int
    var selectedHighlighterLineWidthIndex: Int
    var selectedTextBoxColorIndex: Int
    var penMode: PenMode
    var highlighterMode: PenMode
    var selectedGeometricShape: GeometricShape
    var selectedEraserDiameterIndex: Int
    var eraserMode: EraserMode
    var textBoxFill: TextAnnotationFill = .transparent

    var penStyle: AnnotationStyle {
        guard !penColorSlots.isEmpty, !penLineWidths.isEmpty else {
            return .defaultPen
        }

        let colorIndex = clampedSelectedPenColorIndex
        let lineWidthIndex = clampedSelectedPenLineWidthIndex

        return AnnotationStyle(
            color: penColorSlots[colorIndex],
            lineWidth: penLineWidths[lineWidthIndex]
        )
    }

    var eraserStyle: EraserStyle {
        guard !eraserDiameters.isEmpty else {
            return .defaultStyle
        }

        return EraserStyle(
            diameter: eraserDiameters[clampedSelectedEraserDiameterIndex],
            mode: eraserMode
        )
    }

    var highlighterStyle: AnnotationStyle {
        guard !highlighterColorSlots.isEmpty, !highlighterLineWidths.isEmpty else {
            return .defaultHighlighter
        }

        let color = highlighterColorSlots[clampedSelectedHighlighterColorIndex]
            .withAlphaComponent(clampedHighlighterOpacity)

        return AnnotationStyle(
            color: color,
            lineWidth: highlighterLineWidths[clampedSelectedHighlighterLineWidthIndex]
        )
    }

    var textBoxStyle: TextBoxStyle {
        guard !textBoxColorSlots.isEmpty else {
            return .defaultStyle
        }

        return TextBoxStyle(
            color: textBoxColorSlots[clampedSelectedTextBoxColorIndex],
            fontSize: clampedTextBoxFontSize,
            fill: textBoxFill
        )
    }

    var clampedSelectedPenColorIndex: Int {
        guard !penColorSlots.isEmpty else {
            return 0
        }

        return min(max(selectedPenColorIndex, 0), penColorSlots.count - 1)
    }

    var clampedSelectedPenLineWidthIndex: Int {
        guard !penLineWidths.isEmpty else {
            return 0
        }

        return min(max(selectedPenLineWidthIndex, 0), penLineWidths.count - 1)
    }

    var clampedSelectedHighlighterColorIndex: Int {
        guard !highlighterColorSlots.isEmpty else {
            return 0
        }

        return min(max(selectedHighlighterColorIndex, 0), highlighterColorSlots.count - 1)
    }

    var clampedSelectedHighlighterLineWidthIndex: Int {
        guard !highlighterLineWidths.isEmpty else {
            return 0
        }

        return min(max(selectedHighlighterLineWidthIndex, 0), highlighterLineWidths.count - 1)
    }

    var clampedHighlighterOpacity: CGFloat {
        min(max(highlighterOpacity, 0.05), 1)
    }

    var clampedSelectedTextBoxColorIndex: Int {
        guard !textBoxColorSlots.isEmpty else {
            return 0
        }

        return min(max(selectedTextBoxColorIndex, 0), textBoxColorSlots.count - 1)
    }

    var clampedTextBoxFontSize: CGFloat {
        TextBoxStyle.clampedFontSize(textBoxFontSize)
    }

    var clampedSelectedEraserDiameterIndex: Int {
        guard !eraserDiameters.isEmpty else {
            return 0
        }

        return min(max(selectedEraserDiameterIndex, 0), eraserDiameters.count - 1)
    }

    static let defaultValue = AnnotationSettings(
        penColorSlots: AnnotationStyle.defaultPenColorSlots,
        penLineWidths: AnnotationStyle.defaultPenLineWidths,
        highlighterColorSlots: AnnotationStyle.defaultHighlighterColorSlots,
        highlighterLineWidths: AnnotationStyle.defaultHighlighterLineWidths,
        highlighterOpacity: 0.35,
        textBoxColorSlots: TextBoxStyle.defaultColorSlots,
        textBoxFontSize: TextBoxStyle.defaultStyle.fontSize,
        eraserDiameters: EraserStyle.defaultDiameters,
        selectedPenColorIndex: 0,
        selectedPenLineWidthIndex: 0,
        selectedHighlighterColorIndex: 0,
        selectedHighlighterLineWidthIndex: 0,
        selectedTextBoxColorIndex: 0,
        penMode: .freehand,
        highlighterMode: .freehand,
        selectedGeometricShape: .rectangle,
        selectedEraserDiameterIndex: 0,
        eraserMode: .wholeStroke
    )
}

struct AnnotationSettingsStore {
    private let defaults: UserDefaults
    private let storageKey = "AnnotationSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AnnotationSettings {
        guard let dictionary = defaults.dictionary(forKey: storageKey) else {
            return .defaultValue
        }

        let colorSlots = (dictionary["penColorSlots"] as? [[String: Any]])?.compactMap {
            NSColor(dictionary: $0)
        }
        let lineWidths = (dictionary["penLineWidths"] as? [Any])?.compactMap {
            Self.cgFloat(from: $0)
        }
        let eraserDiameters = (dictionary["eraserDiameters"] as? [Any])?.compactMap {
            Self.cgFloat(from: $0)
        }
        let highlighterColorSlots = (dictionary["highlighterColorSlots"] as? [[String: Any]])?.compactMap {
            NSColor(dictionary: $0)
        }
        let highlighterLineWidths = (dictionary["highlighterLineWidths"] as? [Any])?.compactMap {
            Self.cgFloat(from: $0)
        }
        let textBoxColorSlots = (dictionary["textBoxColorSlots"] as? [[String: Any]])?.compactMap {
            NSColor(dictionary: $0)
        }
        let usesNewTextSettings = (dictionary["textAnnotationVersion"] as? Int ?? 0) >= 2
        let penMode = Self.penMode(from: dictionary["penMode"] as? String)
        let highlighterMode = Self.highlighterMode(from: dictionary["highlighterMode"] as? String)
        let selectedGeometricShape = Self.geometricShape(from: dictionary["selectedGeometricShape"] as? String)
        let eraserMode = Self.eraserMode(from: dictionary["eraserMode"] as? String)

        let settings = AnnotationSettings(
            penColorSlots: colorSlots?.prefix(4).map { $0 } ?? AnnotationStyle.defaultPenColorSlots,
            penLineWidths: lineWidths?.prefix(3).map { Self.clampedLineWidth($0) } ?? AnnotationStyle.defaultPenLineWidths,
            highlighterColorSlots: highlighterColorSlots?.prefix(3).map { $0 } ?? AnnotationStyle.defaultHighlighterColorSlots,
            highlighterLineWidths: highlighterLineWidths?.prefix(2).map { Self.clampedHighlighterLineWidth($0) } ?? AnnotationStyle.defaultHighlighterLineWidths,
            highlighterOpacity: Self.cgFloat(from: dictionary["highlighterOpacity"] ?? 0.35) ?? 0.35,
            textBoxColorSlots: usesNewTextSettings ? textBoxColorSlots?.prefix(3).map { $0 } ?? TextBoxStyle.defaultColorSlots : TextBoxStyle.defaultColorSlots,
            textBoxFontSize: usesNewTextSettings ? Self.cgFloat(from: dictionary["textBoxFontSize"] ?? TextBoxStyle.defaultStyle.fontSize) ?? TextBoxStyle.defaultStyle.fontSize : TextBoxStyle.defaultStyle.fontSize,
            eraserDiameters: eraserDiameters?.prefix(3).map { Self.clampedEraserDiameter($0) } ?? EraserStyle.defaultDiameters,
            selectedPenColorIndex: dictionary["selectedPenColorIndex"] as? Int ?? 0,
            selectedPenLineWidthIndex: dictionary["selectedPenLineWidthIndex"] as? Int ?? 0,
            selectedHighlighterColorIndex: dictionary["selectedHighlighterColorIndex"] as? Int ?? 0,
            selectedHighlighterLineWidthIndex: dictionary["selectedHighlighterLineWidthIndex"] as? Int ?? 0,
            selectedTextBoxColorIndex: usesNewTextSettings ? dictionary["selectedTextBoxColorIndex"] as? Int ?? 0 : 0,
            penMode: penMode,
            highlighterMode: highlighterMode,
            selectedGeometricShape: selectedGeometricShape,
            selectedEraserDiameterIndex: dictionary["selectedEraserDiameterIndex"] as? Int ?? 0,
            eraserMode: eraserMode,
            textBoxFill: (dictionary["textBoxFill"] as? Data).flatMap {
                try? JSONDecoder().decode(TextAnnotationFill.self, from: $0)
            } ?? .transparent
        )

        return AnnotationSettings(
            penColorSlots: Self.normalizedPenColorSlots(settings.penColorSlots),
            penLineWidths: settings.penLineWidths.count == 3 ? settings.penLineWidths : AnnotationStyle.defaultPenLineWidths,
            highlighterColorSlots: Self.normalizedHighlighterColorSlots(settings.highlighterColorSlots),
            highlighterLineWidths: settings.highlighterLineWidths.count == 2 ? settings.highlighterLineWidths : AnnotationStyle.defaultHighlighterLineWidths,
            highlighterOpacity: settings.clampedHighlighterOpacity,
            textBoxColorSlots: Self.normalizedTextBoxColorSlots(settings.textBoxColorSlots),
            textBoxFontSize: settings.clampedTextBoxFontSize,
            eraserDiameters: settings.eraserDiameters.count == 3 ? settings.eraserDiameters : EraserStyle.defaultDiameters,
            selectedPenColorIndex: settings.clampedSelectedPenColorIndex,
            selectedPenLineWidthIndex: settings.clampedSelectedPenLineWidthIndex,
            selectedHighlighterColorIndex: settings.clampedSelectedHighlighterColorIndex,
            selectedHighlighterLineWidthIndex: settings.clampedSelectedHighlighterLineWidthIndex,
            selectedTextBoxColorIndex: settings.clampedSelectedTextBoxColorIndex,
            penMode: settings.penMode,
            highlighterMode: settings.highlighterMode,
            selectedGeometricShape: settings.selectedGeometricShape,
            selectedEraserDiameterIndex: settings.clampedSelectedEraserDiameterIndex,
            eraserMode: settings.eraserMode,
            textBoxFill: settings.textBoxFill
        )
    }

    func save(
        penColorSlots: [NSColor],
        penLineWidths: [CGFloat],
        selectedPenColorIndex: Int,
        selectedPenLineWidthIndex: Int,
        penMode: PenMode,
        selectedGeometricShape: GeometricShape,
        highlighterColorSlots: [NSColor],
        highlighterLineWidths: [CGFloat],
        selectedHighlighterColorIndex: Int,
        selectedHighlighterLineWidthIndex: Int,
        highlighterMode: PenMode,
        highlighterOpacity: CGFloat,
        textBoxColorSlots: [NSColor],
        textBoxFontSize: CGFloat,
        selectedTextBoxColorIndex: Int,
        eraserDiameters: [CGFloat],
        selectedEraserDiameterIndex: Int,
        eraserMode: EraserMode,
        textBoxFill: TextAnnotationFill = .transparent
    ) {
        let settings = AnnotationSettings(
            penColorSlots: Self.normalizedPenColorSlots(penColorSlots),
            penLineWidths: penLineWidths.count == 3 ? penLineWidths.map { Self.clampedLineWidth($0) } : AnnotationStyle.defaultPenLineWidths,
            highlighterColorSlots: Self.normalizedHighlighterColorSlots(highlighterColorSlots),
            highlighterLineWidths: highlighterLineWidths.count == 2 ? highlighterLineWidths.map { Self.clampedHighlighterLineWidth($0) } : AnnotationStyle.defaultHighlighterLineWidths,
            highlighterOpacity: min(max(highlighterOpacity, 0.05), 1),
            textBoxColorSlots: Self.normalizedTextBoxColorSlots(textBoxColorSlots),
            textBoxFontSize: Self.clampedTextBoxFontSize(textBoxFontSize),
            eraserDiameters: eraserDiameters.count == 3 ? eraserDiameters.map { Self.clampedEraserDiameter($0) } : EraserStyle.defaultDiameters,
            selectedPenColorIndex: selectedPenColorIndex,
            selectedPenLineWidthIndex: selectedPenLineWidthIndex,
            selectedHighlighterColorIndex: selectedHighlighterColorIndex,
            selectedHighlighterLineWidthIndex: selectedHighlighterLineWidthIndex,
            selectedTextBoxColorIndex: selectedTextBoxColorIndex,
            penMode: penMode,
            highlighterMode: highlighterMode,
            selectedGeometricShape: selectedGeometricShape,
            selectedEraserDiameterIndex: selectedEraserDiameterIndex,
            eraserMode: eraserMode,
            textBoxFill: textBoxFill
        )

        let dictionary: [String: Any] = [
            "penColorSlots": settings.penColorSlots.map { $0.dictionaryRepresentation },
            "penLineWidths": settings.penLineWidths.map { Double($0) },
            "highlighterColorSlots": settings.highlighterColorSlots.map { $0.dictionaryRepresentation },
            "highlighterLineWidths": settings.highlighterLineWidths.map { Double($0) },
            "highlighterOpacity": Double(settings.clampedHighlighterOpacity),
            "textBoxColorSlots": settings.textBoxColorSlots.map { $0.dictionaryRepresentation },
            "textBoxFontSize": Double(settings.clampedTextBoxFontSize),
            "textBoxFill": (try? JSONEncoder().encode(settings.textBoxFill)) ?? Data(),
            "textAnnotationVersion": 2,
            "eraserDiameters": settings.eraserDiameters.map { Double($0) },
            "selectedPenColorIndex": settings.clampedSelectedPenColorIndex,
            "selectedPenLineWidthIndex": settings.clampedSelectedPenLineWidthIndex,
            "selectedHighlighterColorIndex": settings.clampedSelectedHighlighterColorIndex,
            "selectedHighlighterLineWidthIndex": settings.clampedSelectedHighlighterLineWidthIndex,
            "selectedTextBoxColorIndex": settings.clampedSelectedTextBoxColorIndex,
            "penMode": Self.string(from: settings.penMode),
            "highlighterMode": Self.string(from: settings.highlighterMode),
            "selectedGeometricShape": Self.string(from: settings.selectedGeometricShape),
            "selectedEraserDiameterIndex": settings.clampedSelectedEraserDiameterIndex,
            "eraserMode": Self.string(from: settings.eraserMode)
        ]
        defaults.set(dictionary, forKey: storageKey)
    }

    private static func clampedLineWidth(_ lineWidth: CGFloat) -> CGFloat {
        min(max(lineWidth, 0.2), 5)
    }

    private static func normalizedPenColorSlots(_ colorSlots: [NSColor]) -> [NSColor] {
        var slots = Array(colorSlots.prefix(4))

        while slots.count < 4 {
            slots.append(AnnotationStyle.defaultPenColorSlots[slots.count])
        }

        return slots
    }

    private static func normalizedHighlighterColorSlots(_ colorSlots: [NSColor]) -> [NSColor] {
        var slots = Array(colorSlots.prefix(3))

        while slots.count < 3 {
            slots.append(AnnotationStyle.defaultHighlighterColorSlots[slots.count])
        }

        return slots
    }

    private static func normalizedTextBoxColorSlots(_ colorSlots: [NSColor]) -> [NSColor] {
        var slots = Array(colorSlots.prefix(3))

        while slots.count < 3 {
            slots.append(TextBoxStyle.defaultColorSlots[slots.count])
        }

        return slots
    }

    private static func clampedTextBoxFontSize(_ fontSize: CGFloat) -> CGFloat {
        TextBoxStyle.clampedFontSize(fontSize)
    }

    private static func clampedHighlighterLineWidth(_ lineWidth: CGFloat) -> CGFloat {
        min(max(lineWidth, 1.2), 18)
    }

    private static func clampedEraserDiameter(_ diameter: CGFloat) -> CGFloat {
        min(max(diameter, 3), 16.8)
    }

    private static func eraserMode(from string: String?) -> EraserMode {
        string == "partial" ? .partial : .wholeStroke
    }

    private static func penMode(from string: String?) -> PenMode {
        switch string {
        case "textUnderline":
            return .textUnderline

        case "geometricShape":
            return .geometricShape

        case "laserPointer":
            return .laserPointer

        default:
            return .freehand
        }
    }

    private static func highlighterMode(from string: String?) -> PenMode {
        string == "textUnderline" ? .textUnderline : .freehand
    }

    private static func string(from penMode: PenMode) -> String {
        switch penMode {
        case .freehand:
            return "freehand"

        case .textUnderline:
            return "textUnderline"

        case .geometricShape:
            return "geometricShape"

        case .laserPointer:
            return "laserPointer"
        }
    }

    private static func geometricShape(from string: String?) -> GeometricShape {
        switch string {
        case "triangle":
            return .triangle

        case "ellipse":
            return .ellipse

        case "arrow":
            return .arrow

        default:
            return .rectangle
        }
    }

    private static func string(from shape: GeometricShape) -> String {
        switch shape {
        case .rectangle:
            return "rectangle"

        case .triangle:
            return "triangle"

        case .ellipse:
            return "ellipse"

        case .arrow:
            return "arrow"
        }
    }

    private static func string(from eraserMode: EraserMode) -> String {
        eraserMode == .partial ? "partial" : "wholeStroke"
    }

    private static func cgFloat(from value: Any) -> CGFloat? {
        if let value = value as? CGFloat {
            return value
        }

        if let value = value as? NSNumber {
            return CGFloat(truncating: value)
        }

        if let value = value as? Double {
            return CGFloat(value)
        }

        return nil
    }
}

private extension NSColor {
    convenience init?(dictionary: [String: Any]) {
        guard let red = Self.colorComponent(named: "red", in: dictionary),
              let green = Self.colorComponent(named: "green", in: dictionary),
              let blue = Self.colorComponent(named: "blue", in: dictionary),
              let alpha = Self.colorComponent(named: "alpha", in: dictionary) else {
            return nil
        }

        self.init(calibratedRed: red, green: green, blue: blue, alpha: alpha)
    }

    private static func colorComponent(named name: String, in dictionary: [String: Any]) -> CGFloat? {
        if let value = dictionary[name] as? CGFloat {
            return value
        }

        if let value = dictionary[name] as? NSNumber {
            return CGFloat(truncating: value)
        }

        if let value = dictionary[name] as? Double {
            return CGFloat(value)
        }

        return nil
    }

    var dictionaryRepresentation: [String: CGFloat] {
        let color = usingColorSpace(.deviceRGB) ?? .systemRed

        return [
            "red": color.redComponent,
            "green": color.greenComponent,
            "blue": color.blueComponent,
            "alpha": color.alphaComponent
        ]
    }
}
