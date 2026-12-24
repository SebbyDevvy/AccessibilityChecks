/// Flags fonts that keep one size whatever the reader's text size setting is.
enum FontSizeRule {
    private static let calls: [(tokens: [String], name: String)] = [
        ([".", "system", "(", "size", ":"], ".system(size:)"),
        (["systemFont", "(", "ofSize", ":"], "systemFont(ofSize:)"),
        (["boldSystemFont", "(", "ofSize", ":"], "boldSystemFont(ofSize:)"),
        (["italicSystemFont", "(", "ofSize", ":"], "italicSystemFont(ofSize:)"),
        (["monospacedSystemFont", "(", "ofSize", ":"], "monospacedSystemFont(ofSize:)"),
        (["monospacedDigitSystemFont", "(", "ofSize", ":"], "monospacedDigitSystemFont(ofSize:)"),
        // Of the `.custom` fonts, only this one never scales.
        (["fixedSize", ":"], ".custom(_:fixedSize:)")
    ]

    static func findings(in code: MaskedSource, path: String, flagsNonLiterals: Bool) -> [Finding] {
        calls.flatMap { call in
            code.matches(of: call.tokens).compactMap { match in
                let isFixed = code.number(code.argument(at: match.end)) != nil
                guard isFixed || flagsNonLiterals else { return nil }
                return Finding(
                    rule: .fontSize,
                    path: path,
                    line: code.line(at: match.start),
                    message: "\(call.name) doesn't follow the reader's text size; use a text style such as .body, or scale the size with @ScaledMetric"
                )
            }
        }
    }
}

private extension MaskedSource {
    /// The argument starting at `start`, without spaces.
    func argument(at start: Int) -> String {
        var end = start
        while let byte = byte(at: end), byte != UInt8(ascii: ","), !byte.isClosingBracket {
            end = byte.isOpeningBracket ? endOfBrackets(from: end) : end + 1
        }
        return String(decoding: bytes[start..<end].filter { !$0.isWhitespace }, as: UTF8.self)
    }
}
