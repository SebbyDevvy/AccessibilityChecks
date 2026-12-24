import Testing
@testable import AccessibilityChecks

private func lines(_ rule: Rule, _ source: String, strictFonts: Bool = false) -> [Int] {
    AccessibilityChecker(rules: [rule], flagsNonLiteralFontSizes: strictFonts)
        .findings(in: source, path: "Fixture.swift")
        .map(\.line)
}

@Suite("Masked source")
struct MaskedSourceTests {
    private func masked(_ source: String) -> String {
        String(decoding: MaskedSource(source).bytes, as: UTF8.self)
    }

    @Test("Comments and strings are blanked without moving anything", arguments: [
        "let a = 1 // hide\nlet b = 2",
        "let a = 1 /* hide\n /* hide */ hide */; let b = 2",
        "let a = \"hide // hide\"; let b = 2",
        "let a = \"\"\"\n  hide \"hide\"\n  \"\"\"; let b = 2",
        "let a = #\"hide \" hide\"#; let b = 2",
        "let a = \"hide \\\" hide\"; let b = 2",
        "let a = \"\\(hide(\"hide // hide )\")) hide\"; let b = 2",
        "let a = \"höide hide\"; let b = 2"
    ])
    func masking(source: String) {
        let result = masked(source)
        #expect(!result.contains("hide"))
        #expect(result.contains("let b = 2"))
        #expect(result.utf8.count == source.utf8.count)
        #expect(result.filter { $0 == "\n" }.count == source.filter { $0 == "\n" }.count)
    }

    @Test("Unfinished source doesn't crash", arguments: [
        "", "\"", "/*", "\"\\(", "#\"", "\"\"\"", "Button(", "Button {", "Button {}.frame(", "Button {}.", "x.system(size:", "withAnimation("
    ])
    func unfinished(source: String) {
        _ = AccessibilityChecker(flagsNonLiteralFontSizes: true).findings(in: source, path: "Fixture.swift")
    }
}

@Suite("Font size")
struct FontSizeTests {
    @Test("Fixed sizes are flagged", arguments: [
        "Text(\"x\").font(.system(size: 14, weight: .semibold))",
        "Text(\"x\").font(.system(\n    size: 14))",
        "let font = UIFont.systemFont(ofSize: 12)",
        "let font = UIFont.boldSystemFont(ofSize: 12)",
        "let font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold)",
        "Text(\"x\").font(.custom(\"Avenir\", fixedSize: 20))"
    ])
    func flagged(source: String) {
        #expect(lines(.fontSize, source) == [1])
    }

    @Test("Scaling fonts are not flagged", arguments: [
        "Text(\"x\").font(.system(.title, design: .rounded))",
        "Text(\"x\").font(.custom(\"Avenir\", size: 20, relativeTo: .title3))",
        "Text(\"x\").fixedSize(horizontal: false, vertical: true)",
        "// .system(size: 24) doesn't scale"
    ])
    func notFlagged(source: String) {
        #expect(lines(.fontSize, source, strictFonts: true).isEmpty)
    }

    @Test("A size from a variable is flagged only when asked")
    func nonLiteral() {
        let source = "Text(\"x\").font(.system(size: iconSize))"
        #expect(lines(.fontSize, source).isEmpty)
        #expect(lines(.fontSize, source, strictFonts: true) == [1])
    }
}

@Suite("Reduce Motion")
struct ReduceMotionTests {
    @Test("Unguarded animation is flagged once, at the first place", arguments: [
        "\ncontent.animation(.easeInOut, value: x)\nwithAnimation(.spring) { y = 1 }",
        "\nwithAnimation { x = 1 }",
        "\nwithAnimation(.spring) { x = 1 }"
    ])
    func flagged(source: String) {
        #expect(lines(.reduceMotion, source) == [2])
    }

    @Test("Guarded or motion-free files are not flagged", arguments: [
        "@Environment(\\.accessibilityReduceMotion) private var still\nwithAnimation { x = 1 }",
        "let reduceMotion: Bool\ncontent.animation(.easeInOut, value: x)",
        "if !UIAccessibility.isReduceMotionEnabled { withAnimation { x = 1 } }",
        "content.animation(nil, value: x)",
        "content.animation(.none, value: x)",
        "withAnimation(nil) { x = 1 }"
    ])
    func notFlagged(source: String) {
        #expect(lines(.reduceMotion, source).isEmpty)
    }

    @Test("Mentioning Reduce Motion in a comment is not a check")
    func comment() {
        #expect(lines(.reduceMotion, "// TODO: reduceMotion\nwithAnimation { x = 1 }") == [2])
    }
}

@Suite("Touch target")
struct TouchTargetTests {
    @Test("A small frame on the control is flagged")
    func controlFrame() {
        #expect(lines(.touchTarget, "Button {\n  close()\n} label: {\n  Image(systemName: \"xmark\")\n}\n.frame(width: 30, height: 30)") == [6])
        #expect(lines(.touchTarget, "Button(\"Go\") { go() }\n  .frame(minHeight: 40)") == [2])
        #expect(lines(.touchTarget, "NavigationLink(\"Go\", value: 1)\n  .frame(height: 30)") == [2])
    }

    @Test("A small tappable area inside the label is flagged")
    func contentShape() {
        let source = "Button(action: toggle) {\n  Text(label)\n    .frame(width: 34, height: 34)\n    .contentShape(Circle())\n}\n.tint(.blue)"
        #expect(lines(.touchTarget, source) == [3])
    }

    @Test("Brackets in text don't hide what follows")
    func bracketsInText() {
        #expect(lines(.touchTarget, "Button(\"Smile :)\") { go() }\n  .frame(height: 30)") == [2])
        #expect(lines(.touchTarget, "Button(\"Sad :(\") { go() }\n  .frame(height: 30)") == [2])
    }

    @Test("A button inside another button's sheet is checked")
    func nested() {
        let source = "Button(\"Open\") { open() }\n  .sheet(isPresented: $shown) {\n    Button(\"Close\") { close() }\n      .frame(height: 20)\n  }"
        #expect(lines(.touchTarget, source) == [4])
    }

    @Test("Large enough or unclear controls are not flagged", arguments: [
        // A decorative icon in a roomy row.
        "NavigationLink(value: route) {\n  Image(systemName: icon).frame(width: 28, height: 28).background(Color.red)\n  Text(title)\n}",
        // The label is small, but the control is enlarged.
        "Button { tap() } label: {\n  Image(systemName: \"gear\").frame(width: 20, height: 20).contentShape(Rectangle())\n}\n.frame(minWidth: 44, minHeight: 44)",
        // A small shape drawn inside a 44pt target.
        "Button { tap() } label: {\n  Image(systemName: \"info\")\n    .frame(width: 44, height: 44)\n    .background(Circle().frame(width: 28, height: 28))\n    .contentShape(Circle())\n}",
        // The card, not the icon, is the tappable area.
        "Button(action: act) {\n  HStack { Image(systemName: icon).frame(width: 36, height: 36) }\n    .contentShape(Rectangle())\n}",
        // A small background doesn't resize the control.
        "Button(\"Go\") { go() }\n  .background(Circle().frame(width: 8, height: 8))",
        "Button(\"Go\") { go() }.frame(width: 44, height: 60)",
        "Button(\"Go\") { go() }.frame(maxWidth: .infinity).frame(height: rowHeight)",
        "Button(\"Go\") { go() }.frame(height: 30).padding()",
        "Button(\"Go\") { go() }.frame(width: 0, height: 0).hidden()",
        "Button(\"Go\") { go() }.frame(width: 0, height: 0).allowsHitTesting(false)",
        "GlassButton(size: 30) { stop() }.frame(height: 30)",
        "Text(\"x\").frame(width: 10, height: 10)"
    ])
    func notFlagged(source: String) {
        #expect(lines(.touchTarget, source).isEmpty)
    }

    @Test("The minimum can be changed")
    func customMinimum() {
        let source = "Button(\"Go\") { go() }.frame(width: 30, height: 30)"
        #expect(AccessibilityChecker(minimumTouchTarget: 24).findings(in: source, path: "").isEmpty)
    }
}

@Suite("Checker")
struct CheckerTests {
    @Test("a11y:ignore silences its own line and the next")
    func ignoring() {
        #expect(lines(.fontSize, "x.font(.system(size: 9)) // a11y:ignore").isEmpty)
        #expect(lines(.fontSize, "// a11y:ignore: logo\nx.font(.system(size: 9))\n\nx.font(.system(size: 9))") == [4])
        #expect(lines(.reduceMotion, "// a11y:ignore\nwithAnimation { x = 1 }\n\nwithAnimation { y = 1 }") == [4])
    }

    @Test("Findings read like compiler warnings")
    func description() {
        let finding = Finding(rule: .fontSize, path: "App/View.swift", line: 3, message: "too small")
        #expect(finding.description == "App/View.swift:3: warning: too small [font-size]")
    }
}
