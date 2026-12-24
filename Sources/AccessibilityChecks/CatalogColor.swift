import Foundation

/// A color in sRGB. Display P3 colors are converted, and can go outside 0–1.
public struct CatalogColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(displayP3Red red: Double, green: Double, blue: Double, alpha: Double = 1) {
        let r = Self.linear(red), g = Self.linear(green), b = Self.linear(blue)
        self.init(
            red: Self.encoded(1.2249401 * r - 0.2249404 * g),
            green: Self.encoded(-0.0420569 * r + 1.0420571 * g),
            blue: Self.encoded(-0.0196376 * r - 0.0786361 * g + 1.0982735 * b),
            alpha: alpha
        )
    }

    /// WCAG relative luminance, from 0 (black) to 1 (white).
    public var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// The WCAG contrast ratio, from 1 to 21, of this color over an opaque
    /// background. A translucent color is blended with the background first.
    public func contrast(on background: CatalogColor) -> Double {
        func blend(_ front: Double, _ back: Double) -> Double { front * alpha + back * (1 - alpha) }
        let front = CatalogColor(
            red: blend(red, background.red),
            green: blend(green, background.green),
            blue: blend(blue, background.blue)
        ).luminance
        let back = background.luminance
        return (max(front, back) + 0.05) / (min(front, back) + 0.05)
    }

    private static func linear(_ value: Double) -> Double {
        let size = abs(value)
        let result = size <= 0.04045 ? size / 12.92 : pow((size + 0.055) / 1.055, 2.4)
        return value < 0 ? -result : result
    }

    private static func encoded(_ value: Double) -> Double {
        let size = abs(value)
        let result = size <= 0.0031308 ? size * 12.92 : 1.055 * pow(size, 1 / 2.4) - 0.055
        return value < 0 ? -result : result
    }
}
