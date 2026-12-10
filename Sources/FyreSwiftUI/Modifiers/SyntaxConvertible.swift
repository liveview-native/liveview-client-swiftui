import SwiftUI

/// Types that can be constructed from a parsed ``ModifierExpr`` argument value.
public protocol SyntaxConvertible {
    init?(syntax: ModifierExpr)
}

extension Optional: SyntaxConvertible where Wrapped: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if case .nil = syntax {
            self = .none
        } else if let wrapped = Wrapped(syntax: syntax) {
            self = .some(wrapped)
        } else {
            return nil
        }
    }
}

extension Int: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        switch syntax {
        case .integer(let value, _):
            guard let value else { return nil }
            self = value

        case .prefix(let op, let operand):
            guard case .integer(let value, let raw) = operand else { return nil }
            if op == "-" {
                if let value {
                    // Negate safely (avoid overflow if somehow value == Int.min)
                    guard value != Int.min else { return nil }
                    self = -value
                    return
                }
                // Handle Int.min literals across decimal, hex, binary, and octal radices
                // (e.g. `-9223372036854775808`, `-0x8000000000000000`, `-0b1000...`, `-0o1000...`)
                // whose unsigned magnitude overflowed `Int.max`.
                guard let magnitude = Self.parseUnsignedIntegerMagnitude(raw: raw),
                      magnitude == UInt(bitPattern: Int.min)
                else {
                    return nil
                }
                self = Int.min
                return
            }
            if op == "+" {
                guard let value else { return nil }
                self = value
                return
            }
            return nil

        default:
            return nil
        }
    }

    internal static func parseUnsignedIntegerMagnitude(raw: String) -> UInt? {
        guard let (radix, cleanedDigits) = parseValidatedIntegerDigits(raw: raw) else {
            return nil
        }
        return UInt(cleanedDigits, radix: radix)
    }

    /// Validates a raw integer lexeme (decimal, `0x`/`0X`, `0b`/`0B`, or `0o`/`0O`),
    /// requiring a valid digit (never `_`) immediately after any radix prefix, and returns
    /// `(radix, underscoreStrippedDigits)`.
    internal static func parseValidatedIntegerDigits(raw: String) -> (radix: Int, digits: String)? {
        let utf8 = raw.utf8
        guard let first = utf8.first else { return nil }

        let radix: Int
        var digitStart = utf8.startIndex

        if first == 0x30 { // '0'
            let secondIndex = utf8.index(after: digitStart)
            if secondIndex < utf8.endIndex {
                switch utf8[secondIndex] {
                case 0x78, 0x58: // 'x', 'X'
                    radix = 16
                    digitStart = utf8.index(after: secondIndex)
                case 0x62, 0x42: // 'b', 'B'
                    radix = 2
                    digitStart = utf8.index(after: secondIndex)
                case 0x6F, 0x4F: // 'o', 'O'
                    radix = 8
                    digitStart = utf8.index(after: secondIndex)
                default:
                    radix = 10
                }
            } else {
                radix = 10
            }
        } else {
            radix = 10
        }

        guard digitStart < utf8.endIndex else { return nil }

        // First character of the digit sequence MUST be a valid digit in `radix`, never '_'.
        guard isValidDigit(utf8[digitStart], radix: radix) else { return nil }

        var digits = ""
        digits.reserveCapacity(utf8.distance(from: digitStart, to: utf8.endIndex))

        var cursor = digitStart
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if byte == 0x5F { // '_'
                cursor = utf8.index(after: cursor)
                continue
            }
            guard isValidDigit(byte, radix: radix) else { return nil }
            digits.append(Character(Unicode.Scalar(byte)))
            cursor = utf8.index(after: cursor)
        }

        guard !digits.isEmpty else { return nil }
        return (radix, digits)
    }

    private static func isValidDigit(_ byte: UInt8, radix: Int) -> Bool {
        switch radix {
        case 2:
            return byte == 0x30 || byte == 0x31
        case 8:
            return byte >= 0x30 && byte <= 0x37
        case 10:
            return byte >= 0x30 && byte <= 0x39
        case 16:
            return (byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x46)
                || (byte >= 0x61 && byte <= 0x66)
        default:
            return false
        }
    }
}

extension Double: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        switch syntax {
        case .member(let base, let name):
            guard name == "infinity" else { return nil }
            let baseName = base?.identifierName
            guard base == nil || baseName == "Double" || baseName == "CGFloat" else {
                return nil
            }
            self = .infinity

        case .prefix(let op, let operand):
            guard op == "-" || op == "+" else { return nil }
            let sign: Double = op == "-" ? -1.0 : 1.0

            switch operand {
            case .member(let base, let name):
                guard name == "infinity" else { return nil }
                let baseName = base?.identifierName
                guard base == nil || baseName == "Double" || baseName == "CGFloat" else {
                    return nil
                }
                self = sign * .infinity

            case .float(let value, _):
                guard let value, value.isFinite else { return nil }
                self = sign * value

            case .integer(let value, let raw):
                if let value {
                    let converted = sign * Double(value)
                    guard converted.isFinite else { return nil }
                    self = converted
                    return
                }
                guard let parsed = Self.parseOverflowIntegerAsDouble(raw: raw), parsed.isFinite else {
                    return nil
                }
                self = sign * parsed

            default:
                return nil
            }

        case .float(let value, _):
            guard let value, value.isFinite else { return nil }
            self = value

        case .integer(let value, let raw):
            if let value {
                let converted = Double(value)
                guard converted.isFinite else { return nil }
                self = converted
                return
            }
            guard let parsed = Self.parseOverflowIntegerAsDouble(raw: raw), parsed.isFinite else {
                return nil
            }
            self = parsed

        default:
            return nil
        }
    }

    /// Parses a finite `Double` from `syntax`, rejecting `.infinity`, `-.infinity`, and `NaN`.
    public init?(finiteSyntax syntax: ModifierExpr) {
        guard let value = Double(syntax: syntax), value.isFinite else {
            return nil
        }
        self = value
    }

    /// Parses a finite, non-negative `Double` (`>= 0`) from `syntax`, normalizing `-0.0` to `0.0`.
    public init?(nonNegativeFiniteSyntax syntax: ModifierExpr) {
        guard let value = Double(finiteSyntax: syntax), value >= 0 else {
            return nil
        }
        self = value == 0 ? 0 : value
    }

    /// Parses a strictly positive finite `Double` (`> 0`) from `syntax`.
    public init?(positiveFiniteSyntax syntax: ModifierExpr) {
        guard let value = Double(finiteSyntax: syntax), value > 0 else {
            return nil
        }
        self = value
    }

    private static func parseOverflowIntegerAsDouble(raw: String) -> Double? {
        guard let (radix, digits) = Int.parseValidatedIntegerDigits(raw: raw) else {
            return nil
        }
        switch radix {
        case 10:
            guard let parsed = Double(digits), parsed.isFinite else { return nil }
            return parsed
        case 16:
            // Explicit `p0` ensures strict hex-integer conversion without accepting non-hex strings.
            guard let parsed = Double("0x" + digits + "p0"), parsed.isFinite else { return nil }
            return parsed
        case 2, 8:
            let base = Double(radix)
            var result = 0.0
            for byte in digits.utf8 {
                result = result * base + Double(byte - 0x30)
                guard result.isFinite else { return nil }
            }
            return result
        default:
            return nil
        }
    }
}

extension CGFloat: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let value = Double(syntax: syntax), !value.isNaN else {
            return nil
        }
        let cgValue = CGFloat(value)
        // Preserve explicit .infinity / -.infinity, but reject finite Doubles that overflow 32-bit CGFloat (e.g. watchOS).
        if value.isFinite {
            guard cgValue.isFinite else { return nil }
        }
        guard !cgValue.isNaN else { return nil }
        self = cgValue
    }

    /// Parses a finite `CGFloat` from `syntax`, rejecting `.infinity`, `-.infinity`, and `NaN`.
    public init?(finiteSyntax syntax: ModifierExpr) {
        guard let value = CGFloat(syntax: syntax), value.isFinite else {
            return nil
        }
        self = value
    }

    /// Parses a finite, non-negative `CGFloat` (`>= 0`) from `syntax`, normalizing `-0.0` to `0.0`.
    public init?(nonNegativeFiniteSyntax syntax: ModifierExpr) {
        guard let value = CGFloat(finiteSyntax: syntax), value >= 0 else {
            return nil
        }
        self = value == 0 ? 0 : value
    }

    /// Parses a strictly positive finite `CGFloat` (`> 0`) from `syntax`.
    public init?(positiveFiniteSyntax syntax: ModifierExpr) {
        guard let value = CGFloat(finiteSyntax: syntax), value > 0 else {
            return nil
        }
        self = value
    }
}

extension ModifierExpr {
    /// Parses a finite `Double` from `expr`, rejecting `.infinity`, `-.infinity`, and `NaN`.
    public static func finiteDouble(_ expr: ModifierExpr) -> Double? {
        Double(finiteSyntax: expr)
    }

    /// Parses a finite `CGFloat` from `expr`, rejecting `.infinity`, `-.infinity`, and `NaN`.
    public static func finiteCGFloat(_ expr: ModifierExpr) -> CGFloat? {
        CGFloat(finiteSyntax: expr)
    }

    /// Parses a finite, non-negative `CGFloat` (`>= 0`) from `expr`, normalizing `-0.0` to `0.0`.
    public static func nonNegativeFiniteCGFloat(_ expr: ModifierExpr) -> CGFloat? {
        CGFloat(nonNegativeFiniteSyntax: expr)
    }

    /// Parses a strictly positive finite `CGFloat` (`> 0`) from `expr`.
    public static func positiveFiniteCGFloat(_ expr: ModifierExpr) -> CGFloat? {
        CGFloat(positiveFiniteSyntax: expr)
    }
}

extension String: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .string(let value, _) = syntax else {
            return nil
        }
        self = value
    }
}

extension Bool: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .bool(let value) = syntax else {
            return nil
        }
        self = value
    }
}

extension Set: SyntaxConvertible where Element: SyntaxConvertible & Hashable {
    public init?(syntax: ModifierExpr) {
        // Handle array syntax like [.medium, .large] or ["event1", "event2"]
        if case .array(let arrayElements) = syntax {
            var elements = Set<Element>()
            elements.reserveCapacity(arrayElements.count)
            for item in arrayElements {
                guard let element = Element(syntax: item) else {
                    return nil
                }
                elements.insert(element)
            }
            self = elements
            return
        }

        // Handle single element
        if let element = Element(syntax: syntax) {
            self = [element]
            return
        }

        return nil
    }
}
