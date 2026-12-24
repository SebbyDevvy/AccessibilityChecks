# AccessibilityChecks

Catch common SwiftUI accessibility mistakes in your test suite, before they ship.

AccessibilityChecks reads your Swift source and asset catalogs. It doesn't launch your app, and it has no dependencies.

| Check | What it catches |
|---|---|
| `font-size` | Fonts with a fixed size, which ignore the reader's text size setting |
| `touch-target` | Buttons and links sized under 44×44pt |
| `reduce-motion` | Files that animate but never check Reduce Motion |
| Color contrast | Color pairs from your asset catalog, in light and dark mode |

## Use it in your tests

Add the package to a **macOS** test target. Tests that run in the iOS Simulator inside your app usually can't read your source folder.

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
swift run accessibility-checks ~/Developer/MyApp
```

```
MyApp/PlayerView.swift:42: warning: touch target is too small (width 30, height 30); make it at least 44×44pt [touch-target]
```

It exits with 1 when it finds something, so it can fail a CI job. Run it with `--help` to see every option.

## Ignore a line

Add `a11y:ignore` in a comment on the same line or the line above.

```swift
// a11y:ignore: the logo has a fixed size
Text("Acme").font(.system(size: 24))
```

## What it can't tell you

This is a quick first check, not an audit. It works from the text of your code, so it:

- only flags touch targets it's confident about, and doesn't know how big a view ends up on screen
- can tell that a file never checks Reduce Motion, but not that every animation respects it
- doesn't check VoiceOver labels, traits or reading order

Test with VoiceOver, and use Apple's `performAccessibilityAudit()` in your UI tests too.

If you want many more rules, look at CVS Health's [a11y-check](https://github.com/cvs-health/ios-swiftui-accessibility-techniques/tree/main/a11y-check). AccessibilityChecks is meant to stay small enough to read in one sitting.

## Requirements

Swift 6 and macOS 13 or later. The app you check can target any platform.

## License

[MIT](LICENSE)
