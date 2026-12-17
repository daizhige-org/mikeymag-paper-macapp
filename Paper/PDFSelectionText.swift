import Foundation
import PDFKit

enum PDFSelectionText {
    struct Fragment {
        let text: String
        let bounds: CGRect
    }

    private struct Row {
        let text: String
        let bounds: CGRect
    }

    static func plainText(from selection: PDFSelection) -> String {
        let lines = selection.selectionsByLine()
        let pages = selection.pages
        var byPage: [ObjectIdentifier: [Fragment]] = [:]
        for line in lines {
            guard let page = line.pages.first, let text = line.string else { continue }
            byPage[ObjectIdentifier(page), default: []].append(Fragment(text: text, bounds: line.bounds(for: page)))
        }
        guard pages.allSatisfy({ byPage[ObjectIdentifier($0)]?.isEmpty == false }) else {
            return reflowFallback(selection.string ?? "")
        }
        let joined = pages.compactMap { byPage[ObjectIdentifier($0)] }
            .map { joinFragments($0) }.joined(separator: "\n")
        return joined.isEmpty ? reflowFallback(selection.string ?? "") : joined
    }

    static func joinFragments(_ fragments: [Fragment]) -> String {
        var rows: [Row] = []
        var line = ""
        var reference: CGRect?
        var tail: CGRect?
        var left: CGFloat = 0
        func finishRow() {
            if !line.isEmpty, let reference, let tail {
                rows.append(Row(text: line, bounds: CGRect(x: left, y: reference.minY,
                    width: max(0, tail.maxX - left), height: reference.height)))
            }
        }
        for fragment in fragments {
            let text = fragment.text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            guard !text.isEmpty else { continue }
            let rect = fragment.bounds
            if let row = reference, let tail, !rect.isEmpty, !row.isEmpty,
               belongsToSameLine(rect, as: row, after: tail) {
                let gap = rect.minX - tail.maxX
                if gap > max(0.8, min(row.height, rect.height) * 0.12) { line += " " }
                line += text
                if rect.height > row.height { reference = rect }
            } else {
                finishRow()
                line = text
                reference = rect
                left = rect.minX
            }
            tail = rect
        }
        finishRow()
        return reflow(rows)
    }

    private static func belongsToSameLine(_ rect: CGRect, as row: CGRect, after tail: CGRect) -> Bool {
        let height = max(row.height, rect.height)
        let gap = rect.minX - tail.maxX
        guard rect.midX > tail.midX, gap >= -height * 0.55, gap <= height * 1.2 else { return false }
        let overlap = min(rect.maxY, row.maxY) - max(rect.minY, row.minY)
        if overlap >= min(rect.height, row.height) * 0.30 { return true }
        // A detached superscript or subscript may sit just outside the body text.
        return min(rect.height, row.height) <= height * 0.78 &&
            gap <= height * 0.35 && abs(rect.midY - row.midY) <= height * 0.9
    }

    private static func reflow(_ rows: [Row]) -> String {
        guard let first = rows.first else { return "" }
        // Use ordinary baseline steps, not paragraph gaps or column resets.
        let steps = zip(rows, rows.dropFirst()).compactMap { a, b -> CGFloat? in
            let step = a.bounds.midY - b.bounds.midY
            return abs(a.bounds.minX - b.bounds.minX) < 5 &&
                step > 0 && step < 2.0 * max(a.bounds.height, b.bounds.height) ? step : nil
        }.sorted()
        let normalStep = steps.isEmpty ? nil : steps[(steps.count - 1) / 2]
        var result = first.text
        for (previous, next) in zip(rows, rows.dropFirst()) {
            let a = previous.bounds, b = next.bounds
            let height = max(a.height, b.height)
            let step = a.midY - b.midY
            let indent = b.minX - a.minX
            let gap = a.minY - b.maxY
            let wideGap = gap > max(4, height * 0.7) &&
                (normalStep.map { step > $0 * 1.45 } ?? (step > height * 2.0))
            let newBlock = !a.isEmpty && !b.isEmpty &&
                (step <= 0 || wideGap || indent > max(8, height * 0.8))
            append(next.text, to: &result, separator: newBlock ? "\n" : " ")
        }
        return result
    }

    private static func reflowFallback(_ text: String) -> String {
        var result = ""
        var startsParagraph = false
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        for line in normalized.components(separatedBy: .newlines) {
            let row = line.trimmingCharacters(in: .whitespaces)
            if row.isEmpty { startsParagraph = true; continue }
            append(row, to: &result, separator: startsParagraph ? "\n" : " ")
            startsParagraph = false
        }
        return result
    }

    private static func append(_ row: String, to result: inout String, separator: String) {
        if !result.isEmpty {
            if separator == " ", result.last == "\u{00AD}" {
                result.removeLast()
            } else if separator != " " || result.last != "-" || row.first?.isLetter != true {
                result += separator
            }
        }
        result += row
    }
}
