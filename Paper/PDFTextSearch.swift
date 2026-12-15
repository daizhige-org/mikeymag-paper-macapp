import Foundation

enum PDFSearchMode: String, CaseIterable, Identifiable {
    case exact, fuzzy

    var id: Self { self }
    var title: String { self == .exact ? "精确搜索" : "模糊搜索" }
}

struct PDFTextSearch {
    private static let words = try! NSRegularExpression(pattern: #"[\p{L}\p{N}][\p{L}\p{M}\p{N}]*(?:['’][\p{L}\p{M}\p{N}]+)*"#)
    private let mode: PDFSearchMode
    private let literal: NSRegularExpression?
    private let query: [String]

    init(_ text: String, mode: PDFSearchMode) {
        self.mode = mode
        let parts = text.split(whereSeparator: \.isWhitespace)
        let tokens = Self.tokens(in: text)
        query = parts.map { $0.lowercased() } == tokens.map(\.value) ? tokens.map(\.value) : []
        let phrase = parts.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#)
        let word = CharacterSet.letters.union(.decimalDigits).union(.nonBaseCharacters)
        let start = text.unicodeScalars.first.map { word.contains($0) && !Self.isIdeograph($0) } == true
        let end = text.unicodeScalars.last.map { word.contains($0) && !Self.isIdeograph($0) } == true
        let boundary = #"[\p{L}\p{M}\p{N}&&[^\p{Han}\p{Hiragana}\p{Katakana}]]"#
        literal = phrase.isEmpty ? nil : try? NSRegularExpression(
            pattern: (start ? "(?<!\(boundary))" : "") + phrase + (end ? "(?!\(boundary))" : ""),
            options: .caseInsensitive)
    }

    func ranges(in text: String) -> [NSRange] {
        guard mode == .fuzzy, query.count > 1 else {
            return literal?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
        }
        let tokens = Self.tokens(in: text)
        guard tokens.count >= query.count, let last = query.last else { return [] }
        var anyEnd = tokens.map { $0.value == last ? NSMaxRange($0.range) : -1 }
        var tightEnd = Array(repeating: -1, count: tokens.count)

        // Work backward through the query. Each state keeps the shortest suffix,
        // either unrestricted or with at least one pair separated by at most 5 words.
        for word in query.dropLast().reversed() {
            var next = -1
            var nextEnd = -1
            var nextTightEnd = -1
            for i in tokens.indices.reversed() {
                let oldEnd = anyEnd[i]
                let oldTightEnd = tightEnd[i]
                anyEnd[i] = -1
                tightEnd[i] = -1
                if tokens[i].value == word, next >= 0 {
                    anyEnd[i] = nextEnd
                    if next - i <= 6 {
                        tightEnd[i] = nextEnd
                    } else {
                        tightEnd[i] = nextTightEnd
                    }
                }
                if oldEnd >= 0 { next = i; nextEnd = oldEnd }
                if oldTightEnd >= 0, nextTightEnd < 0 || oldTightEnd < nextTightEnd {
                    nextTightEnd = oldTightEnd
                }
            }
        }
        return tokens.indices.compactMap { i in
            let start = tokens[i].range.location
            return tightEnd[i] >= start ? NSRange(location: start, length: tightEnd[i] - start) : nil
        }
    }

    private static func tokens(in text: String) -> [(value: String, range: NSRange)] {
        let source = text as NSString
        return words.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            (source.substring(with: $0.range).lowercased(), $0.range)
        }
    }

    private static func isIdeograph(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30ff).contains(scalar.value) || (0x3400...0x9fff).contains(scalar.value) ||
            (0x20000...0x323af).contains(scalar.value)
    }
}
