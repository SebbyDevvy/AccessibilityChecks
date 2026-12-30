/// The Jetpack Compose controls the rules know about.
enum ComposeControls {
    static let names = [
        "IconButton", "FilledIconButton", "FilledTonalIconButton", "OutlinedIconButton",
        "IconToggleButton", "FilledIconToggleButton", "FilledTonalIconToggleButton", "OutlinedIconToggleButton",
        "Button", "ElevatedButton", "FilledTonalButton", "OutlinedButton", "TextButton",
        "ToggleButton", "ElevatedToggleButton", "TonalToggleButton", "OutlinedToggleButton",
        "FloatingActionButton", "SmallFloatingActionButton", "MediumFloatingActionButton", "LargeFloatingActionButton",
        "ToggleFloatingActionButton"
    ]

    /// Containers that are controls when they're given an action.
    static let containers = ["Surface", "Card", "ElevatedCard", "OutlinedCard"]

    /// Modifiers that make any composable a control.
    static let modifiers: Set<String> = ["clickable", "combinedClickable", "toggleable", "selectable"]
}

/// An argument in a Kotlin call. `name` is nil when it's passed by position.
struct KotlinArgument {
    let name: String?
    let value: Range<Int>
}

struct ComposeControl {
    let offset: Int
    let arguments: [KotlinArgument]
    let content: Range<Int>?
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

    /// Every call to a control: its place, its arguments and what it shows.
    func composeControls() -> [ComposeControl] {
        (ComposeControls.names + ComposeControls.containers).flatMap { name in
            matches(of: [name, "("]).compactMap { site -> ComposeControl? in
                let call = call(from: site.end - 1)
                let arguments = call.arguments.map { kotlinArguments(in: $0) } ?? []
                let isControl = ComposeControls.names.contains(name)
                    || arguments.contains { ["onClick", "onCheckedChange"].contains($0.name) }
                return isControl ? ComposeControl(offset: site.start, arguments: arguments, content: content(of: call, arguments)) : nil
            }
        }
    }

    /// The trailing closure, or `content = { … }`.
    func content(of call: Call, _ arguments: [KotlinArgument]) -> Range<Int>? {
        if let body = call.closures.last?.body { return body }
        guard let value = arguments.first(where: { $0.name == "content" })?.value else { return nil }
        let start = skippingWhitespace(from: value.lowerBound)
        guard byte(at: start) == .openBrace else { return nil }
        return start + 1..<max(start + 1, endOfBrackets(from: start) - 1)
    }

    /// The modifiers on a chain that starts with `Modifier`, `modifier` or a
    /// `val` that holds one.
    func composeModifiers(from start: Int) -> [Modifier]? {
        let start = skippingWhitespace(from: start)
        let head = identifier(at: start)
        let rest = modifiers(from: start + head.utf8.count)
        if head == "Modifier" || head == "modifier" { return rest }
        guard let value = modifierConstants[head] else { return nil }
        return modifiers(from: value + identifier(at: value).utf8.count) + rest
    }
}
