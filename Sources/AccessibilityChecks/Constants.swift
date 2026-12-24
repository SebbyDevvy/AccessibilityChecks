/// The numbers a file gives names to, such as `let size: CGFloat = 20`, and in
/// Kotlin the modifiers.
struct Constants {
    private var values: [String: Double] = [:]
    /// Where the value of each `val small = Modifier.size(24.dp)` starts.
    private(set) var modifiers: [String: Int] = [:]
    private var types: Set<String> = ["Self"]
    private let language: Language

    /// Only a name declared once in the file, with `let` or `val`, is safe to follow.
    init(_ code: MaskedSource) {
        language = code.language
        for keyword in ["struct", "enum", "class", "extension", "actor", "object"] {
            types.formUnion(code.names(after: keyword).map(\.name))
        }

        let constants = code.names(after: language == .kotlin ? "val" : "let")
        let declarations = constants.map(\.name) + code.names(after: "var").map(\.name)
        let counts = Dictionary(declarations.map { ($0, 1) }, uniquingKeysWith: +)
        for (name, end) in constants where counts[name] == 1 && !Self.isParameter(name, declaredAt: end, in: code) {
            var offset = code.skippingWhitespace(from: end)
            if code.byte(at: offset) == .colon {
                offset = code.skippingWhitespace(from: offset + 1)
                offset = code.skippingWhitespace(from: offset + code.identifier(at: offset).utf8.count)
            }
            guard code.byte(at: offset) == .equals, !Self.isDefaultValue(end, in: code) else { continue }
            values[name] = literal(code.restOfStatement(from: offset + 1))
            let value = code.skippingWhitespace(from: offset + 1)
            if language == .kotlin, ["Modifier", "modifier"].contains(code.identifier(at: value)) { modifiers[name] = value }
        }
    }

    /// The value of a number, `size`, `Self.size` or `Metrics.size`.
    func number(_ text: String) -> Double? {
        if let value = literal(text) { return value }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        switch parts.count {
        case 1: return values[parts[0]]
        case 2 where types.contains(parts[0]): return values[parts[1]]
        default: return nil
        }
    }

    /// A number, or in Kotlin a size such as `24.dp`.
    private func literal(_ text: String) -> Double? {
        var text = text
        if language == .kotlin {
            guard text.hasSuffix(".dp") else { return nil }
            text.removeLast(3)
            if text.hasSuffix("f") { text.removeLast() }
        }
        guard let first = text.utf8.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) else { return nil }
        return Double(text.filter { $0 != "_" })
    }

    /// Whether a function or closure in the file reuses the name for an input.
    private static func isParameter(_ name: String, declaredAt end: Int, in code: MaskedSource) -> Bool {
        code.matches(of: [name]).contains { match in
            guard match.end != end else { return false }
            let next = code.skippingWhitespace(from: match.end)
            if code.byte(at: next) == .colon {
                let start = code.skippingWhitespace(from: next + 1)
                let type = code.identifier(at: start)
                // `size: CGFloat` is an input, but `size: Metrics.size` is a value.
                let member = code.byte(at: start + type.utf8.count) == .dot
                    ? code.identifier(at: start + type.utf8.count + 1) : ""
                return (type.first?.isUppercase ?? false) && !(member.first?.isLowercase ?? false)
            }
            return endsInputs(next, in: code) || (code.byte(at: next) == UInt8(ascii: ",") && isClosureInput(next, in: code))
        }
    }

    /// Whether the list containing the comma at `offset` ends in `in`.
    private static func isClosureInput(_ offset: Int, in code: MaskedSource) -> Bool {
        var offset = offset
        while code.byte(at: offset) == UInt8(ascii: ",") {
            offset = code.skippingWhitespace(from: offset + 1)
            let name = code.identifier(at: offset)
            guard !name.isEmpty else { return false }
            offset = code.skippingWhitespace(from: offset + name.utf8.count)
        }
        return endsInputs(offset, in: code)
    }

    /// `{ size in … }` in Swift, or `{ size -> … }` in Kotlin.
    private static func endsInputs(_ offset: Int, in code: MaskedSource) -> Bool {
        code.identifier(at: offset) == "in"
            || (code.byte(at: offset) == UInt8(ascii: "-") && code.byte(at: offset + 1) == UInt8(ascii: ">"))
    }

    /// Whether this is a Kotlin constructor's `val size: Dp = 24.dp`, which a
    /// caller can change.
    private static func isDefaultValue(_ end: Int, in code: MaskedSource) -> Bool {
        var offset = end - 1
        while let byte = code.byte(at: offset), byte.isIdentifier || byte.isWhitespace { offset -= 1 }
        return code.byte(at: offset) == .openParen || code.byte(at: offset) == .comma
    }
}

private extension MaskedSource {
    /// Each name that follows `keyword`, and the offset just past it.
    func names(after keyword: String) -> [(name: String, end: Int)] {
        matches(of: [keyword]).compactMap { match in
            let start = skippingWhitespace(from: match.end)
            let name = identifier(at: start)
            return name.isEmpty ? nil : (name, start + name.utf8.count)
        }
    }

    func restOfStatement(from start: Int) -> String {
        let bytes = bytes[min(start, bytes.count)...].prefix { $0 != .newline && $0 != UInt8(ascii: ";") && $0 != .closeBrace }
        return String(decoding: bytes.filter { !$0.isWhitespace }, as: UTF8.self)
    }
}
