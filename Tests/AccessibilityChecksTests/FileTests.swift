import Foundation
import Testing
@testable import AccessibilityChecks

/// A folder that is deleted when the test ends.
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init(_ files: [String: String]) throws {
        for (path, contents) in files {
            let file = url.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

@Suite("Source tree")
struct SourceTreeTests {
    @Test("Only shipping Swift files are checked, with relative paths")
    func files() throws {
        let bad = "x.font(.system(size: 9))"
        let folder = try TemporaryFolder([
            "App/View.swift": bad, "App/Generated/Icons.swift": bad, "App/notes.txt": bad,
            "AppTests/ViewTests.swift": bad, ".build/Cache.swift": bad, "Pods/Pod.swift": bad
        ])
        let checker = AccessibilityChecker()
        let all = try checker.findings(in: SourceTree(root: folder.url))
        #expect(all.map(\.path) == ["App/Generated/Icons.swift", "App/View.swift"])
        let some = try checker.findings(in: SourceTree(root: folder.url, folders: ["App"], excluding: ["Generated"]))
        #expect(some.map(\.path) == ["App/View.swift"])
    }

    @Test("A wrong path is an error, not a pass")
    func missing() throws {
        let folder = try TemporaryFolder(["App/notes.txt": ""])
        #expect(throws: SourceTree.Failure.self) { try SourceTree(root: folder.url, folders: ["Nope"]).swiftFiles() }
        #expect(throws: SourceTree.Failure.self) { try SourceTree(root: folder.url).swiftFiles() }
    }
}

@Suite("Unreadable files")
struct UnreadableFileTests {
    @Test("The other files are still checked, and the bad one is named")
    func badEncoding() throws {
        let folder = try TemporaryFolder(["A.swift": "", "B.swift": "x.font(.system(size: 9))"])
        try Data([0x6C, 0xE9]).write(to: folder.url.appending(path: "A.swift"))
        do {
            _ = try AccessibilityChecker().findings(in: SourceTree(root: folder.url))
            Issue.record("expected an error")
        } catch let error as UnreadableFiles {
            #expect(error.paths == ["A.swift"])
            #expect(error.findings.map(\.path) == ["B.swift"])
        }
    }
}

@Suite("Baseline")
struct BaselineTests {
    private let bad = "x.font(.system(size: 9))"

    @Test("Only new problems are reported, even after lines move")
    func newProblems() throws {
        let folder = try TemporaryFolder(["empty.txt": ""])
        let file = folder.url.appending(path: "known.txt")
        let checker = AccessibilityChecker()
        try Baseline(checker.findings(in: bad, path: "A.swift")).write(to: file)
        let baseline = try Baseline(contentsOf: file)

        func newLines(_ source: String, path: String = "A.swift") -> [Int] {
            baseline.newFindings(in: checker.findings(in: source, path: path)).map(\.line)
        }
        #expect(newLines("\n\n   \(bad)").isEmpty)
        #expect(newLines("\(bad)\n\(bad)") == [2])
        #expect(newLines("x.font(.system(size: 8))") == [1])
        #expect(newLines(bad, path: "B.swift") == [1])
        #expect(try String(contentsOf: file, encoding: .utf8) == "font-size\tA.swift\t\(bad)\n")
    }

    @Test("A missing file is an error, not an empty baseline")
    func missing() {
        #expect(throws: (any Error).self) { try Baseline(contentsOf: URL(fileURLWithPath: "/no/such/file")) }
    }
}

@Suite("Color contrast")
struct ColorTests {
    private func entry(_ components: String, space: String = "srgb", dark: Bool = false) -> String {
        let traits = dark ? #""appearances":[{"appearance":"luminosity","value":"dark"}],"# : ""
        return #"{"idiom":"universal",\#(traits)"color":{"color-space":"\#(space)","components":{\#(components)}}}"#
    }

    private func catalog(_ sets: [String: [String]]) throws -> (TemporaryFolder, ColorCatalog) {
        let folder = try TemporaryFolder(Dictionary(uniqueKeysWithValues: sets.map {
            ("Colors.xcassets/\($0.key).colorset/Contents.json", "{\"colors\":[\($0.value.joined(separator: ","))]}")
        }))
        return (folder, try ColorCatalog(catalogs: [folder.url.appending(path: "Colors.xcassets")]))
    }

    private let white = #""red":"1.000","green":"255","blue":"0xFF","alpha":"1.000""#
    private let black = #""red":"0.000","green":"0","blue":"0x00","alpha":"1""#

    @Test("Known contrast ratios")
    func knownRatios() {
        let white = CatalogColor(red: 1, green: 1, blue: 1)
        let gray = CatalogColor(red: 118 / 255, green: 118 / 255, blue: 118 / 255) // #767676
        let halfBlack = CatalogColor(red: 0, green: 0, blue: 0, alpha: 0.5) // looks like #808080
        #expect(abs(CatalogColor(red: 0, green: 0, blue: 0).contrast(on: white) - 21) < 0.001)
        #expect(abs(gray.contrast(on: white) - 4.54) < 0.01)
        #expect(abs(halfBlack.contrast(on: white) - 3.98) < 0.01)
    }

    @Test("Display P3 colors are converted to sRGB")
    func displayP3() {
        let white = CatalogColor(displayP3Red: 1, green: 1, blue: 1)
        #expect(abs(white.luminance - 1) < 0.001)
        #expect(abs(CatalogColor(displayP3Red: 1, green: 0, blue: 0).luminance - 0.229) < 0.001)
        #expect(CatalogColor(displayP3Red: 1, green: 0, blue: 0).red > 1)
    }

    @Test("Light and dark values are read, in every component format")
    func appearances() throws {
        let (folder, colors) = try catalog(["Text": [entry(black), entry(white, dark: true)], "Page": [entry(white)]])
        defer { withExtendedLifetime(folder) {} }
        #expect(colors.names == ["Page", "Text"])
        #expect(abs(try colors.contrast(of: "Text", on: "Page", for: .light) - 21) < 0.001)
        #expect(abs(try colors.contrast(of: "Text", on: "Page", for: .dark) - 1) < 0.001)
    }

    @Test("Colors that can't be checked are errors")
    func failures() throws {
        #expect(throws: ColorCatalog.Failure.self) { try catalog(["Bad": [entry(#""red":"1.0""#)]]) }
        #expect(throws: ColorCatalog.Failure.self) { try catalog(["Bad": [entry(white, space: "mystery")]]) }
        #expect(throws: ColorCatalog.Failure.self) { try ColorCatalog(catalogs: [URL(fileURLWithPath: "/no/such/place")]) }

        let (folder, colors) = try catalog([
            "Page": [entry(white)], "Glass": [entry(white.replacingOccurrences(of: #""alpha":"1.000""#, with: #""alpha":"0.5""#))]
        ])
        defer { withExtendedLifetime(folder) {} }
        #expect(throws: ColorCatalog.Failure.missing(color: "Nope", appearance: .light)) {
            try colors.contrast(of: "Nope", on: "Page", for: .light)
        }
        #expect(throws: ColorCatalog.Failure.translucentBackground(color: "Glass")) {
            try colors.contrast(of: "Page", on: "Glass", for: .light)
        }
    }
}
