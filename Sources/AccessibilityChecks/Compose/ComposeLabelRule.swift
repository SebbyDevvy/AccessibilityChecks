/// Flags controls that show only images whose `contentDescription` is null or
/// empty, which leaves TalkBack with nothing to read.
///
/// Null is right for an image next to text, so a control is flagged only when it
/// contains nothing but images and layout. A custom composable might have text.
enum ComposeLabelRule {
    private static let images: Set<String> = ["Icon", "Image", "AsyncImage"]
    private static let textless: Set<String> = ["Box", "Row", "Column", "Spacer", "if", "else"]

    static func findings(in code: MaskedSource, path: String) -> [Finding] {
        (unlabeledControls(in: code) + unlabeledImages(in: code)).map { offset in
            Finding(
                rule: .talkBackLabel,
                path: path,
                line: code.line(at: offset),
                message: "this control shows only an image with no contentDescription, so TalkBack can't say what it does; describe the action"
            )
        }
    }

    /// `IconButton(onClick = …) { Icon(Icons.Default.Close, contentDescription = null) }`
    /// and `Box(Modifier.clickable { … }) { Icon(…) }`
    private static func unlabeledControls(in code: MaskedSource) -> [Int] {
        let boxes = ["Box", "Row", "Column"].flatMap { code.matches(of: [$0, "("]) }.compactMap { site -> ComposeControl? in
            let call = code.call(from: site.end - 1)
            guard let range = call.arguments, isClickable(range, in: code) else { return nil }
            let arguments = code.kotlinArguments(in: range)
            return ComposeControl(offset: site.start, arguments: arguments, content: code.content(of: call, arguments))
        }
        return (code.composeControls() + boxes).filter { control in
            guard let content = control.content else { return false }
            return !control.arguments.contains { $0.name != "content" && mentionsLabel(in: $0.value, of: code) }
                && !mentionsSemantics(in: content, of: code)
                && showsOnlyUnlabeledImages(content, in: code)
        }.map(\.offset)
    }

    /// `Icon(Icons.Default.Close, null, Modifier.clickable { … })`
    private static func unlabeledImages(in code: MaskedSource) -> [Int] {
        images.flatMap { code.matches(of: [$0, "("]) }.compactMap { site in
            guard let arguments = code.call(from: site.end - 1).arguments,
                  isClickable(arguments, in: code), hasNullDescription(arguments, in: code),
                  !mentionsSemantics(in: arguments, of: code)
            else { return nil }
            return site.start
        }
    }

    private static func showsOnlyUnlabeledImages(_ content: Range<Int>, in code: MaskedSource) -> Bool {
        var hasImage = false
        var offset = content.lowerBound
        while offset < content.upperBound {
            let byte = code.bytes[offset]
            if byte == .openParen {
                offset = code.endOfBrackets(from: offset)
            } else if byte.isIdentifier {
                let name = code.identifier(at: offset)
                offset += name.utf8.count
                if images.contains(name) {
                    guard code.byte(at: offset) == .openParen,
                          let arguments = code.call(from: offset).arguments, hasNullDescription(arguments, in: code)
                    else { return false }
                    hasImage = true
                } else if !textless.contains(name) {
                    return false
                }
            } else {
                offset += 1
            }
        }
        return hasImage
    }

    /// `contentDescription` is always the second input.
    private static func hasNullDescription(_ range: Range<Int>, in code: MaskedSource) -> Bool {
        let arguments = code.kotlinArguments(in: range)
        let description = arguments.first { $0.name == "contentDescription" }
            ?? (arguments.count > 1 && arguments[1].name == nil ? arguments[1] : nil)
        return description.map { code.compactText(in: $0.value) == "null" || code.isEmptyString($0.value) } ?? false
    }

    private static func isClickable(_ range: Range<Int>, in code: MaskedSource) -> Bool {
        code.kotlinArguments(in: range).contains { argument in
            code.composeModifiers(from: argument.value.lowerBound)?.contains { ComposeControls.modifiers.contains($0.name) } ?? false
        }
    }

    private static func mentionsLabel(in range: Range<Int>, of code: MaskedSource) -> Bool {
        mentionsSemantics(in: range, of: code) || code.identifiers(in: range).contains("contentDescription")
    }

    private static func mentionsSemantics(in range: Range<Int>, of code: MaskedSource) -> Bool {
        code.identifiers(in: range).contains { $0.lowercased().contains("semantics") }
    }
}
