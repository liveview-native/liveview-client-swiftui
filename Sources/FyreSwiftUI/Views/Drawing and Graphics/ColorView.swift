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
              raw.hasPrefix("#")
        else {
            return nil
        }

        let hex = String(raw.dropFirst())
        guard hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            return nil
        }

        switch hex.count {
        case 3, 4:
            let chars = Array(hex)
            guard let r = Int(String([chars[0], chars[0]]), radix: 16),
                  let g = Int(String([chars[1], chars[1]]), radix: 16),
                  let b = Int(String([chars[2], chars[2]]), radix: 16)
            else {
                return nil
            }
            let a: Int
            if chars.count == 4 {
                guard let parsedAlpha = Int(String([chars[3], chars[3]]), radix: 16) else { return nil }
                a = parsedAlpha
            } else {
                a = 255
            }
            self.init(
                red: Double(r) / 255,
                green: Double(g) / 255,
                blue: Double(b) / 255,
                opacity: Double(a) / 255
            )
        case 6, 8:
            let start = hex.startIndex
            let i2 = hex.index(start, offsetBy: 2)
            let i4 = hex.index(start, offsetBy: 4)
            let i6 = hex.index(start, offsetBy: 6)
            guard let r = Int(hex[start..<i2], radix: 16),
                  let g = Int(hex[i2..<i4], radix: 16),
                  let b = Int(hex[i4..<i6], radix: 16)
            else {
                return nil
            }
            let a: Int
            if hex.count == 8 {
                let i8 = hex.index(start, offsetBy: 8)
                guard let parsedAlpha = Int(hex[i6..<i8], radix: 16) else { return nil }
                a = parsedAlpha
            } else {
                a = 255
            }
            self.init(
                red: Double(r) / 255,
                green: Double(g) / 255,
                blue: Double(b) / 255,
                opacity: Double(a) / 255
            )
        default:
            return nil
        }
    }

    /// Constructs a Color from a CSS `rgb(...)` or `rgba(...)` functional color string.
    public init?(fromCSSRGB string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasSuffix(")")
        else {
            return nil
        }

        let lower = raw.lowercased()
        let inner: Substring
        if lower.hasPrefix("rgba(") {
            inner = raw.dropFirst(5).dropLast()
        } else if lower.hasPrefix("rgb(") {
            inner = raw.dropFirst(4).dropLast()
        } else {
            return nil
        }

        let trimmedInner = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        let colorPart: String
        let slashAlphaPart: String?
        if let slashIndex = trimmedInner.firstIndex(of: "/") {
            let afterSlash = String(trimmedInner[trimmedInner.index(after: slashIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !afterSlash.isEmpty, !afterSlash.contains("/") else { return nil }
            colorPart = String(trimmedInner[..<slashIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            slashAlphaPart = afterSlash
        } else {
            colorPart = trimmedInner
            slashAlphaPart = nil
        }

        let tokens: [String]
        if colorPart.contains(",") {
            guard slashAlphaPart == nil else { return nil }
            tokens = colorPart
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            let rawTokens = colorPart.split(whereSeparator: \.isWhitespace).map(String.init)
            var merged: [String] = []
            for token in rawTokens {
                if token == "%", let last = merged.popLast() {
                    merged.append(last + "%")
                } else {
                    merged.append(token)
                }
            }
            tokens = merged
        }

        guard tokens.count == 3 || (tokens.count == 4 && slashAlphaPart == nil),
              let r = Self.parseRGBChannel(tokens[0]),
              let g = Self.parseRGBChannel(tokens[1]),
              let b = Self.parseRGBChannel(tokens[2])
        else {
            return nil
        }

        let alpha: Double
        if let alphaToken = slashAlphaPart ?? (tokens.count == 4 ? tokens[3] : nil) {
            guard let parsedAlpha = Self.parseAlphaChannel(alphaToken) else { return nil }
            alpha = parsedAlpha
        } else {
            alpha = 1
        }

        self.init(red: r, green: g, blue: b, opacity: alpha)
    }

    private static func parseRGBChannel(_ token: String) -> Double? {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pct = FyreNumberParsing.parseDouble(numberPart) else { return nil }
            return min(max(pct / 100.0, 0), 1)
        }
        guard let value = FyreNumberParsing.parseDouble(token) else { return nil }
        return min(max(value / 255.0, 0), 1)
    }

    private static func parseAlphaChannel(_ token: String) -> Double? {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pct = FyreNumberParsing.parseDouble(numberPart) else { return nil }
            return min(max(pct / 100.0, 0), 1)
        }
        guard let value = FyreNumberParsing.parseDouble(token) else { return nil }
        return min(max(value, 0), 1)
    }

    /// Constructs a Color from a named SwiftUI/system color, CSS hex, CSS rgb/rgba, or asset catalog color name.
    public init?(fromNamedOrCSSHex string: String?) {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }

        let lower = raw.lowercased()

        // Invalid `#...` or `rgb...`/`rgba...` strings return `nil` instead of falling back to asset catalog lookup.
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
            self = .init(raw)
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
