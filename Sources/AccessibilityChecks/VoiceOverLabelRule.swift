/// Flags controls that show only an image and have no VoiceOver label.
///
/// A control is flagged only when its label is made entirely of images, shapes
/// and containers. Anything else, such as a custom view, might contain text.
enum VoiceOverLabelRule {
    private static let controls = ["Button", "NavigationLink", "Menu", "Link", "ShareLink", "Toggle"]

    private static let textless: Set<String> = [
        "Image", "Circle", "Ellipse", "Rectangle", "RoundedRectangle", "Capsule", "Color", "Spacer",
        "HStack", "VStack", "ZStack", "Group"
    ]

    static func findings(in code: MaskedSource, path: String) -> [Finding] {
        controls
            .flatMap { name in ["(", "{"].flatMap { code.matches(of: [name, $0]) } }
            .filter { code.byte(at: $0.start - 1) != .dot }
            .filter { site in
                let call = code.call(from: site.end - 1)
                guard let label = label(of: call, in: code), showsOnlyImages(label, in: code) else { return false }
                let modifiers = code.modifiers(from: call.end)
                return !modifiers.contains { $0.name == "hidden" || mentionsLabel($0.name) }
                    && !modifiers.contains { mentionsLabel(in: $0.arguments, of: code) }
                    && !isLabeledElsewhere(site.start, in: code)
            }
            .map { site in
                Finding(
                    rule: .voiceOverLabel,
                    path: path,
                    line: code.line(at: site.start),
                    message: "this control shows only an image, so VoiceOver has to guess what it does; add .accessibilityLabel(_:) or use a title with systemImage:"
                )
            }
    }

    /// Whether the control is all there is to a helper such as `var closeButton`,
    /// in a file that adds a label somewhere. The label may be added where the
    /// helper is used, so it gets the benefit of the doubt.
    private static func isLabeledElsewhere(_ start: Int, in code: MaskedSource) -> Bool {
        var offset = start - 1
        while let byte = code.byte(at: offset), byte.isWhitespace { offset -= 1 }
        guard code.byte(at: offset) == .openBrace else { return false }
        let line = code.startOfLine(at: offset)
        let header = code.identifiers(in: line..<offset)
        guard header.contains("var") || header.contains("func"), !header.contains("body") else { return false }
        return !code.matches(of: [".", "accessibilityLabel"]).isEmpty
    }

    /// The closure that draws the control.
    private static func label(of call: MaskedSource.Call, in code: MaskedSource) -> Range<Int>? {
        if let label = call.closures.first(where: { $0.label == "label" }) { return label.body }
        // `Button(action: go) { … }` and `Link(destination: url) { … }`.
        let arguments = call.arguments.map { code.argumentLabels(in: $0) } ?? []
        guard !Set(arguments).isDisjoint(with: ["action", "destination", "value", "item", "isOn"]) else { return nil }
        return call.closures.first.flatMap { $0.label == nil ? $0.body : nil }
    }

    private static func showsOnlyImages(_ label: Range<Int>, in code: MaskedSource) -> Bool {
        guard code.identifiers(in: label).contains("Image"), !mentionsLabel(in: label, of: code) else { return false }

        var offset = label.lowerBound
        while offset < label.upperBound {
            let byte = code.bytes[offset]
            if byte == .openParen || byte == UInt8(ascii: "[") {
                offset = code.endOfBrackets(from: offset)
            } else if byte == .dot {
                // A modifier. Its closures, such as an overlay, are read too.
                offset += 1 + code.identifier(at: offset + 1).utf8.count
            } else if byte.isIdentifier {
                let name = code.identifier(at: offset)
                if name == "if" {
                    guard let body = code.bytes[offset..<label.upperBound].firstIndex(of: .openBrace) else { return false }
                    offset = body
                } else if name == "else" || textless.contains(name) {
                    offset += name.utf8.count
                } else {
                    return false
                }
            } else {
                offset += 1
            }
        }
        return true
    }

    /// Also accepts `title:` and `label:` inputs, which a custom modifier may read.
    private static func mentionsLabel(in range: Range<Int>, of code: MaskedSource) -> Bool {
        code.identifiers(in: range).contains(where: mentionsLabel)
            || code.argumentLabels(in: range.dropFirst(code.bytes[range].first == .openParen ? 1 : 0)).contains("title")
    }

    private static func mentionsLabel(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.hasPrefix("accessibility") || name.contains("label")
    }
}
