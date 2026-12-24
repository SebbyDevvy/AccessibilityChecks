import AccessibilityChecks
import Foundation

let usage = """
Usage: accessibility-checks [options] [path ...]

Checks the Swift and Kotlin files in each path (default: the current folder).

Options:
  --only <rule>        Run one rule. Repeat to run several.
                       Rules: \(Rule.allCases.map(\.rawValue).joined(separator: ", "))
  --exclude <name>     Skip files or folders with this name. Repeatable.
                       Test folders, Pods, Carthage and DerivedData are
                       always skipped.
  --min-target <pt>    Smallest allowed touch target (default: 44).
  --min-android-target <dp>
                       Smallest allowed touch target in Kotlin (default: 48).
  --strict-fonts       Also flag font sizes that come from a variable.
  --strict-motion      Expect every animation to check Reduce Motion, not just
                       the view it's in.
  --write-baseline <file>
                       Save today's problems to a file in your project.
  --baseline <file>    Report only problems that aren't in that file.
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

var baselineToRead: URL?
var baselineToWrite: URL?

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
    case "--min-android-target":
        guard let size = Double(value()), size > 0 else { fail("--min-android-target needs a positive number") }
        checker.minimumAndroidTouchTarget = size
    case "--strict-fonts":
        checker.flagsNonLiteralFontSizes = true
    case "--strict-motion":
        checker.checksEveryAnimation = true
    case "--baseline":
        baselineToRead = URL(fileURLWithPath: value())
    case "--write-baseline":
        baselineToWrite = URL(fileURLWithPath: value())
    case _ where argument.hasPrefix("-"):
        fail("unknown option \(argument)")
    default:
        paths.append(argument)
    }
}
if !only.isEmpty { checker.rules = only }

/// Runs `action` with paths relative to the baseline's folder, so the file works
/// on every computer that has the project.
func withPaths(relativeTo baseline: URL, _ findings: [Finding], _ action: ([Finding]) throws -> [Finding]) rethrows -> [Finding] {
    let folder = baseline.deletingLastPathComponent().resolvingSymlinksInPath().path + "/"
    let relative = findings.map { finding in
        var finding = finding
        if finding.path.hasPrefix(folder) { finding.path.removeFirst(folder.count) }
        return finding
    }
    return try action(relative).map { finding in
        var finding = finding
        if !finding.path.hasPrefix("/") { finding.path = folder + finding.path }
        return finding
    }
}

do {
    var findings: Set<Finding> = []
    var unreadable: [String] = []
    for path in paths.isEmpty ? ["."] : paths {
        let url = URL(fileURLWithPath: path)
        let base = SourceTree(root: url)
        let found: [Finding]
        do {
            found = try checker.findings(in: SourceTree(root: url, excluding: base.exclusions.union(exclusions)))
        } catch let error as UnreadableFiles {
            found = error.findings
            unreadable.append("\(error)")
        }
        findings.formUnion(found.map { finding in
            // Absolute paths let Xcode link each warning to its line.
            var finding = finding
            if !finding.path.hasPrefix("/") { finding.path = base.root.appending(path: finding.path).path }
            return finding
        })
    }
    var results = findings.sorted { ($0.path, $0.line, $0.message) < ($1.path, $1.line, $1.message) }

    if let baselineToWrite {
        if let problem = unreadable.first { fail("\(problem). Nothing was saved") }
        _ = try withPaths(relativeTo: baselineToWrite, results) {
            try Baseline($0).write(to: baselineToWrite)
            return $0
        }
        print("Saved \(results.count) known problem\(results.count == 1 ? "" : "s") to \(baselineToWrite.lastPathComponent)")
        exit(0)
    }
    if let baselineToRead {
        let baseline = try Baseline(contentsOf: baselineToRead)
        results = withPaths(relativeTo: baselineToRead, results) { baseline.newFindings(in: $0) }
    }
    for finding in results { print(finding) }
    if !unreadable.isEmpty { fail(unreadable.joined(separator: "\nerror: ")) }
    exit(results.isEmpty ? 0 : 1)
} catch let error as CocoaError {
    fail(error.localizedDescription)
} catch {
    fail("\(error)")
}
