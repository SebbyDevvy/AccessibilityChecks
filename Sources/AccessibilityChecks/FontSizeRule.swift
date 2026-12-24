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
                let value = code.byte(at: code.skippingWhitespace(from: match.end))
                let isLiteral = value.map { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } ?? false
                guard isLiteral || flagsNonLiterals else { return nil }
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
