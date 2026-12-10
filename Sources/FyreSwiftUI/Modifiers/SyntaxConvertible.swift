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
                // Handle Int.min literal (`-9223372036854775808`) whose unsigned magnitude overflowed Int
                let cleaned = raw.replacingOccurrences(of: "_", with: "")
                guard !cleaned.hasPrefix("0x"), !cleaned.hasPrefix("0X"),
                      !cleaned.hasPrefix("0b"), !cleaned.hasPrefix("0B"),
                      !cleaned.hasPrefix("0o"), !cleaned.hasPrefix("0O"),
                      let parsed = Int("-" + cleaned) else {
                    return nil
                }
                self = parsed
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
                let cleaned = raw.replacingOccurrences(of: "_", with: "")
                guard let parsed = Double(cleaned), parsed.isFinite else { return nil }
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
            let cleaned = raw.replacingOccurrences(of: "_", with: "")
            guard let parsed = Double(cleaned), parsed.isFinite else { return nil }
            self = parsed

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
