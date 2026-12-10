import Foundation

/// A single parsed expression inside a Fyre `style="..."` modifier chain.
///
/// Replaces `SwiftSyntax` with a lightweight, zero-dependency, `Sendable` AST
/// tailored to SwiftUI modifier syntax (calls, member chains, literals, ranges,
/// arrays, tuples, key paths, and `$binding` identifiers).
public indirect enum ModifierExpr: Sendable, Equatable {
    /// A bare identifier or `$binding` reference (e.g. `myTemplate`, `Color`, `$isPresented`).
    case identifier(String)

    /// A member access expression (e.g. `.blue`, `Color.red`, `Font.TextStyle.title`).
    /// `base == nil` represents leading-dot implicit member syntax (`.blue`).
    case member(base: ModifierExpr?, name: String)

    /// A function, method, or initializer call expression.
    case call(ModifierCall)

    /// An integer literal with its pre-parsed value (`nil` if magnitude overflowed `Int`,
    /// preserving `raw` so unary `-9223372036854775808` can parse `Int.min` safely).
    case integer(Int?, raw: String)

    /// A floating-point literal with its pre-parsed `Double` value and raw lexeme.
    case float(Double?, raw: String)

    /// A decoded string literal and its raw source representation.
    case string(String, raw: String)

    /// A string literal containing Swift interpolation (`\(...)`), preserved so modifier
    /// argument parsers reject it with `FYRE-MOD-002` rather than aborting the call.
    case interpolatedString(raw: String)

    /// A boolean literal (`true` or `false`).
    case bool(Bool)

    /// The `nil` literal.
    case `nil`

    /// A unary prefix operator expression (e.g. `-10`, `+5`, `-.infinity`, `...5`).
    case prefix(op: String, operand: ModifierExpr)

    /// A unary postfix operator expression (e.g. `5...`).
    case postfix(operand: ModifierExpr, op: String)

    /// A binary infix operator expression (e.g. `2...5`, `1..<10`).
    case infix(lhs: ModifierExpr, op: String, rhs: ModifierExpr)

    /// An array literal (e.g. `[.red, .blue]`).
    case array([ModifierExpr])

    /// A tuple expression (e.g. `(x: 1, y: 0, z: 0)`).
    case tuple([ModifierArgument])

    /// A key path expression (e.g. `\.colorScheme`, `\EnvironmentValues.colorScheme`).
    case keyPath(root: String?, components: [String])

    // MARK: - Convenience Constructors

    /// Creates a leading-dot implicit member expression (`.name`).
    public static func member(name: String) -> ModifierExpr {
        .member(base: nil, name: name)
    }

    /// Creates an integer literal expression from an `Int`.
    public static func integer(_ value: Int) -> ModifierExpr {
        .integer(value, raw: String(value))
    }

    /// Creates a floating-point literal expression from a `Double`.
    public static func float(_ value: Double) -> ModifierExpr {
        .float(value, raw: String(value))
    }

    /// Creates a string literal expression from a decoded `String`.
    public static func string(_ value: String) -> ModifierExpr {
        .string(value, raw: "\"\(value)\"")
    }

    // MARK: - Inspection Helpers

    /// Returns `true` when this expression is the `nil` literal.
    public var isNil: Bool {
        if case .nil = self { return true }
        return false
    }

    /// Returns the identifier name if this expression is `.identifier`.
    public var identifierName: String? {
        if case .identifier(let name) = self { return name }
        return nil
    }

    /// Returns the member name if this expression is `.member`.
    public var memberName: String? {
        if case .member(_, let name) = self { return name }
        return nil
    }

    /// Returns the base and member name if this expression is `.member`.
    public var memberAccess: (base: ModifierExpr?, name: String)? {
        if case .member(let base, let name) = self { return (base, name) }
        return nil
    }

    /// Returns the underlying ``ModifierCall`` if this expression is `.call`.
    public var callValue: ModifierCall? {
        if case .call(let call) = self { return call }
        return nil
    }

    /// Returns a clean source-formatted representation of this expression for diagnostics
    /// and qualified type-name matching (e.g. `"Font.TextStyle"`, `".init"`, `".blue"`).
    public var trimmedDescription: String {
        switch self {
        case .identifier(let name):
            return name
        case .member(let base, let name):
            if let base {
                return "\(base.trimmedDescription).\(name)"
            }
            return ".\(name)"
        case .call(let call):
            return call.trimmedDescription
        case .integer(_, let raw):
            return raw
        case .float(_, let raw):
            return raw
        case .string(_, let raw):
            return raw
        case .interpolatedString(let raw):
            return raw
        case .bool(let value):
            return value ? "true" : "false"
        case .nil:
            return "nil"
        case .prefix(let op, let operand):
            return "\(op)\(operand.trimmedDescription)"
        case .postfix(let operand, let op):
            return "\(operand.trimmedDescription)\(op)"
        case .infix(let lhs, let op, let rhs):
            return "\(lhs.trimmedDescription)\(op)\(rhs.trimmedDescription)"
        case .array(let elements):
            return "[\(elements.map(\.trimmedDescription).joined(separator: ", "))]"
        case .tuple(let elements):
            return "(\(elements.map(\.trimmedDescription).joined(separator: ", ")))"
        case .keyPath(let root, let components):
            let prefix = root ?? ""
            if components.isEmpty {
                return "\\\(prefix)"
            }
            return "\\\(prefix).\(components.joined(separator: "."))"
        }
    }
}

/// A single labeled or unlabeled argument inside a ``ModifierCall`` or tuple.
public struct ModifierArgument: Sendable, Equatable {
    public let label: String?
    public let expression: ModifierExpr

    public init(label: String? = nil, expression: ModifierExpr) {
        self.label = label
        self.expression = expression
    }

    /// Source-formatted representation (`label: expr` or `expr`).
    public var trimmedDescription: String {
        if let label {
            return "\(label): \(expression.trimmedDescription)"
        }
        return expression.trimmedDescription
    }
}

/// A parsed function, method, or initializer call inside a Fyre `style="..."` string.
public struct ModifierCall: Sendable, Equatable {
    public let callee: ModifierExpr
    public let arguments: [ModifierArgument]
    public let rawSource: String?

    public init(
        callee: ModifierExpr,
        arguments: [ModifierArgument] = [],
        rawSource: String? = nil
    ) {
        self.callee = callee
        self.arguments = arguments
        self.rawSource = rawSource
    }

    /// Convenience initializer for constructing a bare modifier call by name.
    public init(name: String, arguments: [ModifierArgument] = []) {
        self.callee = .identifier(name)
        self.arguments = arguments
        self.rawSource = nil
    }

    /// The base function or method name being called (e.g. `"padding"`, `"system"`, `"Color"`).
    public var name: String {
        switch callee {
        case .identifier(let name):
            return name
        case .member(_, let name):
            return name
        default:
            return ""
        }
    }

    /// The receiver base expression if `callee` is a member access, or `nil` otherwise.
    public var base: ModifierExpr? {
        if case .member(let base, _) = callee {
            return base
        }
        return nil
    }

    /// Source-formatted comma-separated argument list.
    public var argumentsDescription: String {
        arguments.map(\.trimmedDescription).joined(separator: ", ")
    }

    /// Source-formatted representation of this call.
    public var trimmedDescription: String {
        if let rawSource {
            return rawSource
        }
        return "\(callee.trimmedDescription)(\(argumentsDescription))"
    }

    // MARK: - Argument Lookup & Validation

    /// Returns the first argument matching exact `label == name`.
    public func argument(named name: String) -> ModifierArgument? {
        arguments.first(where: { $0.label == name })
    }

    /// Returns the argument at positional `index` ONLY if it is unlabeled (`label == nil`).
    public func unlabeledArgument(at index: Int) -> ModifierArgument? {
        guard index >= 0, index < arguments.count else { return nil }
        let arg = arguments[index]
        return arg.label == nil ? arg : nil
    }

    /// Parses a labeled argument as `T`, returning `nil` if absent or unparseable.
    public func argument<T: SyntaxConvertible>(named name: String) -> T? {
        guard let arg = arguments.first(where: { $0.label == name }) else {
            return nil
        }
        return T(syntax: arg.expression)
    }

    /// Parses a labeled argument as `T`, falling back to `defaultValue` if absent or unparseable.
    public func argument<T: SyntaxConvertible>(named name: String, default defaultValue: T) -> T {
        guard let arg = arguments.first(where: { $0.label == name }) else {
            return defaultValue
        }
        return T(syntax: arg.expression) ?? defaultValue
    }

    /// Validates that every argument label is in `allowedLabels`, no label is duplicated,
    /// and positional unlabeled arguments only appear within `0..<maxUnlabeled`.
    public func validateArguments(
        allowedLabels: Set<String>,
        maxUnlabeled: Int = 0,
        modifier: String
    ) throws {
        var seenLabels = Set<String>()
        var unlabeledCount = 0
        for (index, arg) in arguments.enumerated() {
            if let label = arg.label {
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
    public func parseOptionalArgument<T: SyntaxConvertible>(
        named name: String,
        modifier: String
    ) throws -> T? {
        guard let arg = argument(named: name) else { return nil }
        if arg.expression.isNil {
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
    public func parseDefaultArgument<T: SyntaxConvertible>(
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
    public func parseOptionalUnlabeledArgument<T: SyntaxConvertible>(
        at index: Int,
        name: String,
        modifier: String
    ) throws -> T? {
        guard let arg = unlabeledArgument(at: index) else { return nil }
        if arg.expression.isNil {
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
    public func parseDefaultUnlabeledArgument<T: SyntaxConvertible>(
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
