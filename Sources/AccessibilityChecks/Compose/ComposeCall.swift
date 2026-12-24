/// The Jetpack Compose controls the rules know about.
enum ComposeControls {
    static let names = [
        "IconButton", "FilledIconButton", "FilledTonalIconButton", "OutlinedIconButton",
        "IconToggleButton", "FilledIconToggleButton", "FilledTonalIconToggleButton", "OutlinedIconToggleButton",
        "Button", "ElevatedButton", "FilledTonalButton", "OutlinedButton", "TextButton",
        "FloatingActionButton", "SmallFloatingActionButton", "LargeFloatingActionButton"
    ]

    /// Modifiers that make any composable a control.
    static let modifiers: Set<String> = ["clickable", "combinedClickable", "toggleable", "selectable"]
}

/// An argument in a Kotlin call. `name` is nil when it's passed by position.
struct KotlinArgument {
    let name: String?
    let value: Range<Int>
}

extension MaskedSource {
    /// Splits what's between a call's parentheses.
    func kotlinArguments(in range: Range<Int>) -> [KotlinArgument] {
        var arguments: [KotlinArgument] = []
        var start = range.lowerBound
        var offset = start
        while offset <= range.upperBound {
            if offset == range.upperBound || bytes[offset] == .comma {
                let nameStart = skippingWhitespace(from: start)
                let name = identifier(at: nameStart)
                let equals = skippingWhitespace(from: nameStart + name.utf8.count)
                let isNamed = !name.isEmpty && equals < offset && bytes[equals] == .equals && byte(at: equals + 1) != .equals
                let value = isNamed ? equals + 1..<offset : start..<offset
                if value.contains(where: { !bytes[$0].isWhitespace }) {
                    arguments.append(KotlinArgument(name: isNamed ? name : nil, value: value))
                }
                offset += 1
                start = offset
            } else if bytes[offset].isOpeningBracket {
                offset = min(endOfBrackets(from: offset), range.upperBound)
            } else {
                offset += 1
            }
        }
        return arguments
    }

    /// The source in `range`, without spaces.
    func compactText(in range: Range<Int>) -> String {
        String(decoding: bytes[range].filter { !$0.isWhitespace }, as: UTF8.self)
    }

    /// The modifiers on a chain that starts with `Modifier` or `modifier`.
    func composeModifiers(from start: Int) -> [Modifier]? {
        let start = skippingWhitespace(from: start)
        let head = identifier(at: start)
        guard head == "Modifier" || head == "modifier" else { return nil }
        return modifiers(from: start + head.utf8.count)
    }
}
