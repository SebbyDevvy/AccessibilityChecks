import AccessibilityChecks
import Foundation

let usage = """
Usage: accessibility-checks [options] [path ...]

Checks the Swift files in each path (default: the current folder).

Options:
  --only <rule>        Run one rule. Repeat to run several.
                       Rules: \(Rule.allCases.map(\.rawValue).joined(separator: ", "))
  --exclude <name>     Skip files or folders with this name. Repeatable.
                       Test folders, Pods, Carthage and DerivedData are
                       always skipped.
  --min-target <pt>    Smallest allowed touch target (default: 44).
  --strict-fonts       Also flag font sizes that come from a variable.
  --help               Show this help.

Exit codes: 0 nothing found, 1 problems found, 2 could not run.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(2)
}

var checker = AccessibilityChecker()
var only: Set<Rule> = []
var exclusions: Set<String> = []
var paths: [String] = []

var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    func value() -> String {
        guard let value = arguments.popFirst() else { fail("\(argument) needs a value") }
        return value
    }
    switch argument {
    case "--help", "-h":
        print(usage)
        exit(0)
    case "--only":
        let name = value()
        guard let rule = Rule(rawValue: name) else { fail("unknown rule \(name)") }
        only.insert(rule)
    case "--exclude":
        exclusions.insert(value())
    case "--min-target":
        guard let points = Double(value()), points > 0 else { fail("--min-target needs a positive number") }
        checker.minimumTouchTarget = points
    case "--strict-fonts":
        checker.flagsNonLiteralFontSizes = true
    case _ where argument.hasPrefix("-"):
        fail("unknown option \(argument)")
    default:
        paths.append(argument)
    }
}
if !only.isEmpty { checker.rules = only }

do {
    var findings: Set<Finding> = []
    for path in paths.isEmpty ? ["."] : paths {
        let url = URL(fileURLWithPath: path)
        let base = SourceTree(root: url)
        findings.formUnion(try checker.findings(
            in: SourceTree(root: url, excluding: base.exclusions.union(exclusions))
        ).map {
            // Absolute paths let Xcode link each warning to its line.
            Finding(
                rule: $0.rule,
                path: $0.path.hasPrefix("/") ? $0.path : base.root.appending(path: $0.path).path,
                line: $0.line,
                message: $0.message
            )
        })
    }
    for finding in findings.sorted(by: { ($0.path, $0.line) < ($1.path, $1.line) }) { print(finding) }
    exit(findings.isEmpty ? 0 : 1)
} catch {
    fail("\(error)")
}
