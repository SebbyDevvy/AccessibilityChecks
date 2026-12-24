# AccessibilityChecks

Catch common accessibility mistakes in SwiftUI and Jetpack Compose apps, before they ship.

AccessibilityChecks reads your Swift and Kotlin source and your asset catalogs. It doesn't launch your app, and it has no dependencies.

| Check | What it catches |
|---|---|
| Color contrast | Color pairs from your asset catalog that are hard to read, in light or dark mode |
| `font-size` | Fonts with a fixed size, which ignore the reader's text size setting |
| `touch-target` | Buttons, links, menus and tap gestures sized under 44×44pt |
| `voiceover-label` | Buttons, links and tappable images that show only an icon, with no VoiceOver label |
| `reduce-motion` | Animations in views that never use Reduce Motion |

In Kotlin files, it checks Jetpack Compose:

| Check | What it catches |
|---|---|
| `font-size` | Text sized in dp, such as `16.dp.toSp()`, which ignores the reader's font size setting |
| `touch-target` | Buttons and clickable views sized under 48×48dp, whose tap areas can overlap |
| `talkback-label` | Buttons that show only an icon with a null or empty `contentDescription` |

Compose animations follow Android's "Remove animations" setting on their own, so there's no motion check for Kotlin.

Previews are skipped, since people never see them.

## Install

```swift
.package(url: "https://github.com/SebbyDevvy/AccessibilityChecks", from: "0.3.0")
```

## Use it in your tests

Add the package to a **macOS** test target, or a package that you test on Linux. Tests that run in the iOS Simulator inside your app usually can't read your source folder.

```swift
import AccessibilityChecks
import Foundation
import Testing

let project = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // Tests/MyChecks
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // the project folder

@Test func sourceIsAccessible() throws {
    let findings = try AccessibilityChecker()
        .findings(in: SourceTree(root: project, folders: ["App"]))
    #expect(findings.isEmpty, "\(findings.map(\.description).joined(separator: "\n"))")
}

@Test(arguments: ColorCatalog.Appearance.allCases)
func bodyTextIsReadable(appearance: ColorCatalog.Appearance) throws {
    let colors = try ColorCatalog(catalogs: [project.appending(path: "App/Assets.xcassets")])
    #expect(try colors.contrast(of: "TextPrimary", on: "Background", for: appearance) >= 4.5)
}
```

WCAG AA asks for a contrast of at least 4.5 for body text and 3 for large text.

## Use it from the command line

```bash
git clone https://github.com/SebbyDevvy/AccessibilityChecks
cd AccessibilityChecks
swift run accessibility-checks ~/Developer/MyApp
```

This is also how to check an Android app, on a Mac or on Linux. Your Gradle build stays the same.

```
MyApp/PlayerView.swift:42: warning: touch target is too small (width 30, height 30); make it at least 44×44pt [touch-target]
```

It exits with 1 when it finds something, so it can fail a CI job, and with 2 when it can't read a file. Run it with `--help` to see every option.

## Use it in GitHub Actions

This checks an Android or SwiftUI project on Linux, with nothing to install in the project itself.

```yaml
jobs:
  accessibility:
    runs-on: ubuntu-latest
    container: swift:latest
    steps:
      - uses: actions/checkout@v4
      - run: git clone --depth 1 --branch 0.3.0 https://github.com/SebbyDevvy/AccessibilityChecks /tmp/checks
      - run: swift run --package-path /tmp/checks accessibility-checks "$PWD"
```

## Ignore a line

Add `a11y:ignore` in a comment on the same line or the line above.

```swift
// a11y:ignore: the logo has a fixed size
Text("Acme").font(.system(size: 24))
```

## Start with an existing app

Save the problems you have today, then report only new ones.

```bash
swift run accessibility-checks ~/Developer/MyApp --write-baseline ~/Developer/MyApp/known-problems.txt
swift run accessibility-checks ~/Developer/MyApp --baseline ~/Developer/MyApp/known-problems.txt
```

Commit the file, and save it again as you fix things. In a test, use `Baseline(contentsOf:)` and its `newFindings(in:)`.

## What it can't tell you

This is a quick first check, not an audit. It works from the text of your code, so it:

- only flags touch targets it's confident about, and doesn't know how big a view ends up on screen
- accepts a view that uses Reduce Motion anywhere; add `--strict-motion` to check every animation
- follows simple constants in the same file, but not calculations or constants from other files
- doesn't read Android XML layouts, `colors.xml` or colors set in Kotlin
- finds icons without a VoiceOver or TalkBack label, but can't judge whether a label makes sense, or check traits and reading order

Test with VoiceOver or TalkBack. On iOS, use Apple's `performAccessibilityAudit()` in your UI tests too.

If you want many more rules, look at CVS Health's [a11y-check](https://github.com/cvs-health/ios-swiftui-accessibility-techniques/tree/main/a11y-check). AccessibilityChecks is meant to stay small enough to read in one sitting.

## Requirements

Swift 6, on macOS 13 or later or Linux. The app you check can target any platform.

## License

[MIT](LICENSE)
