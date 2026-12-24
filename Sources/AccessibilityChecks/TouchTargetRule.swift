/// Flags controls that are clearly smaller than the minimum target.
///
/// A small `.frame` is often fine: a 20pt icon can sit inside a large row. So a
/// frame is flagged only when it sizes the control itself, or when a
/// `.contentShape` or `.onTapGesture` makes it the tappable area. A control is
/// left alone when it has padding or when another frame makes it big enough.
enum TouchTargetRule {
    private static let controls = ["Button", "NavigationLink", "Menu", "Link", "ShareLink"]

    private enum Axis: CaseIterable {
        case width, height

        var labels: [String] {
            switch self {
            case .width: ["width", "minWidth", "maxWidth"]
            case .height: ["height", "minHeight", "maxHeight"]
            }
        }
    }

    private struct Frame {
        let offset: Int
        let dimensions: [String: Double]

        /// The dimensions under `minimum`, on axes that `others` don't enlarge.
        func smallDimensions(minimum: Double, enlargedBy others: [Frame]) -> [String: Double] {
            let axes = Axis.allCases.filter { axis in
                !others.contains { frame in
                    axis.labels.contains { !$0.hasPrefix("max") && frame.dimensions[$0, default: 0] >= minimum }
                }
            }
            return dimensions.filter { dimension in
                dimension.value < minimum && axes.contains { $0.labels.contains(dimension.key) }
            }
        }
    }

    static func findings(in code: MaskedSource, path: String, minimum: Double) -> [Finding] {
        let small = controls
            .flatMap { name in ["(", "{"].flatMap { code.matches(of: [name, $0]) } }
            .filter { code.byte(at: $0.start - 1) != .dot }
            .flatMap { smallFrames(ofControlAt: $0.end - 1, in: code, minimum: minimum) }
            + smallTapGestures(in: code, minimum: minimum)

        return small.map { frame in
            let sizes = frame.dimensions.sorted { $0.key > $1.key }.map { "\($0.key) \(format($0.value))" }
            return Finding(
                rule: .touchTarget,
                path: path,
                line: code.line(at: frame.offset),
                message: "touch target is too small (\(sizes.joined(separator: ", "))); make it at least \(format(minimum))×\(format(minimum))pt"
            )
        }
    }

    // MARK: Finding small frames

    /// `start` is the control's first bracket.
    private static func smallFrames(ofControlAt start: Int, in code: MaskedSource, minimum: Double) -> [Frame] {
        let end = code.call(from: start).end
        let modifiers = code.modifiers(from: end)
        guard !modifiers.contains(where: { enlargesOrDisables($0, in: code) }) else { return [] }

        // A background or sheet attached to the control doesn't size it, so only
        // the control's own modifiers and contents are read.
        let outer = modifiers.filter { $0.name == "frame" }
        let inner = (start..<end)
            .filter { code.bytes[$0] == .dot && code.identifier(at: $0 + 1) == "frame" }
            .compactMap { code.modifiers(from: $0).first }
        let all = (outer + inner).map { frame($0, in: code) }

        let tapAreas = inner.filter { definesTapArea($0, in: code) }.map { frame($0, in: code) }.filter { frame in
            Axis.allCases.allSatisfy { axis in axis.labels.contains { frame.dimensions[$0] != nil } }
        }
        return (outer.map { frame($0, in: code) } + tapAreas).compactMap { tooSmall($0, among: all, minimum: minimum) }
    }

    /// Finds `.frame(…)` followed by `.onTapGesture` on the same view.
    private static func smallTapGestures(in code: MaskedSource, minimum: Double) -> [Frame] {
        code.matches(of: [".", "frame", "("]).compactMap { match in
            let modifiers = code.modifiers(from: match.start)
            guard let tap = modifiers.firstIndex(where: { $0.name == "onTapGesture" }) else { return nil }
            // A later `.allowsHitTesting(false)` still matters, so read them all.
            guard !modifiers.contains(where: { enlargesOrDisables($0, in: code) }) else { return nil }
            let frames = modifiers[..<tap].filter { $0.name == "frame" }.map { frame($0, in: code) }
            return frames.first.flatMap { tooSmall($0, among: frames, minimum: minimum) }
        }
    }

    private static func tooSmall(_ frame: Frame, among frames: [Frame], minimum: Double) -> Frame? {
        let small = frame.smallDimensions(minimum: minimum, enlargedBy: frames)
        return small.isEmpty ? nil : Frame(offset: frame.offset, dimensions: small)
    }

    private static func enlargesOrDisables(_ modifier: MaskedSource.Modifier, in code: MaskedSource) -> Bool {
        switch modifier.name {
        case "padding", "hidden": true
        case "allowsHitTesting": code.identifiers(in: modifier.arguments) == ["false"]
        case "contentShape": isInset(modifier, in: code)
        default: false
        }
    }

    private static func definesTapArea(_ frame: MaskedSource.Modifier, in code: MaskedSource) -> Bool {
        let shape = code.modifiers(from: frame.offset).first { $0.name == "contentShape" }
        return shape.map { !isInset($0, in: code) } ?? false
    }

    /// `.contentShape(Rectangle().inset(by: -10))` grows the tappable area.
    private static func isInset(_ shape: MaskedSource.Modifier, in code: MaskedSource) -> Bool {
        code.identifiers(in: shape.arguments).contains("inset")
    }

    // MARK: Parsing

    /// Reads the dimensions that are numbers or simple constants. Others, such as
    /// `.infinity` and calculations, can't be judged from source.
    private static func frame(_ modifier: MaskedSource.Modifier, in code: MaskedSource) -> Frame {
        var dimensions: [String: Double] = [:]
        let text = String(decoding: code.bytes[modifier.arguments].dropFirst().dropLast(), as: UTF8.self)
        for argument in text.split(separator: ",") {
            let parts = argument.split(separator: ":").map { $0.filter { !$0.isWhitespace } }
            if parts.count == 2, let value = code.number(parts[1]) { dimensions[parts[0]] = value }
        }
        return Frame(offset: modifier.offset, dimensions: dimensions)
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String(value)
    }
}
