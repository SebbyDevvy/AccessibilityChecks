enum Language {
    case swift, kotlin

    init(path: String) { self = path.hasSuffix(".kt") ? .kotlin : .swift }
}

/// Swift or Kotlin source with comments, string contents and previews replaced by
/// spaces.
///
/// The rules search and match brackets on `bytes`, so text such as
/// `Button("Smile :)")` or a comment about `.system(size: 12)` can't mislead
/// them. Offsets and line breaks are unchanged, so line numbers stay correct.
struct MaskedSource {
    let language: Language
    private(set) var bytes: [UInt8]
    private let original: [UInt8]
    /// Lines silenced by an `a11y:ignore` comment.
    private(set) var ignoredLines: Set<Int> = []
    private let lineStarts: [Int]
    private var constants: Constants?
    /// In Kotlin, where the value of each `val small = Modifier.size(24.dp)` starts.
    private(set) var modifierConstants: [String: Int] = [:]
    /// Where each name appears, so rules don't have to reread the whole file.
    private var words: [String: [Int]] = [:]

    init(_ source: String, language: Language = .swift) {
        self.language = language
        let original = Array(source.utf8)
        self.original = original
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
        words = Self.words(in: bytes)
        switch language {
        case .swift: maskPreviews()
        case .kotlin: maskKotlinPreviews()
        }
        if language == .swift { maskEmptyLabels() }
        let constants = Constants(self)
        self.constants = constants
        modifierConstants = constants.modifiers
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

    /// Whether `range` holds just `""`. Text inside quotes is masked, not removed,
    /// so any other string is longer.
    func isEmptyString(_ range: Range<Int>) -> Bool {
        let text = bytes[range].drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }
        return Array(text) == [.quote, .quote]
    }

    /// The value of a number, or of a constant declared in this file.
    func number(_ text: String) -> Double? { constants?.number(text) }

    /// A line exactly as written, without its indentation.
    func text(ofLine line: Int) -> String {
        let end = line < lineStarts.count ? lineStarts[line] : original.count
        let bytes = original[lineStarts[line - 1]..<end].drop { $0.isWhitespace }
        return String(decoding: bytes.prefix { $0 != .newline && $0 != UInt8(ascii: "\r") }, as: UTF8.self)
    }

    func startOfLine(at offset: Int) -> Int {
        lineStarts[line(at: offset) - 1]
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

    func identifiers(in range: Range<Int>) -> [String] {
        bytes[range].split { !$0.isIdentifier }.map { String(decoding: $0, as: UTF8.self) }
    }

    struct Call {
        /// Between the parentheses, when there are any.
        var arguments: Range<Int>?
        /// Trailing closures. The first usually has no label.
        var closures: [(label: String?, body: Range<Int>)] = []
        var end: Int
    }

    /// Reads a call whose `(` or `{` is at `offset`, including trailing
    /// closures such as `} label: {`.
    func call(from offset: Int) -> Call {
        var call = Call(end: offset)
        if byte(at: offset) == .openParen {
            call.end = endOfBrackets(from: offset)
            call.arguments = offset + 1..<max(offset + 1, call.end - 1)
        }
        while true {
            var next = skippingWhitespace(from: call.end)
            let label = identifier(at: next)
            if !label.isEmpty {
                let colon = skippingWhitespace(from: next + label.utf8.count)
                guard byte(at: colon) == .colon else { return call }
                next = skippingWhitespace(from: colon + 1)
            }
            guard byte(at: next) == .openBrace else { return call }
            call.end = endOfBrackets(from: next)
            call.closures.append((label.isEmpty ? nil : label, next + 1..<max(next + 1, call.end - 1)))
        }
    }

    struct Modifier {
        let name: String
        let offset: Int
        /// The arguments and closures, with their brackets.
        let arguments: Range<Int>
    }

    /// The chain of modifiers starting at `start`.
    func modifiers(from start: Int) -> [Modifier] {
        var result: [Modifier] = []
        var offset = skippingWhitespace(from: start)
        while byte(at: offset) == .dot {
            let name = identifier(at: offset + 1)
            guard !name.isEmpty else { break }
            let arguments = skippingWhitespace(from: offset + 1 + name.utf8.count)
            var end = arguments
            if let byte = byte(at: arguments), byte == .openParen || byte == .openBrace {
                end = call(from: arguments).end
            }
            result.append(Modifier(name: name, offset: offset, arguments: arguments..<end))
            offset = skippingWhitespace(from: end)
        }
        return result
    }

    /// The labels in a call's arguments, such as `action` in `(action: go)`.
    func argumentLabels(in range: Range<Int>) -> [String] {
        var labels: [String] = []
        var offset = range.lowerBound
        while offset < range.upperBound {
            if bytes[offset].isOpeningBracket {
                offset = endOfBrackets(from: offset)
            } else if bytes[offset].isIdentifier {
                let name = identifier(at: offset)
                offset += name.utf8.count
                if byte(at: skippingWhitespace(from: offset)) == .colon { labels.append(name) }
            } else {
                offset += 1
            }
        }
        return labels
    }

    private static func words(in bytes: [UInt8]) -> [String: [Int]] {
        var words: [String: [Int]] = [:]
        bytes.withUnsafeBufferPointer { bytes in
            var offset = 0
            while offset < bytes.count {
                let start = offset
                while offset < bytes.count, bytes[offset].isIdentifier { offset += 1 }
                if offset > start {
                    words[String(decoding: bytes[start..<offset], as: UTF8.self), default: []].append(start)
                } else {
                    offset += 1
                }
            }
        }
        return words
    }

    /// Every place `tokens` appear in order, with any whitespace between them.
    /// Returns the first token's offset and the offset just past the last one.
    func matches(of tokens: [String]) -> [(start: Int, end: Int)] {
        let tokens = tokens.map { Array($0.utf8) }
        // Look up the first name, then step back over any symbols before it.
        guard let anchor = tokens.firstIndex(where: { $0.first?.isIdentifier ?? false }) else { return [] }
        let name = String(decoding: tokens[anchor].prefix { $0.isIdentifier }, as: UTF8.self)
        return (words[name] ?? []).compactMap { word in
            var start = word
            for symbol in tokens[..<anchor].reversed() {
                start -= 1
                while let byte = byte(at: start), byte.isWhitespace { start -= 1 }
                start -= symbol.count - 1
            }
            guard start >= 0 else { return nil }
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
        case .quote where language == .kotlin:
            return maskKotlinString(from: index)
        case .apostrophe where language == .kotlin:
            return maskKotlinCharacter(from: index)
        case .quote, .pound:
            return language == .swift ? maskString(from: index) : nil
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
        let opening = bytes[open]
        let closing: UInt8 = opening == .openBrace ? .closeBrace : .closeParen
        var depth = 0
        var index = open
        while index < bytes.count {
            if let end = maskedEnd(from: index) {
                index = end
                continue
            }
            if bytes[index] == opening { depth += 1 }
            if bytes[index] == closing { depth -= 1 }
            index += 1
            if depth == 0 { break }
        }
        return index
    }

    /// Handles `"…"` and `"""…"""`, which have no escapes, with `${…}` in either.
    private mutating func maskKotlinString(from start: Int) -> Int {
        let isRaw = byte(at: start + 1) == .quote && byte(at: start + 2) == .quote
        let closing = [UInt8](repeating: .quote, count: isRaw ? 3 : 1)
        let contentStart = start + closing.count

        var index = contentStart
        while index < bytes.count {
            if bytes[index...].starts(with: closing) {
                blank(contentStart..<index)
                index += closing.count
                // A raw string can end in quotes of its own.
                while isRaw, byte(at: index) == .quote { index += 1 }
                return index
            }
            if bytes[index] == .dollar, byte(at: index + 1) == .openBrace {
                index = maskInterpolation(from: index + 1)
            } else if bytes[index] == .backslash, !isRaw {
                index += 2
            } else if bytes[index] == .newline, !isRaw {
                break // Unterminated; recover on the next line.
            } else {
                index += 1
            }
        }
        let end = min(index, bytes.count)
        if contentStart < end { blank(contentStart..<end) }
        return max(end, start + 1)
    }

    /// `'"'` and `'{'` would otherwise look like code.
    private mutating func maskKotlinCharacter(from start: Int) -> Int? {
        var end = start + (byte(at: start + 1) == .backslash ? 3 : 2)
        while let byte = byte(at: end), byte != .apostrophe {
            guard byte != .newline, end < start + 8 else { return nil } // The longest is `'\u0000'`.
            end += 1
        }
        guard end < bytes.count else { return nil }
        blank(start + 1..<end)
        return end + 1
    }

    /// Blanks functions annotated with `@Preview`, `@PreviewLightDark` and so on.
    private mutating func maskKotlinPreviews() {
        for (name, offsets) in words where name.hasPrefix("Preview") {
            for offset in offsets where byte(at: offset - 1) == .at {
                guard let function = annotatedFunction(from: offset - 1) else { continue }
                blank(offset - 1..<function)
            }
        }
    }

    /// The end of the function that the annotation at `start` belongs to.
    private func annotatedFunction(from start: Int) -> Int? {
        var offset = start
        while true {
            offset = skippingWhitespace(from: offset)
            let isAnnotation = byte(at: offset) == .at
            if isAnnotation { offset += 1 }
            let word = identifier(at: offset)
            guard !word.isEmpty else { return nil }
            offset += word.utf8.count
            if isAnnotation {
                if byte(at: offset) == .openParen { offset = endOfBrackets(from: offset) }
            } else if word == "fun" {
                break
            } else if !["private", "internal", "public"].contains(word) {
                return nil
            }
        }
        offset = skippingWhitespace(from: offset)
        offset = skippingWhitespace(from: offset + identifier(at: offset).utf8.count)
        guard byte(at: offset) == .openParen else { return nil }
        offset = skippingWhitespace(from: endOfBrackets(from: offset))
        if byte(at: offset) == .equals {
            // `fun CardPreview() = AppTheme { … }`
            offset = skippingWhitespace(from: offset + 1)
            offset = skippingWhitespace(from: offset + identifier(at: offset).utf8.count)
        }
        guard let byte = byte(at: offset), byte == .openParen || byte == .openBrace else { return nil }
        return call(from: offset).end
    }

    /// Previews never reach the people using the app.
    private mutating func maskPreviews() {
        for match in matches(of: ["#", "Preview"]) {
            let next = skippingWhitespace(from: match.end)
            guard let byte = byte(at: next), byte == .openParen || byte == .openBrace else { continue }
            blank(match.start..<call(from: next).end)
        }
        for match in matches(of: ["PreviewProvider"]) {
            guard let open = bytes[match.end...].firstIndex(of: .openBrace) else { continue }
            blank(open..<endOfBrackets(from: open))
        }
    }

    /// `.accessibilityLabel("")` says nothing, so it counts as no label at all.
    private mutating func maskEmptyLabels() {
        for match in matches(of: [".", "accessibilityLabel", "("]) {
            let end = endOfBrackets(from: match.end - 1)
            if isEmptyString(match.end..<max(match.end, end - 1)) { blank(match.start..<end) }
        }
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
    static let apostrophe = UInt8(ascii: "'")
    static let dollar = UInt8(ascii: "$")
    static let at = UInt8(ascii: "@")
    static let equals = UInt8(ascii: "=")
    static let comma = UInt8(ascii: ",")
    static let dot = UInt8(ascii: ".")
    static let openParen = UInt8(ascii: "(")
    static let closeParen = UInt8(ascii: ")")
    static let openBrace = UInt8(ascii: "{")
    static let closeBrace = UInt8(ascii: "}")
    static let colon = UInt8(ascii: ":")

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
        self == .closeParen || self == .closeBrace || self == UInt8(ascii: "]")
    }
}
