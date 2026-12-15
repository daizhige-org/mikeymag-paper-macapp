import Foundation

@main struct PDFTextSearchRegression {
    static func main() {
        func hits(_ query: String, _ mode: PDFSearchMode, _ text: String) -> [String] {
            PDFTextSearch(query, mode: mode).ranges(in: text).map { (text as NSString).substring(with: $0) }
        }
        precondition(hits("cat", .exact, "concatenate cat cats CAT") == ["cat", "CAT"])
        precondition(hits("finite group", .exact, "finite\ngroup finite simple group") == ["finite\ngroup"])
        precondition(hits("群论", .exact, "学习群论入门") == ["群论"])
        precondition(hits("c++", .exact, "c++ (C++)") == ["c++", "C++"])
        let long = "1 2 3 4 5 6"
        let short = "1 2 3 4 5"
        precondition(hits("alpha beta", .fuzzy, "alpha \(short) beta").count == 1)
        precondition(hits("alpha beta", .fuzzy, "alpha \(long) beta").isEmpty)
        precondition(hits("alpha beta gamma", .fuzzy, "alpha \(long) beta \(short) gamma").count == 1)
        precondition(hits("alpha beta gamma", .fuzzy, "alpha \(short) beta \(long) gamma").count == 1)
        precondition(hits("alpha beta gamma", .fuzzy, "alpha \(long) beta \(long) gamma").isEmpty)
        precondition(hits("alpha beta gamma", .fuzzy, "beta alpha gamma").isEmpty)
        precondition(hits("alpha beta gamma", .fuzzy, "alpha \(long) beta \(long) beta gamma").count == 1)
        precondition(hits("a a a", .fuzzy, "a a").isEmpty)
        verifyAgainstReference()
        print("PASS: exact terms, wrapped phrases, and ordered fuzzy search with optional long gaps")
    }

    private static func verifyAgainstReference() {
        var seed: UInt64 = 219
        func random(_ count: Int) -> Int {
            seed = 2862933555777941757 &* seed &+ 3037000493
            return Int(seed >> 32) % count
        }
        let words = ["a", "b", "c", "d"]
        for _ in 0..<800 {
            let input = (0..<(8 + random(24))).map { _ in words[random(words.count)] }
            let query = (0..<(2 + random(4))).map { _ in words[random(words.count)] }
            func end(after previous: Int, term: Int, hasShortGap: Bool) -> Int? {
                if term == query.count { return hasShortGap ? previous : nil }
                return ((previous + 1)..<input.count).compactMap { i in
                    input[i] == query[term]
                        ? end(after: i, term: term + 1, hasShortGap: hasShortGap || i - previous <= 6)
                        : nil
                }.min()
            }
            let expected: [NSRange] = input.indices.compactMap { i in
                guard input[i] == query[0], let last = end(after: i, term: 1, hasShortGap: false) else { return nil }
                return NSRange(location: i * 2, length: (last - i) * 2 + 1)
            }
            precondition(PDFTextSearch(query.joined(separator: " "), mode: .fuzzy)
                .ranges(in: input.joined(separator: " ")) == expected)
        }
    }
}
