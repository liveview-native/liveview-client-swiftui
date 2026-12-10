import Foundation
import CoreGraphics
import SwiftUI
import FyreBridge

extension FyreElementRegistry {
    func registerBuiltInControlTextImageViews() {
        registerView("Button") { Button(node: $0) }
        registerView("PasteButton") { PasteButton(node: $0) }
        registerView("ContentUnavailableView") { ContentUnavailableView(node: $0) }
        registerView("Gauge") { Gauge(node: $0) }
        registerView("ProgressView") { ProgressView(node: $0) }
        registerView("Link") { Link(node: $0) }
        registerView("ShareLink") { ShareLink(node: $0) }
        registerView("TextFieldLink") { TextFieldLink(node: $0) }
        registerView("Menu") { Menu(node: $0) }
        registerView("ColorPicker") { ColorPicker(node: $0) }
        registerView("DatePicker") { DatePicker(node: $0) }
        registerView("MultiDatePicker") { MultiDatePicker(node: $0) }
        registerView("Picker") { Picker(node: $0) }
        registerView("Slider") { Slider(node: $0) }
        registerView("Stepper") { Stepper(node: $0) }
        registerView("Toggle") { Toggle(node: $0) }
        registerView("Label") { Label(node: $0) }
        registerView("SecureField") { SecureField(node: $0) }
        registerView("TextEditor") { TextEditor(node: $0) }
        registerView("TextField") { TextField(node: $0) }
        registerView("Text", contextSpecificModifiers: true) { TextView(node: $0) }
        registerView("Image", contextSpecificModifiers: true) { ImageView(node: $0) }
        registerView("AsyncImage", contextSpecificModifiers: true) { AsyncImage(node: $0) }
    }
}

// MARK: - Shared Control Parsing Utilities

struct FyreControlParseError: Error {}

enum FyreNumberParsing {
    static func parseDouble(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let value = Double(trimmed),
              value.isFinite else {
            return nil
        }
        return value
    }

    static func parseFiniteCGFloat(_ raw: String?) -> CGFloat? {
        parseDouble(raw).map { CGFloat($0) }
    }

    static func parseNonNegativeCGFloat(_ raw: String?) -> CGFloat? {
        guard let value = parseDouble(raw), value >= 0 else { return nil }
        return CGFloat(value)
    }
}

enum FyreDateParsing {
    /// Parses ISO-8601 timestamps (including fractional seconds, UTC `Z`, numeric offsets,
    /// Elixir space-separated timestamps, naive datetimes treated as UTC, and `yyyy-MM-dd` dates).
    static func parseISO8601DateTime(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized: String
        if trimmed.count >= 11 {
            let idx = trimmed.index(trimmed.startIndex, offsetBy: 10)
            if trimmed[idx] == " " {
                var copy = trimmed
                copy.replaceSubrange(idx...idx, with: "T")
                normalized = copy
            } else {
                normalized = trimmed
            }
        } else {
            normalized = trimmed
        }

        let fractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
        if let date = try? fractionalStyle.parse(normalized) {
            return date
        }

        let standardStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: false, timeZone: .gmt)
        if let date = try? standardStyle.parse(normalized) {
            return date
        }

        if normalized.contains("T"), !hasTimezoneSuffix(normalized) {
            let utcString = normalized + "Z"
            if let date = try? fractionalStyle.parse(utcString) {
                return date
            }
            if let date = try? standardStyle.parse(utcString) {
                return date
            }
        }

        if let components = parseCalendarDateComponents(normalized),
           let date = Calendar.current.date(from: components) {
            return date
        }

        return nil
    }

    /// Formats a `Date` as an ISO-8601 UTC string (e.g. `2023-03-14T15:19:26Z`).
    static func formatISO8601DateTime(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: false, timeZone: .gmt).format(date)
    }

    /// Parses a `yyyy-MM-dd` date string (or ISO-8601 prefix) into local calendar `DateComponents`
    /// compatible with `SwiftUI.MultiDatePicker`.
    static func parseCalendarDateComponents(_ raw: String) -> DateComponents? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return nil }
        let datePrefix = String(trimmed.prefix(10))
        let parts = datePrefix.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day) else {
            return nil
        }

        let calendar = Calendar.current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        return calendar.dateComponents([.calendar, .era, .year, .month, .day], from: date)
    }

    /// Parses a date bound for `MultiDatePicker` (`yyyy-MM-dd` in local calendar, or ISO-8601 timestamp).
    static func parseCalendarDate(_ raw: String) -> Date? {
        if let components = parseCalendarDateComponents(raw),
           let date = Calendar.current.date(from: components) {
            return date
        }
        return parseISO8601DateTime(raw)
    }

    /// Formats `DateComponents` into `yyyy-MM-dd`.
    static func formatCalendarDate(_ components: DateComponents) -> String? {
        if let year = components.year, let month = components.month, let day = components.day {
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
        if let date = Calendar.current.date(from: components) {
            let resolved = Calendar.current.dateComponents([.year, .month, .day], from: date)
            if let year = resolved.year, let month = resolved.month, let day = resolved.day {
                return String(format: "%04d-%02d-%02d", year, month, day)
            }
        }
        return nil
    }

    private static func hasTimezoneSuffix(_ isoString: String) -> Bool {
        guard let tIndex = isoString.firstIndex(of: "T") else { return false }
        let timePart = isoString[isoString.index(after: tIndex)...]
        return timePart.hasSuffix("Z") || timePart.hasSuffix("z")
            || timePart.contains("+") || timePart.contains("-")
    }
}

enum FyreCSSColor {
    /// Parses CSS hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`), `rgb()`, `rgba()`,
    /// or basic named CSS colors into an sRGB `CGColor`.
    static func cgColor(from cssValue: String, supportsOpacity: Bool = true) -> CGColor {
        let trimmed = cssValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        let rgba: (CGFloat, CGFloat, CGFloat, CGFloat)
        if lower.hasPrefix("#") {
            rgba = parseHex(String(lower.dropFirst())) ?? (0, 0, 0, 1)
        } else if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            rgba = parseRGBFunction(lower) ?? (0, 0, 0, 1)
        } else if let named = namedColors[lower] {
            rgba = named
        } else {
            rgba = parseHex(lower) ?? (0, 0, 0, 1)
        }

        let alpha = supportsOpacity ? clamp(rgba.3) : 1.0
        return CGColor(
            srgbRed: clamp(rgba.0),
            green: clamp(rgba.1),
            blue: clamp(rgba.2),
            alpha: alpha
        )
    }

    /// Serializes a `CGColor` into CSS `#RRGGBB` or `#RRGGBBAA`.
    static func cssValue(from color: CGColor, supportsOpacity: Bool) -> String {
        let targetSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let converted = color.converted(to: targetSpace, intent: .defaultIntent, options: nil) ?? color
        guard let components = converted.components, !components.isEmpty else {
            return "#000000"
        }

        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        if components.count >= 3 {
            r = clamp(components[0])
            g = clamp(components[1])
            b = clamp(components[2])
            a = components.count >= 4 ? clamp(components[3]) : clamp(converted.alpha)
        } else {
            let gray = clamp(components[0])
            r = gray
            g = gray
            b = gray
            a = components.count >= 2 ? clamp(components[1]) : clamp(converted.alpha)
        }

        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        let ai = Int((a * 255.0).rounded())

        if supportsOpacity && ai < 255 {
            return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
        } else {
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
    }

    private static func parseHex(_ hex: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard !hex.isEmpty else { return nil }
        var value: UInt64 = 0
        let scanner = Scanner(string: hex)
        guard scanner.scanHexInt64(&value), scanner.isAtEnd else { return nil }

        switch hex.count {
        case 3:
            let r = CGFloat(((value & 0xF00) >> 8) * 17) / 255.0
            let g = CGFloat(((value & 0x0F0) >> 4) * 17) / 255.0
            let b = CGFloat((value & 0x00F) * 17) / 255.0
            return (r, g, b, 1.0)
        case 4:
            let r = CGFloat(((value & 0xF000) >> 12) * 17) / 255.0
            let g = CGFloat(((value & 0x0F00) >> 8) * 17) / 255.0
            let b = CGFloat(((value & 0x00F0) >> 4) * 17) / 255.0
            let a = CGFloat((value & 0x000F) * 17) / 255.0
            return (r, g, b, a)
        case 6:
            let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x0000FF) / 255.0
            return (r, g, b, 1.0)
        case 8:
            let r = CGFloat((value & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((value & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((value & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(value & 0x000000FF) / 255.0
            return (r, g, b, a)
        default:
            return nil
        }
    }

    private static func parseRGBFunction(_ value: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard let openParen = value.firstIndex(of: "("),
              let closeParen = value.lastIndex(of: ")"),
              openParen < closeParen else {
            return nil
        }

        let inner = String(value[value.index(after: openParen)..<closeParen])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let colorPart: String
        let slashAlphaPart: String?
        if let slashIndex = inner.firstIndex(of: "/") {
            colorPart = String(inner[..<slashIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            slashAlphaPart = String(inner[inner.index(after: slashIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            colorPart = inner
            slashAlphaPart = nil
        }

        let tokens: [String]
        if colorPart.contains(",") {
            tokens = colorPart.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            tokens = colorPart.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }

        guard tokens.count == 3 || (tokens.count == 4 && slashAlphaPart == nil) else {
            return nil
        }

        guard let r = parseChannel(tokens[0]),
              let g = parseChannel(tokens[1]),
              let b = parseChannel(tokens[2]) else {
            return nil
        }

        let alphaToken = slashAlphaPart ?? (tokens.count == 4 ? tokens[3] : nil)
        let a: CGFloat
        if let alphaToken {
            guard let parsedAlpha = parseAlpha(alphaToken) else { return nil }
            a = parsedAlpha
        } else {
            a = 1.0
        }

        return (r, g, b, a)
    }

    private static func parseChannel(_ token: String) -> CGFloat? {
        if token.hasSuffix("%") {
            guard let pct = Double(token.dropLast().trimmingCharacters(in: .whitespaces)),
                  pct.isFinite else { return nil }
            return clamp(CGFloat(pct / 100.0))
        }
        guard let num = Double(token), num.isFinite else { return nil }
        return clamp(CGFloat(num / 255.0))
    }

    private static func parseAlpha(_ token: String) -> CGFloat? {
        if token.hasSuffix("%") {
            guard let pct = Double(token.dropLast().trimmingCharacters(in: .whitespaces)),
                  pct.isFinite else { return nil }
            return clamp(CGFloat(pct / 100.0))
        }
        guard let num = Double(token), num.isFinite else { return nil }
        return clamp(CGFloat(num))
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    private static let namedColors: [String: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
        "transparent": (0, 0, 0, 0),
        "clear": (0, 0, 0, 0),
        "black": (0, 0, 0, 1),
        "white": (1, 1, 1, 1),
        "red": (1, 0, 0, 1),
        "green": (0, 128.0 / 255.0, 0, 1),
        "lime": (0, 1, 0, 1),
        "blue": (0, 0, 1, 1),
        "yellow": (1, 1, 0, 1),
        "orange": (1, 165.0 / 255.0, 0, 1),
        "purple": (128.0 / 255.0, 0, 128.0 / 255.0, 1),
        "pink": (1, 192.0 / 255.0, 203.0 / 255.0, 1),
        "gray": (128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "grey": (128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "silver": (192.0 / 255.0, 192.0 / 255.0, 192.0 / 255.0, 1),
        "cyan": (0, 1, 1, 1),
        "aqua": (0, 1, 1, 1),
        "magenta": (1, 0, 1, 1),
        "fuchsia": (1, 0, 1, 1),
        "brown": (165.0 / 255.0, 42.0 / 255.0, 42.0 / 255.0, 1),
        "indigo": (75.0 / 255.0, 0, 130.0 / 255.0, 1),
        "teal": (0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "maroon": (128.0 / 255.0, 0, 0, 1),
        "navy": (0, 0, 128.0 / 255.0, 1),
        "olive": (128.0 / 255.0, 128.0 / 255.0, 0, 1),
    ]
}
