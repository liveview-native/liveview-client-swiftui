import Foundation

/// Supported CSS-style type hints for `attr(name type(<type>))` expressions inside `style="..."`.
public enum ModifierAttrType: String, Sendable, Equatable, Hashable, CaseIterable {
    case string
    case number
    case integer
    case length
    case angle
    case color
    case url
    case boolean
}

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

    /// A unary prefix operator expression (e.g. `-10`, `+5`, `-.infinity`, `...5`, `..<5`).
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

    /// A template slot symbol reference (e.g. `:badge`, `:sheet`).
    case slot(String)

    /// A dynamic attribute lookup expression (e.g. `attr(padding type(<length>), 16)`).
    case attr(name: String, typeHint: ModifierAttrType?, fallback: ModifierExpr?)

    /// A CSS hex color literal (e.g. `#f00`, `#ff0000`, `#ff000080`).
    case cssColor(String)

    /// A degree-suffixed angle literal (e.g. `45deg`, `12.5deg`).
    case angleDegrees(Double, raw: String)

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

    /// Creates a degree-suffixed angle literal expression from a `Double`.
    public static func angleDegrees(_ value: Double) -> ModifierExpr {
        .angleDegrees(value, raw: "\(value)deg")
    }

    /// Creates a string literal expression from a decoded `String`, properly escaping
    /// quotes, backslashes, and control characters in its raw representation.
    public static func string(_ value: String) -> ModifierExpr {
        .string(value, raw: Self.escapedStringLiteral(value))
    }

    private static func escapedStringLiteral(_ value: String) -> String {
        var result = "\""
        result.reserveCapacity(value.utf8.count + 2)
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x5C: // '\'
                result.append("\\\\")
            case 0x22: // '"'
                result.append("\\\"")
            case 0x0A: // '\n'
                result.append("\\n")
            case 0x0D: // '\r'
                result.append("\\r")
            case 0x09: // '\t'
                result.append("\\t")
            case 0x00: // '\0'
                result.append("\\0")
            case 0x01...0x1F, 0x7F:
                result.append("\\u{\(String(scalar.value, radix: 16, uppercase: true))}")
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        result.append("\"")
        return result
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

    /// Returns the dotted identifier path when this expression is a bare identifier
    /// or a chain of member accesses rooted at an identifier (e.g. `"Color"`,
    /// `"Font.Design"`, `"SwiftUI.Alignment"`), or `nil` for implicit-base members,
    /// calls, or literals.
    public var dottedIdentifierPath: String? {
        var parts: [String] = []
        var current = self
        while true {
            switch current {
            case .identifier(let name):
                if parts.isEmpty {
                    return name
                }
                parts.append(name)
                return parts.reversed().joined(separator: ".")
            case .member(let base, let name):
                guard let base else { return nil }
                parts.append(name)
                current = base
            default:
                return nil
            }
        }
    }

    /// Extracts a member name from `.foo` or `AllowedBase.foo`.
    ///
    /// - If `base` is `nil` (leading-dot implicit member syntax like `.automatic`), returns `name`.
    /// - If `base` is present, its dotted identifier path (optionally prefixed with `SwiftUI.`
    ///   or `SwiftUICore.`) MUST match one of `allowedBases`. Rejects arbitrary unrelated bases
    ///   such as `Color.automatic`.
    public func memberName(allowingBases allowedBases: [String] = []) -> String? {
        guard case .member(let base, let name) = self else { return nil }
        guard let base else { return name }
        guard !allowedBases.isEmpty, let basePath = base.dottedIdentifierPath else { return nil }
        if Self.matchesAllowedTypePath(basePath, allowedTypes: allowedBases) {
            return name
        }
        return nil
    }

    /// Convenience overload accepting a single allowed base type name (e.g. `"Alignment"`
    /// or `"Font.Design"`).
    public func memberName(allowingBase allowedBase: String) -> String? {
        memberName(allowingBases: [allowedBase])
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
    ///
    /// Formatted iteratively (zero call-stack recursion) and bounded for safety.
    public var trimmedDescription: String {
        ModifierSyntaxFormatter.format(expr: self, maxCharacters: ModifierSyntaxFormatter.defaultMaxDescriptionCharacters)
    }

    /// Returns a stack-safe, source-formatted representation truncated to at most
    /// `maxCharacters` characters (using `"..."` when truncated).
    public func boundedDescription(maxCharacters: Int = 160) -> String {
        ModifierSyntaxFormatter.format(expr: self, maxCharacters: max(0, maxCharacters))
    }

    internal static func matchesAllowedTypePath(_ path: String, allowedTypes: [String]) -> Bool {
        if allowedTypes.contains(path) {
            return true
        }
        if path.hasPrefix("SwiftUI.") {
            let stripped = String(path.dropFirst("SwiftUI.".count))
            if allowedTypes.contains(stripped) {
                return true
            }
        } else if path.hasPrefix("SwiftUICore.") {
            let stripped = String(path.dropFirst("SwiftUICore.".count))
            if allowedTypes.contains(stripped) {
                return true
            }
        }
        return false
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
        ModifierSyntaxFormatter.format(argument: self, maxCharacters: ModifierSyntaxFormatter.defaultMaxDescriptionCharacters)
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

    /// Compares semantic fields (`callee` and `arguments`), ignoring formatting/source trivia in `rawSource`.
    public static func == (lhs: ModifierCall, rhs: ModifierCall) -> Bool {
        lhs.callee == rhs.callee && lhs.arguments == rhs.arguments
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

    /// Returns `true` when `callee` is a direct initializer for one of `typeNames`
    /// (`Type(...)`, `Type.init(...)`, `SwiftUI.Type(...)`, `SwiftUI.Type.init(...)`),
    /// or `.init(...)` when `allowImplicitInit` is `true`.
    public func isInitializerCall(
        for typeNames: [String],
        allowImplicitInit: Bool = true
    ) -> Bool {
        if let path = callee.dottedIdentifierPath,
           ModifierExpr.matchesAllowedTypePath(path, allowedTypes: typeNames)
        {
            return true
        }
        if case .member(let base, let memberName) = callee, memberName == "init" {
            if let base {
                guard let basePath = base.dottedIdentifierPath else { return false }
                return ModifierExpr.matchesAllowedTypePath(basePath, allowedTypes: typeNames)
            }
            return allowImplicitInit
        }
        return false
    }

    /// Convenience overload accepting a single allowed initializer type name (e.g. `"CGPoint"`
    /// or `"Locale.Language"`).
    public func isInitializerCall(
        for typeName: String,
        allowImplicitInit: Bool = true
    ) -> Bool {
        isInitializerCall(for: [typeName], allowImplicitInit: allowImplicitInit)
    }

    /// Source-formatted comma-separated argument list.
    public var argumentsDescription: String {
        ModifierSyntaxFormatter.format(arguments: arguments, maxCharacters: ModifierSyntaxFormatter.defaultMaxDescriptionCharacters)
    }

    /// Source-formatted representation of this call.
    public var trimmedDescription: String {
        if let rawSource {
            return ModifierSyntaxFormatter.truncate(rawSource, maxCharacters: ModifierSyntaxFormatter.defaultMaxDescriptionCharacters)
        }
        return ModifierSyntaxFormatter.format(call: self, maxCharacters: ModifierSyntaxFormatter.defaultMaxDescriptionCharacters)
    }

    /// Returns a stack-safe, source-formatted representation of this call truncated to at most
    /// `maxCharacters` characters (using `"..."` when truncated).
    public func boundedDescription(maxCharacters: Int = 160) -> String {
        let limit = max(0, maxCharacters)
        if let rawSource {
            return ModifierSyntaxFormatter.truncate(rawSource, maxCharacters: limit)
        }
        return ModifierSyntaxFormatter.format(call: self, maxCharacters: limit)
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
    /// and positional unlabeled arguments only appear within `0..<max(0, maxUnlabeled)`.
    public func validateArguments(
        allowedLabels: Set<String>,
        maxUnlabeled: Int = 0,
        modifier: String
    ) throws {
        let unlabeledLimit = max(0, maxUnlabeled)
        var seenLabels = Set<String>()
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
                guard index < unlabeledLimit else {
                    throw ModifierParseError.unexpectedArgumentCount(
                        modifier: modifier,
                        expected: Array(0...unlabeledLimit),
                        found: arguments.count
                    )
                }
            }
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
                reason: "could not parse '\(arg.expression.boundedDescription())' as \(T.self)"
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
                reason: "could not parse '\(arg.expression.boundedDescription())' as \(T.self)"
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
                reason: "could not parse '\(arg.expression.boundedDescription())' as \(T.self)"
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
                reason: "could not parse '\(arg.expression.boundedDescription())' as \(T.self)"
            )
        }
        return value
    }
}

// MARK: - Iterative Stack-Safe AST Formatter

private enum ModifierSyntaxFormatter {
    static let defaultMaxDescriptionCharacters = 4_096

    private enum Op {
        case expr(ModifierExpr)
        case arg(ModifierArgument)
        case call(ModifierCall)
        case text(String)
    }

    static func truncate(_ text: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }
        guard text.count > maxCharacters else { return text }
        if maxCharacters <= 3 {
            return String(text.prefix(maxCharacters))
        }
        return String(text.prefix(maxCharacters - 3)) + "..."
    }

    static func format(expr: ModifierExpr, maxCharacters: Int) -> String {
        run(initial: [.expr(expr)], maxCharacters: maxCharacters)
    }

    static func format(argument: ModifierArgument, maxCharacters: Int) -> String {
        run(initial: [.arg(argument)], maxCharacters: maxCharacters)
    }

    static func format(call: ModifierCall, maxCharacters: Int) -> String {
        run(initial: [.call(call)], maxCharacters: maxCharacters)
    }

    static func format(arguments: [ModifierArgument], maxCharacters: Int) -> String {
        guard !arguments.isEmpty else { return "" }
        var ops: [Op] = []
        ops.reserveCapacity(arguments.count * 2)
        for index in arguments.indices.reversed() {
            ops.append(.arg(arguments[index]))
            if index > 0 {
                ops.append(.text(", "))
            }
        }
        return run(initial: ops, maxCharacters: maxCharacters)
    }

    private static func run(initial: [Op], maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }

        var stack = initial
        var output = ""
        var charCount = 0
        var truncated = false

        func appendPiece(_ piece: String) {
            guard !piece.isEmpty else { return }
            let remaining = maxCharacters - charCount
            if piece.count <= remaining {
                output.append(piece)
                charCount += piece.count
            } else {
                // Keep exact character budget so we can apply "..." cleanly once we exit.
                if remaining > 0 {
                    output.append(contentsOf: piece.prefix(remaining))
                    charCount = maxCharacters
                }
                truncated = true
            }
        }

        while let op = stack.popLast() {
            if truncated {
                break
            }
            if charCount >= maxCharacters {
                // Still have pending work beyond maxCharacters -> mark truncated and stop.
                truncated = true
                break
            }

            switch op {
            case .text(let piece):
                appendPiece(piece)

            case .arg(let argument):
                stack.append(.expr(argument.expression))
                if let label = argument.label {
                    stack.append(.text("\(label): "))
                }

            case .call(let call):
                if let rawSource = call.rawSource {
                    appendPiece(rawSource)
                } else {
                    stack.append(.text(")"))
                    for index in call.arguments.indices.reversed() {
                        stack.append(.arg(call.arguments[index]))
                        if index > 0 {
                            stack.append(.text(", "))
                        }
                    }
                    stack.append(.text("("))
                    stack.append(.expr(call.callee))
                }

            case .expr(let expr):
                switch expr {
                case .identifier(let name):
                    appendPiece(name)

                case .member(let base, let name):
                    if let base {
                        stack.append(.text(".\(name)"))
                        stack.append(.expr(base))
                    } else {
                        appendPiece(".\(name)")
                    }

                case .call(let call):
                    stack.append(.call(call))

                case .integer(_, let raw):
                    appendPiece(raw)

                case .float(_, let raw):
                    appendPiece(raw)

                case .string(_, let raw):
                    appendPiece(raw)

                case .interpolatedString(let raw):
                    appendPiece(raw)

                case .bool(let value):
                    appendPiece(value ? "true" : "false")

                case .nil:
                    appendPiece("nil")

                case .prefix(let prefixOp, let operand):
                    stack.append(.expr(operand))
                    stack.append(.text(prefixOp))

                case .postfix(let operand, let postfixOp):
                    stack.append(.text(postfixOp))
                    stack.append(.expr(operand))

                case .infix(let lhs, let infixOp, let rhs):
                    stack.append(.expr(rhs))
                    stack.append(.text(infixOp))
                    stack.append(.expr(lhs))

                case .array(let elements):
                    stack.append(.text("]"))
                    for index in elements.indices.reversed() {
                        stack.append(.expr(elements[index]))
                        if index > 0 {
                            stack.append(.text(", "))
                        }
                    }
                    stack.append(.text("["))

                case .tuple(let elements):
                    stack.append(.text(")"))
                    for index in elements.indices.reversed() {
                        stack.append(.arg(elements[index]))
                        if index > 0 {
                            stack.append(.text(", "))
                        }
                    }
                    stack.append(.text("("))

                case .keyPath(let root, let components):
                    let prefix = root ?? ""
                    if components.isEmpty {
                        appendPiece("\\\(prefix)")
                    } else {
                        appendPiece("\\\(prefix).\(components.joined(separator: "."))")
                    }

                case .slot(let name):
                    appendPiece(":\(name)")

                case .attr(let name, let typeHint, let fallback):
                    stack.append(.text(")"))
                    if let fallback {
                        stack.append(.expr(fallback))
                        stack.append(.text(", "))
                    }
                    if let typeHint {
                        stack.append(.text(" type(<\(typeHint.rawValue)>)"))
                    }
                    stack.append(.text("attr(\(name)"))

                case .cssColor(let hex):
                    appendPiece(hex)

                case .angleDegrees(_, let raw):
                    appendPiece(raw)
                }
            }
        }

        if truncated {
            if maxCharacters <= 3 {
                return String(output.prefix(maxCharacters))
            }
            return String(output.prefix(maxCharacters - 3)) + "..."
        }
        return output
    }
}
