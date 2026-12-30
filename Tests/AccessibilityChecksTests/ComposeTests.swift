import Foundation
import Testing
@testable import AccessibilityChecks

private func lines(_ rule: Rule, _ source: String) -> [Int] {
    AccessibilityChecker(rules: [rule]).findings(in: source, path: "Test.kt").map(\.line)
}

@Suite("Compose touch target")
struct ComposeTouchTargetTests {
    @Test("Small controls are flagged", arguments: [
        "IconButton(onClick = { go() }, modifier = Modifier.size(24.dp)) { X() }",
        "IconButton(onClick = go, Modifier.size(width = 48.dp, height = 32.dp)) { X() }",
        "Button(onClick = { a(b, c) }, modifier = modifier.height(32.dp)) { Text(a) }",
        "Box(Modifier.size(24.dp).clickable { go() })",
        "Box(modifier = Modifier.clip(CircleShape).clickable(onClick = go).size(24.dp, 48.dp))",
        "Icon(a, b, Modifier.fillMaxWidth().height(24.5.dp).toggleable(value = on) { go() })",
        "Surface(onClick = go, modifier = Modifier.size(24.dp)) { X() }",
        // A bigger size further in can't escape the first one.
        "Box(Modifier.size(24.dp).clickable { go() }.size(48.dp))"
    ])
    func flagged(source: String) {
        #expect(lines(.touchTarget, source) == [1])
    }

    @Test("Big enough, roomy or unknown sizes are not flagged", arguments: [
        "IconButton(onClick = go, modifier = Modifier.size(48.dp)) { Icon(a, b, Modifier.size(24.dp)) }",
        "IconButton(onClick = go) { Icon(a, b, modifier = Modifier.size(24.dp)) }",
        "Box(Modifier.size(24.dp))",
        "Box(Modifier.clickable { go() }.padding(12.dp).size(24.dp))",
        "Box(Modifier.clickable { go() }.minimumInteractiveComponentSize().size(24.dp))",
        "Box(Modifier.clickable { go() }.sizeIn(minWidth = 48.dp, minHeight = 48.dp).size(24.dp))",
        "Box(Modifier.size(48.dp).clickable { go() }.size(24.dp))",
        "Box(Modifier.size(iconSize).clickable { go() })",
        "Row(Modifier.clickable { go() }) { Box(Modifier.size(8.dp)) }",
        "@Preview @Composable fun P() { Box(Modifier.size(24.dp).clickable { go() }) }"
    ])
    func notFlagged(source: String) {
        #expect(lines(.touchTarget, source).isEmpty)
    }

    @Test("Every kind of toggle button is checked", arguments: ["", "Elevated", "Tonal", "Outlined"])
    func toggleButtons(kind: String) {
        let start = "\(kind)ToggleButton(checked = on, onCheckedChange = { go() }, modifier = Modifier.size("
        #expect(lines(.touchTarget, start + "32.dp)) { X() }") == [1])
        #expect(lines(.touchTarget, start + "48.dp)) { X() }").isEmpty)
        #expect(lines(.talkBackLabel, start + "48.dp)) { Icon(a, contentDescription = null) }") == [1])
        #expect(lines(.talkBackLabel, start + "48.dp)) { Icon(a, contentDescription = null); Text(b) }").isEmpty)
        #expect(lines(.talkBackLabel, start + "48.dp)) { Icon(a, contentDescription = play) }").isEmpty)
    }

    @Test("Modifiers stored in a val are followed")
    func storedModifiers() {
        let small = "val small = Modifier.size(24.dp)\n"
        #expect(lines(.touchTarget, small + "IconButton(onClick = go, modifier = small) { X() }") == [1])
        #expect(lines(.touchTarget, small + "Box(small.clip(Circle).clickable { go() })") == [1])
        #expect(lines(.touchTarget, small + "Box(small)").isEmpty)
        #expect(lines(.touchTarget, small + "Box(small.padding(12.dp).clickable { go() })").isEmpty)
        #expect(lines(.touchTarget, small + "fun a(small: Modifier) { IconButton(onClick = go, modifier = small) { X() } }").isEmpty)
        #expect(lines(.touchTarget, "var" + small.dropFirst(3) + "IconButton(onClick = go, modifier = small) { X() }").isEmpty)
    }

    @Test("Simple constants are followed, but not inputs")
    func constants() {
        let box = "\nBox(Modifier.size(IconSize).clickable { go() })"
        #expect(lines(.touchTarget, "private val IconSize = 24.dp" + box) == [2])
        #expect(lines(.touchTarget, "val IconSize: Dp = 24.dp" + box) == [2])
        #expect(lines(.touchTarget, "object Sizes { val IconSize = 24.dp }\nBox(Modifier.size(Sizes.IconSize).clickable { go() })") == [2])
        #expect(lines(.touchTarget, "var IconSize = 24.dp" + box).isEmpty)
        #expect(lines(.touchTarget, "val IconSize = 24.dp * scale" + box).isEmpty)
        #expect(lines(.touchTarget, "class Style(\nval a: Int,\nval IconSize: Dp = 24.dp\n)" + box).isEmpty)
        #expect(lines(.touchTarget, "val IconSize = 24.dp; go { IconSize -> x }" + box).isEmpty)
    }

    @Test("The message and minimum are Android's")
    func message() {
        let source = "Box(Modifier.size(46.dp).clickable { go() })"
        let finding = AccessibilityChecker().findings(in: source, path: "A.kt").first
        #expect(finding?.description == "A.kt:1: warning: touch target is too small (width 46, height 46), so taps can land on a neighbor; make it at least 48×48dp [touch-target]")
        #expect(AccessibilityChecker(minimumAndroidTouchTarget: 40).findings(in: source, path: "A.kt").isEmpty)
    }
}

@Suite("Compose label")
struct ComposeLabelTests {
    @Test("Image-only controls without a description are flagged", arguments: [
        "IconButton(onClick = { close() }) { Icon(Icons.Default.Close, contentDescription = null) }",
        "IconButton(onClick = close) { Icon(Icons.Default.Close, null, tint = Red) }",
        "FloatingActionButton(onClick = add) { if (busy) { Icon(a, null) } else Icon(b, null) }",
        "Box(Modifier.clickable { go() }) { Image(painter = a, contentDescription = null); Spacer(Modifier.width(4.dp)) }",
        "Icon(imageVector = a, contentDescription = null, modifier = Modifier.clickable { go() })",
        "IconButton(onClick = go) { Icon(a, contentDescription = \"\") }",
        "IconButton(onClick = go, content = { Icon(a, contentDescription = null) })",
        "Surface(onClick = go) { Icon(a, contentDescription = null) }"
    ])
    func flagged(source: String) {
        #expect(lines(.talkBackLabel, source) == [1])
    }

    @Test("Controls with a label, or that might have one, are not flagged", arguments: [
        "IconButton(onClick = close) { Icon(Icons.Default.Close, contentDescription = \"Close\") }",
        "IconButton(onClick = close) { Icon(Icons.Default.Close, stringResource(R.string.close)) }",
        "Button(onClick = like) { Icon(a, contentDescription = null); Text(\"Like\") }",
        "Button(onClick = like) { Icon(a, contentDescription = null); Caption() }",
        "IconButton(onClick = close, modifier = Modifier.semantics { contentDescription = \"Close\" }) { Icon(a, null) }",
        "IconButton(onClick = close) { Icon(a, null, Modifier.semantics { contentDescription = \"Close\" }) }",
        "Box(Modifier.size(9.dp)) { Icon(a, null) }",
        "Icon(a, contentDescription = null)",
        "Surface(color = Red) { Icon(a, contentDescription = null) }",
        "Card(onClick = go) { Image(a, contentDescription = null); Title() }",
        "IconButton(onClick = go, content = { Icon(a, contentDescription = \"Go\") })",
        "IconButton(onClick = go) { Icon(a, contentDescription = \" \") }",
        "@PreviewLightDark\n@Composable\nprivate fun P() = AppTheme { IconButton(onClick = {}) { Icon(a, null) } }"
    ])
    func notFlagged(source: String) {
        #expect(lines(.talkBackLabel, source).isEmpty)
    }
}

@Suite("Kotlin source")
struct KotlinSourceTests {
    private let bad = "val a = 16.dp.toSp()"

    @Test("Text sized in dp is flagged")
    func fontSize() {
        #expect(lines(.fontSize, "Text(a, fontSize = with(LocalDensity.current) { 16.dp.toSp() })") == [1])
        #expect(lines(.fontSize, "Text(a, fontSize = 16.sp)\nval b = width.toSp()").isEmpty)
    }

    @Test("Text and comments can't hide or fake a finding", arguments: [
        #"val c = '"'"#, #"val c = '\''"#, #"val c = '\u0022'"#, "val c = '{'", #"val s = "a \" ${if (x) "}" else "{"} (""#,
        #"val s = """a \""""#, #"val s = """say "hi"""""#, "/* /* 16.dp.toSp() */ */", #"val s = "16.dp.toSp()""#, "// 16.dp.toSp() \"",
        "val s = \"unfinished", "val s = \"${unfinished", "'", "\"", "\"\"\"\"\"\""
    ])
    func masking(line: String) {
        let expected = line.contains("${unfinished") ? [] : [2]
        #expect(lines(.fontSize, line + "\n" + bad) == expected)
    }

    @Test("Previews are skipped, and what follows them isn't")
    func previews() {
        #expect(lines(.fontSize, "@Preview(name = \"a\")\n@Composable\ninternal fun P(x: Int = 1) {\n  \(bad)\n}\n\(bad)") == [6])
        #expect(lines(.fontSize, "@Preview\nannotation class Previews\n\(bad)") == [3])
    }

    @Test("a11y:ignore works, and Swift rules don't run on Kotlin")
    func ignore() {
        #expect(lines(.fontSize, "\(bad) // a11y:ignore").isEmpty)
        #expect(AccessibilityChecker().findings(in: "x.font(.system(size: 9)); withAnimation { }", path: "A.kt").isEmpty)
        #expect(AccessibilityChecker().findings(in: bad, path: "A.swift").isEmpty)
    }

    @Test("Unfinished code doesn't crash", arguments: [
        "IconButton(", "IconButton(onClick = {", "IconButton() {", "Icon(,", "Modifier.", "Modifier.size(", "Modifier.size(24.dp).clickable {",
        "@Preview", "@Preview(", "@Preview fun", "@Preview fun a()", "@Preview fun a() =", "val", "val a =", "val a: ", ".toSp(", "'\\", "\"\\", "\"${", "\"\"\"", "}})"
    ])
    func unfinished(source: String) {
        _ = AccessibilityChecker().findings(in: source, path: "A.kt")
    }

    @Test("Kotlin files are found, except build output and tests")
    func files() throws {
        let folder = try TemporaryFolder([
            "app/src/main/A.kt": "", "app/build/B.kt": "", "app/src/test/C.kt": "", "app/src/androidTest/D.kt": "", "app/E.java": ""
        ])
        let files = try SourceTree(root: folder.url).sourceFiles().map(\.lastPathComponent)
        #expect(files == ["A.kt"])
        #expect(throws: SourceTree.Failure.self) { try SourceTree(root: folder.url).swiftFiles() }
    }
}
