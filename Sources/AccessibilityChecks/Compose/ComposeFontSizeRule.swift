/// Flags text sized in dp. Text in sp follows the reader's font size setting, but
/// `16.dp.toSp()` cancels it out.
enum ComposeFontSizeRule {
    static func findings(in code: MaskedSource, path: String) -> [Finding] {
        code.matches(of: [".", "toSp", "("]).compactMap { match in
            var start = match.start
            while let byte = code.byte(at: start - 1), byte.isIdentifier || byte == .dot { start -= 1 }
            guard code.number(code.compactText(in: start..<match.start)) != nil else { return nil }
            return Finding(
                rule: .fontSize,
                path: path,
                line: code.line(at: start),
                message: "a dp size converted with toSp() doesn't follow the reader's font size; use sp, such as 16.sp, or a MaterialTheme text style"
            )
        }
    }
}
