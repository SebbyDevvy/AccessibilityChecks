import Testing
@testable import AccessibilityChecks

private func lines(_ rule: Rule, _ source: String, strictFonts: Bool = false, strictMotion: Bool = false) -> [Int] {
    AccessibilityChecker(rules: [rule], flagsNonLiteralFontSizes: strictFonts, checksEveryAnimation: strictMotion)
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
        "", "\"", "/*", "\"\\(", "#\"", "\"\"\"", "Button(", "Button {", "Button {}.frame(", "Button {}.", "x.system(size:", "withAnimation(", "func a() { withAnimation {", "}}}) withAnimation {",
        "#Preview {", "#Preview", "struct P: PreviewProvider", "let", "let a =", "let a", "let a:", "let a = 1\nfont(.system(size: a", "Button {} label: {", "Button(action: a) { Image(", "Menu {} label:", "icon.frame(width: 1).onTapGesture"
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
    /// Puts `body` on line 3 of a view that reads Reduce Motion as `still`.
    private func view(_ body: String) -> String {
        "struct V: View {\n  @Environment(\\.accessibilityReduceMotion) private var still\n  func go() { \(body) }\n}"
    }

    @Test("Animations that ignore Reduce Motion are flagged", arguments: [
        "withAnimation { x = 1 }",
        "withAnimation(.spring) { x = 1 }",
        "content.animation(.easeInOut, value: x)",
        "content.phaseAnimator([0, 1]) { view, y in view.offset(y: y) }",
        "content.keyframeAnimator(initialValue: 0) { view, y in view.offset(y: y) }",
        "UIView.animate(withDuration: 0.3) { x = 1 }"
    ])
    func flagged(body: String) {
        #expect(lines(.reduceMotion, view(body)) == [3])
        #expect(lines(.reduceMotion, view(body), strictMotion: true) == [3])
    }

    @Test("Only the strict check minds an animation left out of a view's checks", arguments: [
        "withAnimation(still ? nil : .spring) { x = 1 }; withAnimation { y = 1 }",
        "content.animation(still ? nil : .spring, value: x).animation(.linear, value: y)",
        "Group { if still { Text(a) } }; withAnimation { y = 1 }"
    ])
    func partlyChecked(body: String) {
        #expect(lines(.reduceMotion, view(body)).isEmpty)
        #expect(lines(.reduceMotion, view(body), strictMotion: true) == [3])
    }

    @Test("One view's check doesn't cover another view, but covers its own extension")
    func otherTypes() {
        let used = "struct A: View {\n  let reduceMotion: Bool\n  var body: some View { Text(reduceMotion ? a : b) }\n}\n"
        #expect(lines(.reduceMotion, used + "struct B: View {\n  func go() { withAnimation { x = 1 } }\n}") == [6])
        #expect(lines(.reduceMotion, used + "extension A {\n  func go() { withAnimation { x = 1 } }\n}").isEmpty)
    }

    @Test("Animations that respect Reduce Motion are not flagged", arguments: [
        "withAnimation(still ? nil : .spring) { x = 1 }",
        "content.animation(still ? nil : .easeInOut, value: x)",
        "if still { x = 1 } else { withAnimation { x = 1 } }",
        "if (!still) { withAnimation { x = 1 } }",
        "guard !still else { return }; withAnimation { x = 1 }",
        "guard !still else { return }; items.forEach { item in withAnimation { x = item } }",
        "still ? change() : withAnimation { change() }",
        "let spring = still ? nil : Animation.spring; withAnimation(spring) { x = 1 }",
        "content.phaseAnimator([0, 1]) { view, y in view.offset(y: still ? 0 : y) }",
        "content.phaseAnimator([0, 1]) { view, y in view } animation: { _ in still ? nil : .linear }",
        "if !UIAccessibility.isReduceMotionEnabled { withAnimation { x = 1 } }"
    ])
    func notFlagged(body: String) {
        #expect(lines(.reduceMotion, view(body)).isEmpty)
        #expect(lines(.reduceMotion, view(body), strictMotion: true).isEmpty)
    }

    @Test("Turning animation off needs no check", arguments: [
        "content.animation(nil, value: x)", "content.animation(.none, value: x)", "withAnimation(nil) { x = 1 }"
    ])
    func motionFree(body: String) {
        #expect(lines(.reduceMotion, "func go() { \(body) }").isEmpty)
    }

    @Test("A property worked out from Reduce Motion counts as a check")
    func derivedProperty() {
        let source = """
        struct V: View {
            @Environment(\\.accessibilityReduceMotion)
            private var reduceMotion
            private var spring: Animation? {
                reduceMotion ? nil : .spring
            }
            private var quick: Animation? { spring?.speed(2) }
            private let plain = Animation.linear
            func a() { withAnimation(spring) { x = 1 } }
            func b() { withAnimation(quick) { x = 1 } }
            func c() { withAnimation(plain) { x = 1 } }
        }
        """
        #expect(lines(.reduceMotion, source, strictMotion: true) == [11])
    }

    @Test("Declaring or mentioning Reduce Motion is not a check")
    func unused() {
        #expect(lines(.reduceMotion, view("withAnimation { x = 1 } // TODO: reduceMotion")) == [3])
        #expect(lines(.reduceMotion, "class V {\n  let reduceMotion: Bool\n  class func go() { withAnimation { x = 1 } }\n}") == [3])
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

    @Test("Each side is judged separately")
    func oneSmallSide() {
        #expect(lines(.touchTarget, "Button(\"Go\") { go() }.frame(width: 44, height: 20)") == [1])
        #expect(lines(.touchTarget, "Button { go() } label: { icon.frame(width: 44, height: 20).contentShape(.rect) }") == [1])
        #expect(lines(.touchTarget, "Button(\"Go\") { go() }.frame(height: 20).frame(minHeight: 44)").isEmpty)
    }

    @Test("Other controls and tap gestures are checked", arguments: [
        "Menu(\"More\") { items }.frame(width: 20, height: 20)",
        "Menu { items } label: { icon.frame(width: 20, height: 20).contentShape(.rect) }",
        "Link(\"Site\", destination: url).frame(height: 20)",
        "ShareLink(item: url).frame(width: 30, height: 30)",
        "Image(systemName: \"xmark\").frame(width: 20, height: 20).onTapGesture { close() }",
        "icon.frame(width: 20, height: 20).foregroundStyle(.red).onTapGesture(count: 2) { close() }"
    ])
    func otherControls(source: String) {
        #expect(lines(.touchTarget, source) == [1])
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
        "Text(\"x\").frame(width: 10, height: 10)",
        "icon.frame(width: 20, height: 20).padding(12).onTapGesture { go() }",
        "icon.frame(width: 20, height: 20).frame(width: 44, height: 44).onTapGesture { go() }",
        "icon.frame(width: 20, height: 20).contentShape(Rectangle().inset(by: -12)).onTapGesture { go() }",
        "Button { go() } label: { icon.frame(width: 20, height: 20).contentShape(Rectangle().inset(by: -12)) }",
        "row.onTapGesture { go() }.background(Circle().frame(width: 8, height: 8))"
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

@Suite("VoiceOver label")
struct VoiceOverLabelTests {
    @Test("Image-only controls are flagged", arguments: [
        "Button { close() } label: { Image(systemName: \"xmark\") }",
        "Button(action: close) { Image(systemName: \"xmark\").font(.title) }",
        "Button { play() } label: { ZStack { Circle().fill(.blue); if isOn { Image(\"a\") } else { Image(\"b\") } } }.buttonStyle(.plain)",
        "NavigationLink(value: 1) { Image(systemName: \"gear\") }",
        "Menu { Button(\"Edit\") { edit() } } label: { Image(systemName: \"ellipsis\") }",
        "Button { close() } label: { Image(systemName: \"xmark\") }.accessibilityLabel(\"\")",
        "Image(systemName: \"xmark\").resizable().onTapGesture { close() }",
        "Image(\"photo\").onTapGesture(perform: open).accessibilityLabel( \"\" )",
        "Toggle(isOn: $on) { Image(systemName: \"speaker\") }",
        "var close: some View { Button(action: go) { Image(systemName: \"xmark\") } }",
        "var body: some View { Button(action: go) { Image(systemName: \"xmark\") } }; let a = b.accessibilityLabel(c)"
    ])
    func flagged(source: String) {
        #expect(lines(.voiceOverLabel, source) == [1])
    }

    @Test("Controls with a label, or that might have one, are not flagged", arguments: [
        "Button { close() } label: { Image(systemName: \"xmark\") }.accessibilityLabel(\"Close\")",
        "Button { close() } label: { Image(systemName: \"xmark\").accessibilityLabel(\"Close\") }",
        "Button { close() } label: { Image(\"x\", label: Text(\"Close\")) }",
        "Button { close() } label: { Image(systemName: \"xmark\") }.accessibilityHidden(true)",
        "Button { close() } label: { Image(systemName: \"xmark\") }.iconStyle(title: \"Close\")",
        "Button(\"Close\", systemImage: \"xmark\") { close() }",
        "var close: some View { Button(action: go) { Image(systemName: \"xmark\") } }; var body: some View { close.accessibilityLabel(\"Close\") }",
        "Button { close() } label: { HStack { Image(systemName: \"xmark\"); Text(\"Close\") } }",
        "Button { close() } label: { HStack { Image(systemName: \"xmark\"); caption } }",
        "Button { open() } label: { Image(systemName: \"xmark\"); CustomCaption() }",
        "Button { open() } label: { Image(systemName: \"photo\").overlay { Text(\"3\") } }",
        "Button(\"Go\") { picture = Image(systemName: \"xmark\") }",
        "Image(systemName: \"xmark\")",
        "Button { close() } label: { Image(systemName: \"xmark\") }.accessibilityLabel(\" \\(name)\")",
        "Image(systemName: \"xmark\").onTapGesture { close() }.accessibilityLabel(\"Close\")",
        "Image(decorative: \"photo\").onTapGesture { close() }.accessibilityHidden(true)",
        "Image(\"photo\").onTapGesture(count: 2) { zoom() }",
        "Image(\"photo\", label: Text(\"Open\")).onTapGesture { open() }"
    ])
    func notFlagged(source: String) {
        #expect(lines(.voiceOverLabel, source).isEmpty)
    }
}

@Suite("Constants")
struct ConstantTests {
    private let button = "Button(\"Go\") { go() }.frame(width: "

    @Test("A simple constant is followed", arguments: [
        ("let size = 20.0", "size"), ("let size: CGFloat = 20", "size"), ("private static let size = 2_0", "Self.size"),
        ("enum Metrics { static let size: CGFloat = 20 }", "Metrics.size")
    ])
    func followed(declaration: String, name: String) {
        #expect(lines(.touchTarget, "\(declaration)\n\(button)\(name))") == [2])
        #expect(lines(.fontSize, "\(declaration)\nx.font(.system(size: \(name), weight: .bold))") == [2])
    }

    @Test("Anything that could have another value is not", arguments: [
        ("var size = 20.0", "size"), ("@ScaledMetric var size = 20.0", "size"), ("let size = 20.0 * scale", "size"),
        ("let size = 20.0; func a() { let size = 60.0 }", "size"), ("let size = 20.0; func a(size: CGFloat) {}", "size"),
        ("let size = 20.0; go { size in }", "size"), ("let size = 20.0; go { size, b in }", "size"),
        ("let size = 20.0", "Other.size"), ("let size = 20.0", "size * 3"), ("let size = 20.0", "model.size")
    ])
    func notFollowed(declaration: String, name: String) {
        #expect(lines(.touchTarget, "\(declaration)\n\(button)\(name))").isEmpty)
        #expect(lines(.fontSize, "\(declaration)\nx.font(.system(size: \(name)))").isEmpty)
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

    @Test("Previews are not checked")
    func previews() {
        let bad = "Text(\"x\").font(.system(size: 9))"
        #expect(lines(.fontSize, "#Preview { \(bad) }\n#Preview(\"Dark\", traits: .landscapeLeft) { \(bad) }\n\(bad)") == [3])
        #expect(lines(.fontSize, "struct P: PreviewProvider {\n  static var previews: some View { \(bad) }\n}\n\(bad)") == [4])
    }

    @Test("Findings read like compiler warnings")
    func description() {
        let finding = Finding(rule: .fontSize, path: "App/View.swift", line: 3, message: "too small")
        #expect(finding.description == "App/View.swift:3: warning: too small [font-size]")
    }
}
