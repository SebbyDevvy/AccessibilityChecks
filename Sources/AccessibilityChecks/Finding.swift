/// The rules the checker can run.
public enum Rule: String, CaseIterable, Sendable {
    /// Fonts with a fixed point size, which ignore Dynamic Type.
    case fontSize = "font-size"
    /// Buttons, links, menus and tap gestures below the minimum touch target.
    case touchTarget = "touch-target"
    /// Animations that ignore Reduce Motion.
    case reduceMotion = "reduce-motion"
    /// Controls that show only an image and have no VoiceOver label.
    case voiceOverLabel = "voiceover-label"
    /// Jetpack Compose controls that show only an image and have no TalkBack label.
    case talkBackLabel = "talkback-label"
}

/// One rule violation. Its description uses the compiler's `path:line:` format,
/// so Xcode and most editors can link to it.
public struct Finding: Hashable, Sendable, CustomStringConvertible {
    public let rule: Rule
    public var path: String
    public let line: Int
    public let message: String
    /// The line of source the finding is about, without its indentation.
    public internal(set) var code: String

    public init(rule: Rule, path: String, line: Int, message: String, code: String = "") {
        self.rule = rule
        self.path = path
        self.line = line
        self.message = message
        self.code = code
    }

    public var description: String {
        "\(path):\(line): warning: \(message) [\(rule.rawValue)]"
    }
}
