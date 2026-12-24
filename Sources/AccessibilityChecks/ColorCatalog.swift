import Foundation

/// The colors in one or more asset catalogs, resolved for light and dark mode,
/// so tests can check contrast against the colors that ship.
public struct ColorCatalog: Sendable {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case unreadable(String)
        case malformed(color: String, reason: String)
        case conflict(color: String)
        case missing(color: String, appearance: Appearance)
        case translucentBackground(color: String)

        public var description: String {
            switch self {
            case .unreadable(let path): "can't read an asset catalog at \(path)"
            case .malformed(let color, let reason): "\(color): \(reason)"
            case .conflict(let color): "\(color) has different values in two catalogs"
            case .missing(let color, let appearance): "no color named \(color) for \(appearance) mode"
            case .translucentBackground(let color): "\(color) is translucent, so contrast against it depends on what's behind it"
            }
        }
    }

    public enum Appearance: String, CaseIterable, Sendable {
        case light, dark
    }

    private var colors: [String: [Appearance: CatalogColor]] = [:]

    public var names: [String] { colors.keys.sorted() }

    /// Reads every color set in `catalogs`. Throws for anything it can't
    /// understand, since skipping a color would look like a pass.
    ///
    /// Increased Contrast and device-specific variants are not read.
    public init(catalogs: [URL]) throws {
        for catalog in catalogs {
            guard FileManager.default.fileExists(atPath: catalog.path),
                  let enumerator = FileManager.default.enumerator(at: catalog, includingPropertiesForKeys: nil)
            else { throw Failure.unreadable(catalog.path) }

            for case let url as URL in enumerator where url.pathExtension == "colorset" {
                let name = url.deletingPathExtension().lastPathComponent
                let data = try Data(contentsOf: url.appending(path: "Contents.json"))
                let color = try Self.parse(data, name: name)
                if let existing = colors[name], existing != color { throw Failure.conflict(color: name) }
                colors[name] = color
            }
        }
    }

    public func color(named name: String, for appearance: Appearance) throws -> CatalogColor {
        guard let color = colors[name]?[appearance] else {
            throw Failure.missing(color: name, appearance: appearance)
        }
        return color
    }

    /// The WCAG contrast ratio, from 1 to 21, of one color drawn over another.
    public func contrast(of foreground: String, on background: String, for appearance: Appearance) throws -> Double {
        let back = try color(named: background, for: appearance)
        guard back.alpha == 1 else { throw Failure.translucentBackground(color: background) }
        return try color(named: foreground, for: appearance).contrast(on: back)
    }

    // MARK: Parsing

    private struct Contents: Decodable {
        struct Entry: Decodable {
            struct Trait: Decodable {
                let appearance: String
                let value: String
            }
            struct Color: Decodable {
                let space: String?
                let components: [String: String]?

                enum CodingKeys: String, CodingKey {
                    case space = "color-space"
                    case components
                }
            }
            let idiom: String?
            let appearances: [Trait]?
            let color: Color?
        }
        let colors: [Entry]
    }

    static func parse(_ data: Data, name: String) throws -> [Appearance: CatalogColor] {
        let contents: Contents
        do {
            contents = try JSONDecoder().decode(Contents.self, from: data)
        } catch {
            throw Failure.malformed(color: name, reason: "Contents.json isn't in the expected format")
        }

        var fallback: CatalogColor?
        var result: [Appearance: CatalogColor] = [:]
        for entry in contents.colors {
            let traits = entry.appearances ?? []
            guard entry.idiom ?? "universal" == "universal",
                  !traits.contains(where: { $0.appearance == "contrast" }),
                  let color = entry.color
            else { continue }

            let resolved = try resolve(color, name: name)
            if let value = traits.first(where: { $0.appearance == "luminosity" })?.value,
               let appearance = Appearance(rawValue: value) {
                result[appearance] = resolved
            } else {
                fallback = resolved
            }
        }
        for appearance in Appearance.allCases where result[appearance] == nil {
            result[appearance] = fallback
        }
        return result
    }

    private static func resolve(_ color: Contents.Entry.Color, name: String) throws -> CatalogColor {
        guard let components = color.components else {
            throw Failure.malformed(color: name, reason: "system colors have no stored value to check")
        }

        func component(_ key: String) throws -> Double {
            guard let text = components[key], let value = parseComponent(text) else {
                throw Failure.malformed(color: name, reason: "the \(key) component is missing or unreadable")
            }
            return value
        }

        var alpha = 1.0
        if let text = components["alpha"] {
            // Alpha is written as a fraction, so "1" means opaque, not 1/255.
            guard let value = Double(text), (0...1).contains(value) else {
                throw Failure.malformed(color: name, reason: "the alpha component is unreadable")
            }
            alpha = value
        }

        let space = color.space ?? "srgb"
        switch space {
        case "srgb", "extended-srgb":
            return try CatalogColor(red: component("red"), green: component("green"), blue: component("blue"), alpha: alpha)
        case "display-p3":
            return try CatalogColor(displayP3Red: component("red"), green: component("green"), blue: component("blue"), alpha: alpha)
        default:
            throw Failure.malformed(color: name, reason: "the \(space) color space isn't supported")
        }
    }

    /// Xcode writes components as `0xF2`, `0.949` or `242`.
    private static func parseComponent(_ text: String) -> Double? {
        if text.lowercased().hasPrefix("0x") {
            return Int(text.dropFirst(2), radix: 16).map { Double($0) / 255 }
        }
        if text.contains(".") { return Double(text) }
        return Int(text).map { Double($0) / 255 }
    }
}
