/// Flags buttons and links that are clearly smaller than the minimum target.
///
/// A small `.frame` is often fine: a 20pt icon can sit inside a large row. So a
/// frame is flagged only when it sizes the control itself, or when it is inside
/// the label and `.contentShape` makes it the tappable area. A control with
/// padding, or with any frame that meets the minimum, is left alone.
enum TouchTargetRule {
    private struct Frame {
        let offset: Int
        let dimensions: [String: Double]
        /// On the control itself, rather than somewhere inside it.
        let sizesControl: Bool
        let definesTapArea: Bool
    }

    private struct Control {
        var frames: [Frame] = []
        var hasPadding = false
        var isNotTappable = false
    }

    static func findings(in code: MaskedSource, path: String, minimum: Double) -> [Finding] {
        ["Button", "NavigationLink"]
            .flatMap { name in ["(", "{"].flatMap { code.matches(of: [name, $0]) } }
            .filter { code.byte(at: $0.start - 1) != .dot }
            .flatMap { findings(for: control(in: code, from: $0.end - 1), in: code, path: path, minimum: minimum) }
    }

    private static func findings(
        for control: Control, in code: MaskedSource, path: String, minimum: Double
    ) -> [Finding] {
        let meetsMinimum = control.frames.contains { frame in
            frame.dimensions.contains { !$0.key.hasPrefix("max") && $0.value >= minimum }
        }
        guard !control.hasPadding, !control.isNotTappable, !meetsMinimum else { return [] }

        return control.frames.compactMap { frame in
            let small = frame.dimensions.filter { $0.value < minimum }
            let isTooSmall = frame.sizesControl
                ? !small.isEmpty
                : frame.definesTapArea && small["width"] != nil && small["height"] != nil
            guard isTooSmall else { return nil }

            let sizes = small.sorted { $0.key > $1.key }.map { "\($0.key) \(format($0.value))" }
            return Finding(
                rule: .touchTarget,
                path: path,
                line: code.line(at: frame.offset),
                message: "touch target is too small (\(sizes.joined(separator: ", "))); make it at least \(format(minimum))×\(format(minimum))pt"
            )
        }
    }

    // MARK: Parsing

    /// Reads a control from its first bracket through its last modifier.
    private static func control(in code: MaskedSource, from start: Int) -> Control {
        var control = Control()
        var offset = start
        while let byte = code.byte(at: offset) {
            if byte == .openParen || byte == .openBrace {
                let end = code.endOfBrackets(from: offset)
                collectFrames(in: code, range: offset..<end, into: &control)
                offset = end
            } else if byte == .dot {
                let name = code.identifier(at: offset + 1)
                guard !name.isEmpty else { break }
                let arguments = code.skippingWhitespace(from: offset + 1 + name.utf8.count)
                switch name {
                case "frame": control.frames.append(frame(in: code, at: offset, arguments: arguments, sizesControl: true))
                case "padding": control.hasPadding = true
                case "hidden": control.isNotTappable = true
                case "allowsHitTesting": control.isNotTappable = code.identifier(at: arguments + 1) == "false"
                default: break
                }
                // Modifier contents, such as a background, don't size the control.
                offset = endOfArguments(in: code, from: arguments)
            } else {
                // `} label: {` continues the control; anything else ends it.
                let name = code.identifier(at: offset)
                let colon = code.skippingWhitespace(from: offset + name.utf8.count)
                guard !name.isEmpty, code.byte(at: colon) == UInt8(ascii: ":") else { break }
                let next = code.skippingWhitespace(from: colon + 1)
                guard code.byte(at: next) == .openBrace else { break }
                offset = next
            }
            offset = code.skippingWhitespace(from: offset)
        }
        return control
    }

    private static func collectFrames(in code: MaskedSource, range: Range<Int>, into control: inout Control) {
        for offset in range where code.bytes[offset] == .dot && code.identifier(at: offset + 1) == "frame" {
            let arguments = code.skippingWhitespace(from: offset + 1 + "frame".utf8.count)
            control.frames.append(frame(in: code, at: offset, arguments: arguments, sizesControl: false))
        }
    }

    private static func frame(in code: MaskedSource, at offset: Int, arguments: Int, sizesControl: Bool) -> Frame {
        let end = code.endOfBrackets(from: arguments)
        return Frame(
            offset: offset,
            dimensions: dimensions(in: String(decoding: code.bytes[min(arguments + 1, end)..<end].dropLast(), as: UTF8.self)),
            sizesControl: sizesControl,
            definesTapArea: chain(in: code, from: end, contains: "contentShape")
        )
    }

    /// The dimensions written as plain numbers; `.infinity`, names and
    /// calculations can't be judged from source.
    private static func dimensions(in arguments: String) -> [String: Double] {
        var result: [String: Double] = [:]
        for argument in arguments.split(separator: ",") {
            let parts = argument.split(separator: ":").map { $0.filter { !$0.isWhitespace } }
            if parts.count == 2, let value = Double(parts[1]) { result[parts[0]] = value }
        }
        return result
    }

    private static func chain(in code: MaskedSource, from start: Int, contains modifier: String) -> Bool {
        var offset = code.skippingWhitespace(from: start)
        while code.byte(at: offset) == .dot {
            let name = code.identifier(at: offset + 1)
            if name == modifier { return true }
            if name.isEmpty { return false }
            offset = endOfArguments(in: code, from: offset + 1 + name.utf8.count)
        }
        return false
    }

    /// Skips a modifier's `(…)` and trailing `{…}`, when it has them.
    private static func endOfArguments(in code: MaskedSource, from start: Int) -> Int {
        var offset = code.skippingWhitespace(from: start)
        for bracket in [UInt8.openParen, .openBrace] where code.byte(at: offset) == bracket {
            offset = code.skippingWhitespace(from: code.endOfBrackets(from: offset))
        }
        return offset
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String(value)
    }
}
