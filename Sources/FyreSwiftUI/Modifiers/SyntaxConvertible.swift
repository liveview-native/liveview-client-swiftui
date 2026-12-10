import SwiftParser
import SwiftSyntax
import SwiftUI

public protocol SyntaxConvertible {
    init?(syntax: some SyntaxProtocol)
}

extension FunctionCallExprSyntax {
    func argument(named name: String) -> LabeledExprSyntax? {
        return arguments.first(where: { $0.label?.text == name })
    }

    /// Returns the argument at positional `index` ONLY if it is unlabeled (`label == nil`).
    func unlabeledArgument(at index: Int) -> LabeledExprSyntax? {
        guard index >= 0, index < arguments.count else { return nil }
        let arg = arguments[index]
        return arg.label == nil ? arg : nil
    }

    func argument<T: SyntaxConvertible>(named name: String) -> T? {
        guard let arg = arguments.first(where: { $0.label?.text == name }) else {
            return nil
        }
        return T(syntax: arg.expression)
    }

    func argument<T: SyntaxConvertible>(named name: String, default defaultValue: T) -> T {
        guard let arg = arguments.first(where: { $0.label?.text == name }) else {
            return defaultValue
        }
        return T(syntax: arg.expression) ?? defaultValue
    }

    /// Validates that every argument label is in `allowed`, no label is duplicated,
    /// and positional unlabeled arguments only appear within `0..<maxUnlabeled`.
    func validateArguments(
        allowedLabels: Set<String>,
        maxUnlabeled: Int = 0,
        modifier: String
    ) throws {
        var seenLabels = Set<String>()
        var unlabeledCount = 0
        for (index, arg) in arguments.enumerated() {
            if let label = arg.label?.text {
                guard allowedLabels.contains(label) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: modifier,
                        argument: label,
                        reason: "unknown argument label '\(label)'"
                    )
                }
                guard seenLabels.insert(label).inserted else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: modifier,
                        argument: label,
                        reason: "duplicate argument label '\(label)'"
                    )
                }
            } else {
                guard index < maxUnlabeled else {
                    throw ModifierParseError.unexpectedArgumentCount(
                        modifier: modifier,
                        expected: Array(0...maxUnlabeled),
                        found: arguments.count
                    )
                }
                unlabeledCount += 1
            }
        }
        if unlabeledCount > maxUnlabeled {
            throw ModifierParseError.unexpectedArgumentCount(
                modifier: modifier,
                expected: Array(0...maxUnlabeled),
                found: arguments.count
            )
        }
    }

    /// Parses an optional labeled argument: returns `nil` when omitted or explicitly `nil`,
    /// throws if present with an unparseable value.
    func parseOptionalArgument<T: SyntaxConvertible>(
        named name: String,
        modifier: String
    ) throws -> T? {
        guard let arg = argument(named: name) else { return nil }
        if arg.expression.is(NilLiteralExprSyntax.self) {
            return nil
        }
        guard let value = T(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: modifier,
                argument: name,
                reason: "could not parse '\(arg.expression.trimmedDescription)' as \(T.self)"
            )
        }
        return value
    }

    /// Parses a defaulted labeled argument: returns `defaultValue` when omitted,
    /// throws if present with an unparseable value.
    func parseDefaultArgument<T: SyntaxConvertible>(
        named name: String,
        default defaultValue: T,
        modifier: String
    ) throws -> T {
        guard let arg = argument(named: name) else { return defaultValue }
        guard let value = T(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: modifier,
                argument: name,
                reason: "could not parse '\(arg.expression.trimmedDescription)' as \(T.self)"
            )
        }
        return value
    }

    /// Parses an optional unlabeled argument at `index`: returns `nil` when omitted or explicitly `nil`,
    /// throws if present with an unparseable value.
    func parseOptionalUnlabeledArgument<T: SyntaxConvertible>(
        at index: Int,
        name: String,
        modifier: String
    ) throws -> T? {
        guard let arg = unlabeledArgument(at: index) else { return nil }
        if arg.expression.is(NilLiteralExprSyntax.self) {
            return nil
        }
        guard let value = T(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: modifier,
                argument: name,
                reason: "could not parse '\(arg.expression.trimmedDescription)' as \(T.self)"
            )
        }
        return value
    }

    /// Parses a defaulted unlabeled argument at `index`: returns `defaultValue` when omitted,
    /// throws if present with an unparseable value.
    func parseDefaultUnlabeledArgument<T: SyntaxConvertible>(
        at index: Int,
        name: String,
        default defaultValue: T,
        modifier: String
    ) throws -> T {
        guard let arg = unlabeledArgument(at: index) else { return defaultValue }
        guard let value = T(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: modifier,
                argument: name,
                reason: "could not parse '\(arg.expression.trimmedDescription)' as \(T.self)"
            )
        }
        return value
    }
}

extension LabeledExprListSyntax {
    subscript(index: Int) -> LabeledExprSyntax {
        return self[self.index(self.startIndex, offsetBy: index)]
    }
}

extension Optional: SyntaxConvertible where Wrapped: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        if syntax.is(NilLiteralExprSyntax.self) {
            self = .none
        } else if let wrapped = Wrapped.init(syntax: syntax) {
            self = .some(wrapped)
        } else {
            return nil
        }
    }
}

extension Int: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle unary +/- numbers: -10 or +10 is parsed as PrefixOperatorExpr("+/-", IntegerLiteralExpr)
        if let prefixExpr = syntax.as(PrefixOperatorExprSyntax.self) {
            let op = prefixExpr.operator.text
            if op == "-",
               let value = prefixExpr.expression.as(IntegerLiteralExprSyntax.self)?.representedLiteralValue {
                self = -value
                return
            }
            if op == "+",
               let value = prefixExpr.expression.as(IntegerLiteralExprSyntax.self)?.representedLiteralValue {
                self = value
                return
            }
            return nil
        }
        guard let value = syntax.as(IntegerLiteralExprSyntax.self)?.representedLiteralValue
        else { return nil }
        self = value
    }
}

extension Double: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle explicit .infinity / Double.infinity / CGFloat.infinity
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.declName.baseName.text == "infinity" {
            let baseName = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            if baseName == nil || baseName == "Double" || baseName == "CGFloat" {
                self = .infinity
                return
            }
        }
        // Handle unary +/- numbers: -10.5, +10.5, -.infinity, +.infinity
        if let prefixExpr = syntax.as(PrefixOperatorExprSyntax.self) {
            let op = prefixExpr.operator.text
            guard op == "-" || op == "+" else { return nil }
            let sign: Double = op == "-" ? -1.0 : 1.0

            if let memberAccess = prefixExpr.expression.as(MemberAccessExprSyntax.self),
               memberAccess.declName.baseName.text == "infinity" {
                let baseName = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
                if baseName == nil || baseName == "Double" || baseName == "CGFloat" {
                    self = sign * .infinity
                    return
                }
            }
            if let value = prefixExpr.expression.as(FloatLiteralExprSyntax.self)?.representedLiteralValue {
                // Reject overflowed float literals (e.g. 1e400) that parse to infinity
                guard value.isFinite else { return nil }
                self = sign * value
                return
            }
            if let value = prefixExpr.expression.as(IntegerLiteralExprSyntax.self)?.representedLiteralValue {
                let converted = sign * Double(value)
                guard converted.isFinite else { return nil }
                self = converted
                return
            }
            return nil
        }
        if let value = syntax.as(FloatLiteralExprSyntax.self)?.representedLiteralValue {
            guard value.isFinite else { return nil }
            self = value
            return
        }
        if let intValue = syntax.as(IntegerLiteralExprSyntax.self)?.representedLiteralValue {
            let converted = Double(intValue)
            guard converted.isFinite else { return nil }
            self = converted
            return
        }
        return nil
    }
}

extension CGFloat: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle unary +/- and explicit .infinity via Double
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
    public init?(syntax: some SyntaxProtocol) {
        // Uses SwiftParser's representedLiteralValue to decode escapes (\n, \", \u{...})
        // and reject interpolations or malformed literals.
        guard let literal = syntax.as(StringLiteralExprSyntax.self),
              let value = literal.representedLiteralValue
        else { return nil }
        self = value
    }
}

extension Bool: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        switch syntax.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind {
        case .keyword(.true):
            self = true
        case .keyword(.false):
            self = false
        default:
            return nil
        }
    }
}

extension Set: SyntaxConvertible where Element: SyntaxConvertible & Hashable {
    public init?(syntax: some SyntaxProtocol) {
        // Handle array syntax like [.medium, .large] or ["event1", "event2"]
        if let arrayExpr = syntax.as(ArrayExprSyntax.self) {
            var elements = Set<Element>()
            for arrayElement in arrayExpr.elements {
                if let element = Element(syntax: arrayElement.expression) {
                    elements.insert(element)
                } else {
                    return nil
                }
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
