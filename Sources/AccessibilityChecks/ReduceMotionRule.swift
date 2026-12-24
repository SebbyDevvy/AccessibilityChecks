/// Flags a file that animates but never mentions Reduce Motion.
///
/// This works per file: it can tell that a check is missing, not that each
/// animation uses it correctly.
enum ReduceMotionRule {
    static func findings(in code: MaskedSource, path: String) -> [Finding] {
        // Covers `accessibilityReduceMotion`, `isReduceMotionEnabled` and a
        // `reduceMotion` value passed in by the caller.
        let text = String(decoding: code.bytes, as: UTF8.self).lowercased()
        guard !text.contains("reducemotion") else { return [] }

        let sites = code.matches(of: ["withAnimation", "("])
            + code.matches(of: ["withAnimation", "{"])
            + code.matches(of: [".", "animation", "("])

        let lines = sites
            .filter { !turnsAnimationOff(code, argumentsStart: $0.end) }
            .map { code.line(at: $0.start) }
            .filter { !code.ignoredLines.contains($0) }

        guard let line = lines.min() else { return [] }
        return [Finding(
            rule: .reduceMotion,
            path: path,
            line: line,
            message: "this file animates but never checks Reduce Motion; read @Environment(\\.accessibilityReduceMotion) and skip or soften the animation"
        )]
    }

    private static func turnsAnimationOff(_ code: MaskedSource, argumentsStart: Int) -> Bool {
        var offset = code.skippingWhitespace(from: argumentsStart)
        if code.byte(at: offset) == .dot { offset += 1 }
        return ["nil", "none"].contains(code.identifier(at: offset))
    }
}
