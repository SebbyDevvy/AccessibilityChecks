/// Swift source with comments and string contents replaced by spaces.
///
/// The rules search and match brackets on `bytes`, so text such as
/// `Button("Smile :)")` or a comment about `.system(size: 12)` can't mislead
/// them. Offsets and line breaks are unchanged, so line numbers stay correct.
struct MaskedSource {
    private(set) var bytes: [UInt8]
    /// Lines silenced by an `a11y:ignore` comment.
    private(set) var ignoredLines: Set<Int> = []
    private let lineStarts: [Int]

    init(_ source: String) {
        let original = Array(source.utf8)
        bytes = original
        lineStarts = [0] + original.indices.filter { original[$0] == .newline }.map { $0 + 1 }
        maskAll()

        let marker = Array("a11y:ignore".utf8)
        for index in original.indices where original[index] == marker[0] {
            // Only a comment counts, and only comments and strings are masked.
            if original[index...].starts(with: marker), bytes[index] == .space {
                let line = line(at: index)
                ignoredLines.formUnion([line, line + 1])
            }
        }
    }

    // MARK: Reading

    func line(at offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count
        while low < high {
            let middle = (low + high) / 2
            if lineStarts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    func byte(at offset: Int) -> UInt8? {
        bytes.indices.contains(offset) ? bytes[offset] : nil
    }

    func skippingWhitespace(from offset: Int) -> Int {
        var offset = offset
        while let byte = byte(at: offset), byte.isWhitespace { offset += 1 }
        return offset
    }

    func identifier(at offset: Int) -> String {
        String(decoding: bytes[min(offset, bytes.count)...].prefix { $0.isIdentifier }, as: UTF8.self)
    }

    /// The offset just past the bracket that closes the one at `offset`.
    func endOfBrackets(from offset: Int) -> Int {
        var depth = 0
        var offset = offset
        while let byte = byte(at: offset) {
            if byte.isOpeningBracket { depth += 1 }
            if byte.isClosingBracket { depth -= 1 }
            offset += 1
            if depth <= 0 { break }
        }
        return offset
    }

    /// Every place `tokens` appear in order, with any whitespace between them.
    /// Returns the first token's offset and the offset just past the last one.
    func matches(of tokens: [String]) -> [(start: Int, end: Int)] {
        let tokens = tokens.map { Array($0.utf8) }
        guard let first = tokens.first?.first else { return [] }
        return bytes.indices.compactMap { start in
            guard bytes[start] == first else { return nil }
            // Don't match the tail of a longer name.
            if first.isIdentifier, let previous = byte(at: start - 1), previous.isIdentifier { return nil }
            var end = start
            for token in tokens {
                end = skippingWhitespace(from: end)
                guard bytes[end...].starts(with: token) else { return nil }
                end += token.count
                if let last = token.last, last.isIdentifier, let next = byte(at: end), next.isIdentifier { return nil }
            }
            return (start, end)
        }
    }

    // MARK: Masking

    private mutating func maskAll() {
        var index = 0
        while index < bytes.count {
            index = maskedEnd(from: index) ?? index + 1
        }
    }

    /// Masks the comment or string starting at `index` and returns its end, or
    /// nil when neither starts there.
    private mutating func maskedEnd(from index: Int) -> Int? {
        switch bytes[index] {
        case .slash where byte(at: index + 1) == .slash:
            let end = bytes[index...].firstIndex(of: .newline) ?? bytes.count
            blank(index..<end)
            return end
        case .slash where byte(at: index + 1) == .asterisk:
            return maskBlockComment(from: index)
        case .quote, .pound:
            return maskString(from: index)
        default:
            return nil
        }
    }

    private mutating func maskBlockComment(from start: Int) -> Int {
        var depth = 0
        var index = start
        repeat {
            if byte(at: index) == .slash, byte(at: index + 1) == .asterisk {
                depth += 1
                index += 2
            } else if byte(at: index) == .asterisk, byte(at: index + 1) == .slash {
                depth -= 1
                index += 2
            } else {
                index += 1
            }
        } while depth > 0 && index < bytes.count
        let end = min(index, bytes.count)
        blank(start..<end)
        return end
    }

    /// Handles plain, raw (`#"…"#`) and multiline strings. Interpolations are
    /// masked too, including any strings nested inside them.
    private mutating func maskString(from start: Int) -> Int? {
        var open = start
        while byte(at: open) == .pound { open += 1 }
        let pounds = [UInt8](repeating: .pound, count: open - start)
        guard byte(at: open) == .quote else { return nil }

        let isMultiline = byte(at: open + 1) == .quote && byte(at: open + 2) == .quote
        let quotes = [UInt8](repeating: .quote, count: isMultiline ? 3 : 1)
        let contentStart = open + quotes.count
        let closing = quotes + pounds
        let escape = [UInt8.backslash] + pounds

        var index = contentStart
        while index < bytes.count {
            if bytes[index...].starts(with: closing) {
                blank(contentStart..<index)
                return index + closing.count
            }
            if bytes[index...].starts(with: escape) {
                index += escape.count
                index = byte(at: index) == .openParen ? maskInterpolation(from: index) : index + 1
            } else if bytes[index] == .newline, !isMultiline {
                break // Unterminated; recover on the next line.
            } else {
                index += 1
            }
        }
        let end = min(index, bytes.count)
        blank(contentStart..<end)
        return end
    }

    private mutating func maskInterpolation(from open: Int) -> Int {
        var depth = 0
        var index = open
        while index < bytes.count {
            if let end = maskedEnd(from: index) {
                index = end
                continue
            }
            if bytes[index] == .openParen { depth += 1 }
            if bytes[index] == .closeParen { depth -= 1 }
            index += 1
            if depth == 0 { break }
        }
        return index
    }

    private mutating func blank(_ range: Range<Int>) {
        for index in range where bytes[index] != .newline { bytes[index] = .space }
    }
}

extension UInt8 {
    static let space = UInt8(ascii: " ")
    static let newline = UInt8(ascii: "\n")
    static let slash = UInt8(ascii: "/")
    static let asterisk = UInt8(ascii: "*")
    static let backslash = UInt8(ascii: "\\")
    static let quote = UInt8(ascii: "\"")
    static let pound = UInt8(ascii: "#")
    static let dot = UInt8(ascii: ".")
    static let openParen = UInt8(ascii: "(")
    static let closeParen = UInt8(ascii: ")")
    static let openBrace = UInt8(ascii: "{")

    var isWhitespace: Bool {
        self == .space || self == .newline || self == UInt8(ascii: "\t") || self == UInt8(ascii: "\r")
    }

    /// Any non-ASCII byte counts, so names such as `größeButton` stay whole.
    var isIdentifier: Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(self)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self)
            || self == UInt8(ascii: "_") || self >= 0x80
    }

    var isOpeningBracket: Bool {
        self == .openParen || self == .openBrace || self == UInt8(ascii: "[")
    }

    var isClosingBracket: Bool {
        self == .closeParen || self == UInt8(ascii: "}") || self == UInt8(ascii: "]")
    }
}
