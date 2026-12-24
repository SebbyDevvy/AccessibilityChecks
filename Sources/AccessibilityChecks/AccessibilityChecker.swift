import Foundation

/// Runs the accessibility rules over SwiftUI or Jetpack Compose source.
public struct AccessibilityChecker: Sendable {
    public var rules: Set<Rule>

    /// The smallest allowed width and height, in points, for a button or link.
    public var minimumTouchTarget: Double

    /// The smallest allowed width and height, in dp, for a Jetpack Compose control.
    public var minimumAndroidTouchTarget: Double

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
        checksEveryAnimation: Bool = false,
        minimumAndroidTouchTarget: Double = 48
    ) {
        self.rules = rules
        self.minimumTouchTarget = minimumTouchTarget
        self.flagsNonLiteralFontSizes = flagsNonLiteralFontSizes
        self.checksEveryAnimation = checksEveryAnimation
        self.minimumAndroidTouchTarget = minimumAndroidTouchTarget
    }

    /// Checks one file's source. `path` labels the findings, and one that ends in
    /// `.kt` means the source is Kotlin.
    ///
    /// A `// a11y:ignore` comment silences findings on its own line and on the
    /// line below it.
    public func findings(in source: String, path: String) -> [Finding] {
        let language = Language(path: path)
        let code = MaskedSource(source, language: language)
        let findings = switch language {
        case .swift: swiftFindings(in: code, path: path)
        case .kotlin: composeFindings(in: code, path: path)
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

    private func swiftFindings(in code: MaskedSource, path: String) -> Set<Finding> {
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
    }

    /// Compose animations follow Android's "Remove animations" setting on their
    /// own, so `reduceMotion` has nothing to check here.
    private func composeFindings(in code: MaskedSource, path: String) -> Set<Finding> {
        var findings: Set<Finding> = []
        if rules.contains(.fontSize) {
            findings.formUnion(ComposeFontSizeRule.findings(in: code, path: path))
        }
        if rules.contains(.touchTarget) {
            findings.formUnion(ComposeTouchTargetRule.findings(in: code, path: path, minimum: minimumAndroidTouchTarget))
        }
        if rules.contains(.talkBackLabel) {
            findings.formUnion(ComposeLabelRule.findings(in: code, path: path))
        }
        return findings
    }

    /// Checks every Swift and Kotlin file in `tree`.
    ///
    /// Throws `UnreadableFiles` when a file can't be read, after checking the rest.
    public func findings(in tree: SourceTree) throws -> [Finding] {
        var findings: [Finding] = []
        var unreadable: [String] = []
        for file in try tree.sourceFiles() {
            let path = tree.relativePath(of: file)
            if let source = try? String(contentsOf: file, encoding: .utf8) {
                findings += self.findings(in: source, path: path)
            } else {
                unreadable.append(path)
            }
        }
        guard unreadable.isEmpty else { throw UnreadableFiles(paths: unreadable, findings: findings) }
        return findings
    }
}

/// Some files couldn't be checked, so a clean result can't be trusted.
public struct UnreadableFiles: Error, CustomStringConvertible {
    public let paths: [String]
    /// What was found in the other files.
    public let findings: [Finding]

    public var description: String {
        "couldn't read \(paths.joined(separator: ", ")); check that each file is UTF-8 text and that you can open it"
    }
}
