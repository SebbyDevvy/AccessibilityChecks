import Foundation

/// Runs the accessibility rules over Swift source.
public struct AccessibilityChecker: Sendable {
    public var rules: Set<Rule>

    /// The smallest allowed width and height, in points, for a button or link.
    public var minimumTouchTarget: Double

    /// Also flag `.system(size: someVariable)`. Off by default, because the
    /// variable may be a `@ScaledMetric`, which does follow Dynamic Type.
    public var flagsNonLiteralFontSizes: Bool

    /// Expect every animation to take Reduce Motion into account. Off by default,
    /// when it's enough for the view containing the animation to use it.
    public var checksEveryAnimation: Bool

    public init(
        rules: Set<Rule> = Set(Rule.allCases),
        minimumTouchTarget: Double = 44,
        flagsNonLiteralFontSizes: Bool = false,
        checksEveryAnimation: Bool = false
    ) {
        self.rules = rules
        self.minimumTouchTarget = minimumTouchTarget
        self.flagsNonLiteralFontSizes = flagsNonLiteralFontSizes
        self.checksEveryAnimation = checksEveryAnimation
    }

    /// Checks one file's source. `path` is only used to label the findings.
    ///
    /// A `// a11y:ignore` comment silences findings on its own line and on the
    /// line below it.
    public func findings(in source: String, path: String) -> [Finding] {
        let code = MaskedSource(source)
        var findings: Set<Finding> = []
        if rules.contains(.fontSize) {
            findings.formUnion(FontSizeRule.findings(in: code, path: path, flagsNonLiterals: flagsNonLiteralFontSizes))
        }
        if rules.contains(.touchTarget) {
            findings.formUnion(TouchTargetRule.findings(in: code, path: path, minimum: minimumTouchTarget))
        }
        if rules.contains(.reduceMotion) {
            findings.formUnion(ReduceMotionRule.findings(in: code, path: path, checksEveryAnimation: checksEveryAnimation))
        }
        if rules.contains(.voiceOverLabel) {
            findings.formUnion(VoiceOverLabelRule.findings(in: code, path: path))
        }
        return findings
            .filter { !code.ignoredLines.contains($0.line) }
            .map { finding in
                var finding = finding
                finding.code = code.text(ofLine: finding.line)
                return finding
            }
            .sorted { ($0.line, $0.message) < ($1.line, $1.message) }
    }

    /// Checks every Swift file in `tree`.
    public func findings(in tree: SourceTree) throws -> [Finding] {
        try tree.swiftFiles().flatMap { file in
            findings(in: try String(contentsOf: file, encoding: .utf8), path: tree.relativePath(of: file))
        }
    }
}
