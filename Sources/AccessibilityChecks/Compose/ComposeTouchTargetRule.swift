/// Flags controls given less space than the minimum target.
///
/// Compose lets people tap slightly outside a small control, but that extra area
/// can overlap the next control. A control is left alone when it has padding or
/// asks for more space, such as with `minimumInteractiveComponentSize()`.
enum ComposeTouchTargetRule {
    /// Modifiers that may give the control more room than its size says.
    private static let roomy: Set<String> = [
        "minimumInteractiveComponentSize", "sizeIn", "widthIn", "heightIn", "defaultMinSize", "padding", "then"
    ]

    static func findings(in code: MaskedSource, path: String, minimum: Double) -> [Finding] {
        (controlModifiers(in: code) + clickableModifiers(in: code)).compactMap { modifiers in
            guard modifiers.allSatisfy({ !roomy.contains($0.name) }) else { return nil }
            // The first size wins; later ones can't make the control bigger.
            let sizes = modifiers.map { (offset: $0.offset, size: size(of: $0, in: code)) }
            let width = sizes.first { $0.size.width != nil }
            let height = sizes.first { $0.size.height != nil }
            let small = [("width", width?.size.width, width?.offset), ("height", height?.size.height, height?.offset)]
                .compactMap { name, value, offset -> (name: String, value: Double, offset: Int)? in
                    guard let value = value.flatMap({ $0 }), value < minimum, let offset else { return nil }
                    return (name, value, offset)
                }
            guard let first = small.first else { return nil }
            let text = small.map { "\($0.name) \(format($0.value))" }.joined(separator: ", ")
            return Finding(
                rule: .touchTarget,
                path: path,
                line: code.line(at: first.offset),
                message: "touch target is too small (\(text)), so taps can land on a neighbor; make it at least \(format(minimum))×\(format(minimum))dp"
            )
        }
    }

    /// `IconButton(onClick = …, modifier = Modifier.size(24.dp))`
    private static func controlModifiers(in code: MaskedSource) -> [[MaskedSource.Modifier]] {
        ComposeControls.names.flatMap { code.matches(of: [$0, "("]) }.compactMap { site in
            guard let range = code.call(from: site.end - 1).arguments else { return nil }
            return code.kotlinArguments(in: range).lazy
                .filter { $0.name == nil || $0.name == "modifier" }
                .compactMap { code.composeModifiers(from: $0.value.lowerBound) }
                .first
        }
    }

    /// `Modifier.size(24.dp).clickable { … }`
    private static func clickableModifiers(in code: MaskedSource) -> [[MaskedSource.Modifier]] {
        ["Modifier", "modifier"].flatMap { code.matches(of: [$0]) }.compactMap { site in
            code.composeModifiers(from: site.start).flatMap { modifiers in
                modifiers.contains { ComposeControls.modifiers.contains($0.name) } ? modifiers : nil
            }
        }
    }

    /// The exact sizes a modifier sets, when they're numbers or simple constants.
    private static func size(of modifier: MaskedSource.Modifier, in code: MaskedSource) -> (width: Double??, height: Double??) {
        let range = modifier.arguments.dropFirst().dropLast()
        let arguments = code.kotlinArguments(in: range)
        func value(_ name: String, at index: Int) -> Double? {
            let argument = arguments.first { $0.name == name } ?? (index < arguments.count && arguments[index].name == nil ? arguments[index] : nil)
            return argument.flatMap { code.number(code.compactText(in: $0.value)) }
        }
        switch modifier.name {
        case "size", "requiredSize":
            let isSquare = arguments.count == 1
            return (.some(value(isSquare ? "size" : "width", at: 0)), .some(value(isSquare ? "size" : "height", at: isSquare ? 0 : 1)))
        case "width", "requiredWidth":
            return (.some(value("width", at: 0)), nil)
        case "height", "requiredHeight":
            return (nil, .some(value("height", at: 0)))
        case "fillMaxSize":
            return (.some(nil), .some(nil))
        case "fillMaxWidth", "weight":
            return (.some(nil), nil)
        case "fillMaxHeight":
            return (nil, .some(nil))
        default:
            return (nil, nil)
        }
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String(value)
    }
}
