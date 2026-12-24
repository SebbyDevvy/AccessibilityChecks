/// The rules the checker can run.
public enum Rule: String, CaseIterable, Sendable {
    /// Fonts with a fixed point size, which ignore Dynamic Type.
    case fontSize = "font-size"
    /// Buttons and links sized below the minimum touch target.
    case touchTarget = "touch-target"
    /// Files that animate without reading Reduce Motion.
    case reduceMotion = "reduce-motion"
}

/// One rule violation. Its description uses the compiler's `path:line:` format,
/// so Xcode and most editors can link to it.
public struct Finding: Hashable, Sendable, CustomStringConvertible {
    public let rule: Rule
    public let path: String
    public let line: Int
    public let message: String

    public init(rule: Rule, path: String, line: Int, message: String) {
        self.rule = rule
        self.path = path
        self.line = line
        self.message = message
    }

    public var description: String {
        "\(path):\(line): warning: \(message) [\(rule.rawValue)]"
    }
}
