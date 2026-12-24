import Foundation

/// Problems you already know about, so a check can report only new ones.
///
/// A problem is matched by its rule, file and line of code, not its line
/// number, so it's still recognized when code above it changes.
public struct Baseline: Sendable, Equatable {
    private var counts: [String: Int] = [:]

    public init(_ findings: [Finding]) {
        for finding in findings { counts[Self.key(finding), default: 0] += 1 }
    }

    public init(contentsOf url: URL) throws {
        for line in try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline) {
            counts[String(line), default: 0] += 1
        }
    }

    /// Saves a sorted text file with one problem per line.
    public func write(to url: URL) throws {
        let lines = counts.sorted { $0.key < $1.key }.flatMap { Array(repeating: $0.key + "\n", count: $0.value) }
        try lines.joined().write(to: url, atomically: true, encoding: .utf8)
    }

    /// The findings that aren't in the baseline.
    public func newFindings(in findings: [Finding]) -> [Finding] {
        var remaining = counts
        return findings.filter { finding in
            let key = Self.key(finding)
            guard let count = remaining[key], count > 0 else { return true }
            remaining[key] = count - 1
            return false
        }
    }

    private static func key(_ finding: Finding) -> String {
        "\(finding.rule.rawValue)\t\(finding.path)\t\(finding.code)"
    }
}
