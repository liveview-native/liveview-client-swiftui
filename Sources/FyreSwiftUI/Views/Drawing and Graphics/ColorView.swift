//
//  ColorView.swift
//  FyreSwiftUI
//

import SwiftUI

/// A rectangle filled with a particular SwiftUI color.
///
/// Supports named SwiftUI/system colors, CSS hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`),
/// CSS `rgb(...)` / `rgba(...)`, RGB channels (`red`, `green`, `blue`), HSB channels, or grayscale (`white`).
struct ColorView: View {
    let node: FyreNode

    private var opacity: Double {
        guard let raw = FyreNumberParsing.parseDouble(node.attributeValue(for: "opacity")) else {
            return 1.0
        }
        return min(max(raw, 0.0), 1.0)
    }

    private var name: String? {
        node.attributeValue(for: "name")
    }

    private var red: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "red"))
    }

    private var green: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "green"))
    }

    private var blue: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "blue"))
    }

    private var white: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "white"))
    }

    private var hue: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "hue"))
    }

    private var saturation: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "saturation"))
    }

    private var brightness: Double? {
        FyreNumberParsing.parseDouble(node.attributeValue(for: "brightness"))
    }

    private var colorSpace: SwiftUI.Color.RGBColorSpace {
        node.attributeValue(for: "colorSpace", strategy: RGBColorSpaceParseStrategy()) ?? .sRGB
    }

    var body: some View {
        if let named = name.flatMap(SwiftUI.Color.init(fromNamedOrCSSHex:)) {
            if opacity == 1 {
                named
            } else {
                named.opacity(opacity)
            }
        } else if let red, let green, let blue {
            SwiftUI.Color(
                colorSpace,
                red: red,
                green: green,
                blue: blue,
                opacity: opacity
            )
        } else if let hue, let saturation, let brightness {
            SwiftUI.Color(
                hue: hue,
                saturation: saturation,
                brightness: brightness,
                opacity: opacity
            )
        } else if let white {
            SwiftUI.Color(
                colorSpace,
                white: white,
                opacity: opacity
            )
        } else {
            SwiftUI.Color.clear
        }
    }
}

struct RGBColorSpaceParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> SwiftUI.Color.RGBColorSpace {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "displayP3":
            return .displayP3
        case "sRGB":
            return .sRGB
        case "sRGBLinear":
            return .sRGBLinear
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}

extension SwiftUI.Color.RGBColorSpace: @retroactive Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)

        if let rgbColorSpace = Self(string: string) {
            self = rgbColorSpace
        } else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: container.codingPath, debugDescription: "Expected valid value for RGBColorSpace")
            )
        }
    }

    init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "sRGB": self = .sRGB
        case "sRGBLinear": self = .sRGBLinear
        case "displayP3": self = .displayP3
        default: return nil
        }
    }
}

/// Helpers for creating a SwiftUI `Color` from named colors, CSS hex, or CSS `rgb`/`rgba`.
extension SwiftUI.Color: @retroactive Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if let string = try container.decodeIfPresent(String.self, forKey: .string) {
            guard let color = SwiftUI.Color(fromNamedOrCSSHex: string) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: container.codingPath, debugDescription: "Expected valid color string for Color")
                )
            }
            if let rawOpacity = try container.decodeIfPresent(Double.self, forKey: .opacity), rawOpacity.isFinite {
                let clamped = min(max(rawOpacity, 0.0), 1.0)
                self = clamped == 1.0 ? color : color.opacity(clamped)
            } else {
                self = color
            }
            return
        }

        let rgbColorSpace = try container.decodeIfPresent(SwiftUI.Color.RGBColorSpace.self, forKey: .rgbColorSpace) ?? .sRGB
        let rawOpacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        let opacity = rawOpacity.isFinite ? min(max(rawOpacity, 0.0), 1.0) : 1.0

        if let red = try container.decodeIfPresent(Double.self, forKey: .red),
           let green = try container.decodeIfPresent(Double.self, forKey: .green),
           let blue = try container.decodeIfPresent(Double.self, forKey: .blue),
           red.isFinite, green.isFinite, blue.isFinite
        {
            self = SwiftUI.Color(rgbColorSpace, red: red, green: green, blue: blue, opacity: opacity)
        } else if let hue = try container.decodeIfPresent(Double.self, forKey: .hue),
                  let saturation = try container.decodeIfPresent(Double.self, forKey: .saturation),
                  let brightness = try container.decodeIfPresent(Double.self, forKey: .brightness),
                  hue.isFinite, saturation.isFinite, brightness.isFinite
        {
            self = SwiftUI.Color(hue: hue, saturation: saturation, brightness: brightness, opacity: opacity)
        } else if let white = try container.decodeIfPresent(Double.self, forKey: .white),
                  white.isFinite
        {
            self = SwiftUI.Color(rgbColorSpace, white: white, opacity: opacity)
        } else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: container.codingPath, debugDescription: "Expected valid RGB, HSB, white, or string value for Color")
            )
        }
    }

    /// Constructs a Color from a CSS hex string (`#RGB`, `#RGBA`, `#RRGGBB`, or `#RRGGBBAA`).
    public init?(fromCSSHex string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasPrefix("#"),
              let (r, g, b, a) = FyreCSSColor.parseHex(String(raw.dropFirst()))
        else {
            return nil
        }
        self.init(red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    /// Constructs a Color from a CSS `rgb(...)` or `rgba(...)` functional color string.
    public init?(fromCSSRGB string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let (r, g, b, a) = FyreCSSColor.parseRGBFunction(raw)
        else {
            return nil
        }
        self.init(red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    /// Constructs a Color from a CSS `hsl(...)` or `hsla(...)` functional color string.
    public init?(fromCSSHSL string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let (r, g, b, a) = FyreCSSColor.parseHSLFunction(raw)
        else {
            return nil
        }
        self.init(red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    /// Constructs a Color from a named SwiftUI/system color, CSS hex, CSS `rgb`/`rgba`,
    /// CSS `hsl`/`hsla`, CSS named color, or asset catalog color name.
    public init?(fromNamedOrCSSHex string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }

        let lower = raw.lowercased()

        // Invalid `#...`, `rgb...`, or `hsl...` strings return `nil` instead of falling back to asset catalog lookup.
        if lower.hasPrefix("#") {
            guard let hexColor = Self(fromCSSHex: raw) else { return nil }
            self = hexColor
            return
        }
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            guard let rgbColor = Self(fromCSSRGB: raw) else { return nil }
            self = rgbColor
            return
        }
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            guard let hslColor = Self(fromCSSHSL: raw) else { return nil }
            self = hslColor
            return
        }

        switch lower {
        case "black", "system-black":
            self = .black
        case "blue", "system-blue":
            self = .blue
        case "brown", "system-brown":
            self = .brown
        case "clear", "transparent", "system-clear":
            self = .clear
        case "cyan", "system-cyan":
            self = .cyan
        case "gray", "grey", "system-gray", "system-grey":
            self = .gray
        case "green", "system-green":
            self = .green
        case "indigo", "system-indigo":
            self = .indigo
        case "mint", "system-mint":
            self = .mint
        case "orange", "system-orange":
            self = .orange
        case "pink", "system-pink":
            self = .pink
        case "purple", "system-purple":
            self = .purple
        case "red", "system-red":
            self = .red
        case "teal", "system-teal":
            self = .teal
        case "white", "system-white":
            self = .white
        case "yellow", "system-yellow":
            self = .yellow
        case "accent", "accentcolor", "system-accent":
            self = .accentColor
        case "primary", "system-primary":
            self = .primary
        case "secondary", "system-secondary":
            self = .secondary
        default:
            if let (r, g, b, a) = FyreCSSColor.namedColorRGBA(for: lower) {
                self = SwiftUI.Color(red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
            } else {
                self = .init(raw)
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case blue
        case brightness
        case green
        case hue
        case opacity
        case red
        case rgbColorSpace
        case saturation
        case string
        case white
    }
}
