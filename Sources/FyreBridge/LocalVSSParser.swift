import Foundation

// MARK: - VSS 1.0 Security & Resource Limits (§2.3)

/// Resource and security bounds enforced by the VSS 1.0 Core parser and engine (§2.3).
public enum LocalVSSLimits {
    /// Maximum byte budget per stylesheet source (UTF-8 bytes).
    public static let maxStylesheetBytes: Int = 512_000
    /// Maximum nesting depth for rules, at-rules, and logical selector expressions.
    public static let maxNestingDepth: Int = 64
    /// Maximum `@import` chain depth.
    public static let maxImportDepth: Int = 8
    /// Maximum recursive substitution depth for `var()` / `attr()` fallbacks.
    public static let maxVarExpansionDepth: Int = 32
    /// Maximum expanded UTF-8 byte length for a single resolved modifier statement.
    public static let maxVarExpandedBytes: Int = 4_096
}

// MARK: - Diagnostics

/// Structured warning or informational diagnostic produced during VSS parsing or resolution (§13).
public struct VSSDiagnostic: Sendable, Equatable {
    public enum Severity: String, Sendable, Equatable {
        case info
        case warning
    }

    public let severity: Severity
    public let message: String

    public init(severity: Severity = .warning, message: String) {
        self.severity = severity
        self.message = message
    }
}

// MARK: - Specificity (§5.3)

/// CSS Selectors Level 4 specificity 3-tuple `(A, B, C)` (§5.3).
public struct VSSSpecificity: Sendable, Equatable, Hashable, Comparable {
    public let a: Int
    public let b: Int
    public let c: Int

    public static let zero = VSSSpecificity(a: 0, b: 0, c: 0)

    public init(a: Int, b: Int, c: Int) {
        self.a = a
        self.b = b
        self.c = c
    }

    public static func < (lhs: VSSSpecificity, rhs: VSSSpecificity) -> Bool {
        if lhs.a != rhs.a { return lhs.a < rhs.a }
        if lhs.b != rhs.b { return lhs.b < rhs.b }
        return lhs.c < rhs.c
    }

    public static func + (lhs: VSSSpecificity, rhs: VSSSpecificity) -> VSSSpecificity {
        VSSSpecificity(a: lhs.a + rhs.a, b: lhs.b + rhs.b, c: lhs.c + rhs.c)
    }
}

// MARK: - Selector AST (§5)

public enum VSSAttributeOperator: Sendable, Equatable, Hashable {
    case exists
    case equals
    case includes
    case dashMatch
    case prefix
    case suffix
    case substring
}

public enum VSSAttributeCaseSensitivity: Sendable, Equatable, Hashable {
    case sensitive
    case insensitive
}

public struct VSSNthExpression: Sendable, Equatable, Hashable {
    public let a: Int
    public let b: Int
    public let ofSelectors: [VSSComplexSelector]?

    public init(a: Int, b: Int, ofSelectors: [VSSComplexSelector]? = nil) {
        self.a = a
        self.b = b
        self.ofSelectors = ofSelectors
    }

    public func matches(oneBasedIndex index: Int) -> Bool {
        guard index >= 1 else { return false }
        if a == 0 {
            return index == b
        }
        let (diff, overflow) = index.subtractingReportingOverflow(b)
        guard !overflow else { return false }
        if diff % a != 0 { return false }
        return (diff / a) >= 0
    }
}

public enum VSSPseudoClass: Sendable, Equatable, Hashable {
    case root
    case firstChild
    case lastChild
    case onlyChild
    case nthChild(VSSNthExpression)
    case nthLastChild(VSSNthExpression)
    case empty
    case hover
    case active
    case focus
    case focusVisible
    case focusWithin
    case disabled
    case enabled
    case checked
    case invalid
    case placeholderShown
    case isSelectors([VSSComplexSelector])
    case whereSelectors([VSSComplexSelector])
    case notSelectors([VSSComplexSelector])
    case hasSelectors([VSSRelativeSelector])
}

public enum VSSPseudoElement: Sendable, Equatable, Hashable {
    case slot(String)
}

public enum VSSSimpleSelector: Sendable, Equatable, Hashable {
    case type(String)
    case universal
    case className(String)
    case id(String)
    case attribute(
        name: String,
        op: VSSAttributeOperator,
        value: String?,
        caseSensitivity: VSSAttributeCaseSensitivity
    )
    case pseudoClass(VSSPseudoClass)
    case nestingParent
}

public struct VSSCompoundSelector: Sendable, Equatable, Hashable {
    public let simples: [VSSSimpleSelector]
    public let pseudoElement: VSSPseudoElement?

    public init(simples: [VSSSimpleSelector], pseudoElement: VSSPseudoElement? = nil) {
        self.simples = simples
        self.pseudoElement = pseudoElement
    }

    public var specificity: VSSSpecificity {
        var total = VSSSpecificity.zero
        for simple in simples {
            switch simple {
            case .id:
                total = total + VSSSpecificity(a: 1, b: 0, c: 0)
            case .className, .attribute:
                total = total + VSSSpecificity(a: 0, b: 1, c: 0)
            case .type:
                total = total + VSSSpecificity(a: 0, b: 0, c: 1)
            case .universal, .nestingParent:
                break
            case let .pseudoClass(pc):
                switch pc {
                case .whereSelectors:
                    break
                case let .isSelectors(list), let .notSelectors(list):
                    if let maxSpec = list.map(\.specificity).max() {
                        total = total + maxSpec
                    }
                case let .hasSelectors(list):
                    if let maxSpec = list.map(\.specificity).max() {
                        total = total + maxSpec
                    }
                case let .nthChild(expr), let .nthLastChild(expr):
                    total = total + VSSSpecificity(a: 0, b: 1, c: 0)
                    if let ofList = expr.ofSelectors, let maxSpec = ofList.map(\.specificity).max() {
                        total = total + maxSpec
                    }
                default:
                    total = total + VSSSpecificity(a: 0, b: 1, c: 0)
                }
            }
        }
        if pseudoElement != nil {
            total = total + VSSSpecificity(a: 0, b: 0, c: 1)
        }
        return total
    }
}

public enum VSSCombinator: Sendable, Equatable, Hashable {
    case descendant
    case child
    case nextSibling
    case subsequentSibling
}

public struct VSSComplexSelectorSegment: Sendable, Equatable, Hashable {
    public let combinator: VSSCombinator
    public let compound: VSSCompoundSelector

    public init(combinator: VSSCombinator, compound: VSSCompoundSelector) {
        self.combinator = combinator
        self.compound = compound
    }
}

public struct VSSComplexSelector: Sendable, Equatable, Hashable {
    public let head: VSSCompoundSelector
    public let tail: [VSSComplexSelectorSegment]
    public let specificity: VSSSpecificity

    public init(head: VSSCompoundSelector, tail: [VSSComplexSelectorSegment] = []) {
        self.head = head
        self.tail = tail
        var spec = head.specificity
        for segment in tail {
            spec = spec + segment.compound.specificity
        }
        self.specificity = spec
    }

    public var rightmostCompound: VSSCompoundSelector {
        tail.last?.compound ?? head
    }
}

public struct VSSRelativeSelector: Sendable, Equatable, Hashable {
    public let leadingCombinator: VSSCombinator
    public let selector: VSSComplexSelector
    public let specificity: VSSSpecificity

    public init(leadingCombinator: VSSCombinator, selector: VSSComplexSelector) {
        self.leadingCombinator = leadingCombinator
        self.selector = selector
        self.specificity = selector.specificity
    }
}

// MARK: - Media Query AST (§9.2)

public enum VSSComparisonOp: String, Sendable, Equatable, Hashable {
    case lessThan = "<"
    case lessThanOrEqual = "<="
    case greaterThan = ">"
    case greaterThanOrEqual = ">="
    case equal = "="

    public var flipped: VSSComparisonOp {
        switch self {
        case .lessThan: return .greaterThan
        case .lessThanOrEqual: return .greaterThanOrEqual
        case .greaterThan: return .lessThan
        case .greaterThanOrEqual: return .lessThanOrEqual
        case .equal: return .equal
        }
    }
}

public struct VSSMediaRangeComparison: Sendable, Equatable, Hashable {
    public let op: VSSComparisonOp
    public let value: String

    public init(op: VSSComparisonOp, value: String) {
        self.op = op
        self.value = value
    }
}

public enum VSSMediaFeature: Sendable, Equatable, Hashable {
    case boolean(name: String)
    case exact(name: String, value: String)
    case range(name: String, comparisons: [VSSMediaRangeComparison])
}

public indirect enum VSSMediaCondition: Sendable, Equatable, Hashable {
    case feature(VSSMediaFeature)
    case not(VSSMediaCondition)
    case and([VSSMediaCondition])
    case or([VSSMediaCondition])
    case invalid
}

public enum VSSMediaType: Sendable, Equatable, Hashable {
    case all
    case screen
    case print
    case speech
    case other(String)
}

public struct VSSMediaQuery: Sendable, Equatable, Hashable {
    public let negated: Bool
    public let mediaType: VSSMediaType?
    public let condition: VSSMediaCondition?
    public let isInvalid: Bool

    public init(
        negated: Bool = false,
        mediaType: VSSMediaType? = nil,
        condition: VSSMediaCondition? = nil,
        isInvalid: Bool = false
    ) {
        self.negated = negated
        self.mediaType = mediaType
        self.condition = condition
        self.isInvalid = isInvalid
    }
}

public struct VSSMediaQueryList: Sendable, Equatable, Hashable {
    public let queries: [VSSMediaQuery]

    public init(queries: [VSSMediaQuery]) {
        self.queries = queries
    }
}

// MARK: - Supports Condition AST (§9.3)

public indirect enum VSSSupportsCondition: Sendable, Equatable, Hashable {
    case element(String)
    case modifier(name: String, arguments: String?, normalizedQuery: String)
    case not(VSSSupportsCondition)
    case and([VSSSupportsCondition])
    case or([VSSSupportsCondition])
    case invalid
}

// MARK: - Stylesheet & Rule AST (§6, §9, §10)

public enum VSSLayerTarget: Sendable, Equatable, Hashable {
    case named([String])
    case anonymous
}

public struct VSSImportRule: Sendable, Equatable {
    public let rawURL: String
    public let resolvedURL: URL?
    public let layer: VSSLayerTarget?
    public let supportsCondition: VSSSupportsCondition?
    public let mediaQuery: VSSMediaQueryList?

    public init(
        rawURL: String,
        resolvedURL: URL?,
        layer: VSSLayerTarget? = nil,
        supportsCondition: VSSSupportsCondition? = nil,
        mediaQuery: VSSMediaQueryList? = nil
    ) {
        self.rawURL = rawURL
        self.resolvedURL = resolvedURL
        self.layer = layer
        self.supportsCondition = supportsCondition
        self.mediaQuery = mediaQuery
    }
}

public struct VSSCustomPropertyDeclaration: Sendable, Equatable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public enum VSSRuleStatement: Sendable, Equatable {
    case reset
    case modifier(String)
}

public struct VSSStyleRule: Sendable, Equatable {
    public let selectors: [VSSComplexSelector]
    public let customProperties: [VSSCustomPropertyDeclaration]
    public let statements: [VSSRuleStatement]

    public init(
        selectors: [VSSComplexSelector],
        customProperties: [VSSCustomPropertyDeclaration] = [],
        statements: [VSSRuleStatement] = []
    ) {
        self.selectors = selectors
        self.customProperties = customProperties
        self.statements = statements
    }
}

public enum VSSStylesheetItem: Sendable, Equatable {
    case importRule(VSSImportRule)
    case layerStatement([[String]])
    case layerBlock(target: VSSLayerTarget, items: [VSSStylesheetItem])
    case mediaBlock(query: VSSMediaQueryList, items: [VSSStylesheetItem])
    case supportsBlock(condition: VSSSupportsCondition, items: [VSSStylesheetItem])
    case fontFace(FyreFontFacePayload)
    case styleRule(VSSStyleRule)
}

public struct VSSParsedStylesheet: Sendable, Equatable {
    public let items: [VSSStylesheetItem]
    public let fontFaces: [FyreFontFacePayload]
    public let diagnostics: [VSSDiagnostic]

    public init(
        items: [VSSStylesheetItem] = [],
        fontFaces: [FyreFontFacePayload] = [],
        diagnostics: [VSSDiagnostic] = []
    ) {
        self.items = items
        self.fontFaces = fontFaces
        self.diagnostics = diagnostics
    }
}

// MARK: - Framework-Agnostic VSS 1.0 Core Parser

/// Framework-agnostic parser for View Style Sheets (VSS) 1.0 Core.
///
/// Handles outer CSS lexical structure, `@import`, `@layer`, `@media`, `@supports`,
/// `@font-face`, CSS Selectors Level 4 with exact case-sensitive matching, CSS Nesting
/// Level 1 (`&`), and §6.1 statement-level brace disambiguation without hardcoding
/// any UI framework's modifier vocabulary.
public enum LocalVSSParser {
    /// Parses a complete VSS 1.0 stylesheet source.
    public static func parse(_ source: String, baseURL: URL? = nil) -> VSSParsedStylesheet {
        let byteCount = source.utf8.count
        if byteCount > LocalVSSLimits.maxStylesheetBytes {
            return VSSParsedStylesheet(
                diagnostics: [
                    VSSDiagnostic(
                        severity: .warning,
                        message: "VSS stylesheet exceeded maximum size limit of \(LocalVSSLimits.maxStylesheetBytes) bytes (\(byteCount) bytes)."
                    ),
                ]
            )
        }

        let cleaned = stripBOMAndComments(source)
        var scanner = Scanner(cleaned, baseURL: baseURL)
        let items = scanner.parseStylesheetBody(
            stopAtClosingBrace: false,
            allowImport: true,
            depth: 0
        )
        return VSSParsedStylesheet(
            items: items,
            fontFaces: scanner.fontFaces,
            diagnostics: scanner.diagnostics
        )
    }

    /// Parses an inline `style="..."` attribute into custom property declarations, `reset;`
    /// directives, and ordered opaque modifier statements (§7.1).
    public static func parseInlineStyle(
        _ rawStyle: String
    ) -> (
        customProperties: [VSSCustomPropertyDeclaration],
        statements: [VSSRuleStatement],
        diagnostics: [VSSDiagnostic]
    ) {
        let cleaned = stripBOMAndComments(rawStyle)
        var scanner = Scanner(cleaned, baseURL: nil)
        return scanner.parseInlineDeclarations()
    }

    /// Strips an optional leading UTF-8 BOM and all `/* ... */` block comments outside quoted strings (§4).
    ///
    /// Unclosed comments run to EOF. Line comments (`//`) are intentionally NOT stripped so
    /// unquoted URLs such as `https://example.com/...` remain intact.
    public static func stripBOMAndComments(_ source: String) -> String {
        var input = source[...]
        if input.hasPrefix("\u{FEFF}") {
            input = input.dropFirst()
        }
        guard input.contains("/*") else {
            return String(input)
        }

        var output = ""
        output.reserveCapacity(input.count)
        let chars = Array(input)
        let count = chars.count
        var i = 0
        var activeQuote: Character?

        while i < count {
            let ch = chars[i]
            if let quote = activeQuote {
                output.append(ch)
                if ch == "\\" && i + 1 < count {
                    i += 1
                    output.append(chars[i])
                } else if ch == quote {
                    activeQuote = nil
                }
                i += 1
                continue
            }

            if ch == "\"" || ch == "'" {
                activeQuote = ch
                output.append(ch)
                i += 1
                continue
            }

            if ch == "/" && i + 1 < count && chars[i + 1] == "*" {
                i += 2
                while i < count {
                    if chars[i] == "*" && i + 1 < count && chars[i + 1] == "/" {
                        i += 2
                        break
                    }
                    i += 1
                }
                // Preserve token separation where a comment occurred.
                output.append(" ")
                continue
            }

            output.append(ch)
            i += 1
        }

        return output
    }

    /// Resolves `rawURL` against `baseURL` while enforcing VSS §2.3 URL scheme sanitization.
    ///
    /// Rejects `javascript:`, `vbscript:`, control characters, and remote `file:` URLs.
    public static func resolveAndSanitizeURL(
        _ rawURL: String,
        baseURL: URL?,
        allowDataScheme: Bool = false
    ) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Reject ASCII control characters or embedded newlines in URLs.
        for scalar in trimmed.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return nil
            }
        }

        // Detect an explicit leading scheme (RFC 3986: ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ) ":")
        let explicitScheme = extractExplicitScheme(from: trimmed)
        if let scheme = explicitScheme {
            switch scheme {
            case "javascript", "vbscript":
                return nil
            case "http", "https":
                return URL(string: trimmed)?.standardized
            case "data":
                guard allowDataScheme else { return nil }
                return URL(string: trimmed)
            case "file":
                // Only allow local `file:` URLs when the requesting document/sheet itself is a local `file:` URL.
                guard let baseScheme = baseURL?.scheme?.lowercased(), baseScheme == "file" else {
                    return nil
                }
                guard let url = URL(string: trimmed)?.standardized else { return nil }
                if let host = url.host?.lowercased(), !host.isEmpty && host != "localhost" {
                    return nil
                }
                return url
            default:
                return nil
            }
        }

        // Protocol-relative URL (`//host/path`).
        if trimmed.hasPrefix("//") {
            if let base = baseURL,
               let baseScheme = base.scheme?.lowercased(),
               baseScheme == "http" || baseScheme == "https"
            {
                return URL(string: "\(baseScheme):\(trimmed)")?.standardized
            }
            return nil
        }

        // Relative URL resolution.
        if let base = baseURL, let baseScheme = base.scheme?.lowercased() {
            if baseScheme == "http" || baseScheme == "https" {
                guard let resolved = URL(string: trimmed, relativeTo: base)?.absoluteURL.standardized else {
                    return nil
                }
                let resolvedScheme = resolved.scheme?.lowercased()
                guard resolvedScheme == "http" || resolvedScheme == "https" else {
                    return nil
                }
                return resolved
            }
            if baseScheme == "file" {
                guard let resolved = URL(string: trimmed, relativeTo: base)?.absoluteURL.standardized else {
                    return nil
                }
                guard resolved.scheme?.lowercased() == "file" else {
                    return nil
                }
                if let host = resolved.host?.lowercased(), !host.isEmpty && host != "localhost" {
                    return nil
                }
                return resolved
            }
        }

        // Path-only resolution (e.g., `baseURL == nil`, `about:blank`, or path-only base URL).
        let basePath: String?
        if let base = baseURL, base.scheme?.lowercased() != "about" {
            let p = base.path
            basePath = p.isEmpty ? nil : p
        } else {
            basePath = nil
        }

        let resolvedPath = resolveRelativePath(trimmed, againstBasePath: basePath)
        return URL(string: resolvedPath)
    }

    private static func extractExplicitScheme(from value: String) -> String? {
        guard let colonIdx = value.firstIndex(of: ":") else {
            return nil
        }
        let prefix = value[..<colonIdx]
        guard !prefix.isEmpty else { return nil }
        // If a slash, query, or fragment appears before `:`, it is a relative path/query, not a scheme.
        for ch in prefix {
            if ch == "/" || ch == "?" || ch == "#" {
                return nil
            }
        }
        var lower = ""
        for scalar in prefix.unicodeScalars {
            // Strip ignorable spaces/tabs in case of obfuscated `java\tscript:`
            if scalar == " " || scalar == "\t" {
                continue
            }
            let v = scalar.value
            let isAlpha = (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
            let isDigit = (v >= 0x30 && v <= 0x39)
            let isExtra = v == 0x2B || v == 0x2D || v == 0x2E // + - .
            if lower.isEmpty {
                guard isAlpha else { return nil }
            } else {
                guard isAlpha || isDigit || isExtra else { return nil }
            }
            lower.append(Character(scalar).lowercased())
        }
        return lower.isEmpty ? nil : lower
    }

    private static func resolveRelativePath(_ raw: String, againstBasePath basePath: String?) -> String {
        // Split optional query/fragment.
        var pathPart = raw
        var suffix = ""
        if let splitIdx = raw.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            pathPart = String(raw[..<splitIdx])
            suffix = String(raw[splitIdx...])
        }

        let combined: String
        if pathPart.hasPrefix("/") {
            combined = pathPart
        } else if let basePath, !basePath.isEmpty {
            if let lastSlash = basePath.lastIndex(of: "/") {
                let dir = String(basePath[...lastSlash])
                combined = dir + pathPart
            } else {
                combined = "/" + pathPart
            }
        } else {
            combined = "/" + pathPart
        }

        // Normalize dot segments (`.` and `..`) without escaping root.
        var segments: [Substring] = []
        let hadLeadingSlash = combined.hasPrefix("/")
        for part in combined.split(separator: "/", omittingEmptySubsequences: false) {
            if part.isEmpty || part == "." {
                continue
            } else if part == ".." {
                if !segments.isEmpty {
                    segments.removeLast()
                }
            } else {
                segments.append(part)
            }
        }

        let normalized = (hadLeadingSlash ? "/" : "") + segments.joined(separator: "/")
        return (normalized.isEmpty ? "/" : normalized) + suffix
    }

    // MARK: - Standalone Public Sub-Parsers

    /// Parses a comma-separated CSS selector list (exact case-sensitive matching).
    public static func parseSelectorList(
        _ source: String,
        allowNesting: Bool = false
    ) -> [VSSComplexSelector]? {
        var parser = SelectorParser(source, allowNesting: allowNesting, allowHas: true, depth: 0)
        return parser.parseComplexSelectorList(forgiving: false)
    }

    /// Parses a CSS Media Queries Level 4/5 query list.
    public static func parseMediaQueryList(_ source: String) -> VSSMediaQueryList {
        MediaQueryParser.parseList(source)
    }

    /// Parses a VSS `@supports` condition expression (§9.3).
    public static func parseSupportsCondition(
        _ source: String,
        allowBareQuery: Bool = false
    ) -> VSSSupportsCondition {
        SupportsParser.parse(source, allowBareQuery: allowBareQuery, depth: 0)
    }

    // MARK: - Core Stylesheet & Rule Body Scanner

    private struct Scanner {
        let chars: [Character]
        let count: Int
        var index: Int = 0
        let baseURL: URL?
        var fontFaces: [FyreFontFacePayload] = []
        var diagnostics: [VSSDiagnostic] = []

        init(_ source: String, baseURL: URL?) {
            self.chars = Array(source)
            self.count = chars.count
            self.baseURL = baseURL
        }

        var isAtEnd: Bool { index >= count }

        func peek(_ offset: Int = 0) -> Character? {
            let pos = index + offset
            guard pos >= 0 && pos < count else { return nil }
            return chars[pos]
        }

        mutating func skipWhitespace() {
            while index < count && Self.isASCIIWhitespace(chars[index]) {
                index += 1
            }
        }

        static func isASCIIWhitespace(_ ch: Character) -> Bool {
            ch == " " || ch == "\t" || ch == "\n" || ch == "\r" || ch == "\u{000C}"
        }

        static func isIdentStart(_ ch: Character) -> Bool {
            if ch == "_" { return true }
            if let ascii = ch.asciiValue {
                return (ascii >= 0x41 && ascii <= 0x5A) || (ascii >= 0x61 && ascii <= 0x7A)
            }
            // Non-ASCII Unicode characters are valid CSS identifier characters.
            return true
        }

        static func isIdentChar(_ ch: Character) -> Bool {
            if ch == "_" || ch == "-" { return true }
            if let ascii = ch.asciiValue {
                return (ascii >= 0x41 && ascii <= 0x5A)
                    || (ascii >= 0x61 && ascii <= 0x7A)
                    || (ascii >= 0x30 && ascii <= 0x39)
            }
            return true
        }

        /// Parses a stylesheet body (top-level or inside `@layer`, `@media`, `@supports`).
        mutating func parseStylesheetBody(
            stopAtClosingBrace: Bool,
            allowImport: Bool,
            depth: Int
        ) -> [VSSStylesheetItem] {
            var items: [VSSStylesheetItem] = []
            var canAcceptImport = allowImport

            while !isAtEnd {
                skipWhitespace()
                guard let ch = peek() else { break }

                if ch == "}" {
                    if stopAtClosingBrace {
                        index += 1
                        break
                    } else {
                        // Stray closing brace at top-level; skip cleanly.
                        diagnostics.append(VSSDiagnostic(message: "Unexpected '}' at stylesheet top level."))
                        index += 1
                        continue
                    }
                }

                if ch == ";" {
                    index += 1
                    continue
                }

                if ch == "@" {
                    if let parsed = parseAtRule(
                        inRuleBodyParentSelectors: nil,
                        canAcceptImport: &canAcceptImport,
                        depth: depth
                    ) {
                        items.append(parsed)
                    }
                    continue
                }

                canAcceptImport = false
                if let ruleItems = parseQualifiedRule(depth: depth) {
                    items.append(contentsOf: ruleItems)
                }
            }

            return items
        }

        /// Parses an `@...` rule either at stylesheet level (`parentSelectors == nil`) or
        /// nested inside a style rule body (`parentSelectors != nil`).
        mutating func parseAtRule(
            inRuleBodyParentSelectors parentSelectors: [VSSComplexSelector]?,
            canAcceptImport: inout Bool,
            depth: Int
        ) -> VSSStylesheetItem? {
            guard peek() == "@" else { return nil }
            index += 1 // consume '@'

            let nameStart = index
            while index < count && Self.isIdentChar(chars[index]) {
                index += 1
            }
            let atName = String(chars[nameStart..<index]).lowercased()

            switch atName {
            case "charset":
                skipUntilStatementEnd()
                return nil

            case "import":
                let prelude = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                let endedWithBrace = (peek() == "{")
                if endedWithBrace {
                    skipBalancedBlock()
                    diagnostics.append(VSSDiagnostic(message: "@import rule cannot contain a block; skipping."))
                    return nil
                }
                if peek() == ";" {
                    index += 1
                }
                guard parentSelectors == nil else {
                    diagnostics.append(VSSDiagnostic(message: "@import is not allowed inside a style rule; ignoring."))
                    return nil
                }
                guard canAcceptImport else {
                    diagnostics.append(VSSDiagnostic(message: "@import must precede all rules except @charset and empty @layer statements; ignoring."))
                    return nil
                }
                return parseImportPrelude(prelude)

            case "layer":
                let prelude = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                let trimmedPrelude = prelude.trimmingCharacters(in: .whitespacesAndNewlines)

                if peek() == ";" {
                    index += 1
                    guard !trimmedPrelude.isEmpty else {
                        diagnostics.append(VSSDiagnostic(message: "Empty @layer statement missing layer name."))
                        return nil
                    }
                    let names = parseLayerNameList(trimmedPrelude)
                    guard !names.isEmpty else {
                        diagnostics.append(VSSDiagnostic(message: "Invalid layer name list in '@layer \(trimmedPrelude);'."))
                        return nil
                    }
                    return .layerStatement(names)
                }

                if peek() == "{" {
                    canAcceptImport = false
                    if depth >= LocalVSSLimits.maxNestingDepth {
                        diagnostics.append(VSSDiagnostic(message: "Maximum VSS nesting depth (\(LocalVSSLimits.maxNestingDepth)) exceeded in @layer."))
                        skipBalancedBlock()
                        return nil
                    }
                    let target: VSSLayerTarget
                    if trimmedPrelude.isEmpty {
                        target = .anonymous
                    } else if let path = parseSingleLayerName(trimmedPrelude) {
                        target = .named(path)
                    } else {
                        diagnostics.append(VSSDiagnostic(message: "Invalid @layer block name '\(trimmedPrelude)'."))
                        skipBalancedBlock()
                        return nil
                    }
                    index += 1 // consume '{'
                    let bodyItems: [VSSStylesheetItem]
                    if let parentSelectors {
                        bodyItems = parseRuleBody(parentSelectors: parentSelectors, depth: depth + 1)
                    } else {
                        bodyItems = parseStylesheetBody(stopAtClosingBrace: true, allowImport: false, depth: depth + 1)
                    }
                    return .layerBlock(target: target, items: bodyItems)
                }

                diagnostics.append(VSSDiagnostic(message: "Unterminated @layer rule."))
                return nil

            case "media":
                canAcceptImport = false
                let prelude = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                guard peek() == "{" else {
                    if peek() == ";" { index += 1 }
                    diagnostics.append(VSSDiagnostic(message: "@media rule missing block."))
                    return nil
                }
                if depth >= LocalVSSLimits.maxNestingDepth {
                    diagnostics.append(VSSDiagnostic(message: "Maximum VSS nesting depth (\(LocalVSSLimits.maxNestingDepth)) exceeded in @media."))
                    skipBalancedBlock()
                    return nil
                }
                let queryList = MediaQueryParser.parseList(prelude)
                index += 1 // consume '{'
                let bodyItems: [VSSStylesheetItem]
                if let parentSelectors {
                    bodyItems = parseRuleBody(parentSelectors: parentSelectors, depth: depth + 1)
                } else {
                    bodyItems = parseStylesheetBody(stopAtClosingBrace: true, allowImport: false, depth: depth + 1)
                }
                return .mediaBlock(query: queryList, items: bodyItems)

            case "supports":
                canAcceptImport = false
                let prelude = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                guard peek() == "{" else {
                    if peek() == ";" { index += 1 }
                    diagnostics.append(VSSDiagnostic(message: "@supports rule missing block."))
                    return nil
                }
                if depth >= LocalVSSLimits.maxNestingDepth {
                    diagnostics.append(VSSDiagnostic(message: "Maximum VSS nesting depth (\(LocalVSSLimits.maxNestingDepth)) exceeded in @supports."))
                    skipBalancedBlock()
                    return nil
                }
                let condition = SupportsParser.parse(prelude, allowBareQuery: false, depth: 0)
                index += 1 // consume '{'
                let bodyItems: [VSSStylesheetItem]
                if let parentSelectors {
                    bodyItems = parseRuleBody(parentSelectors: parentSelectors, depth: depth + 1)
                } else {
                    bodyItems = parseStylesheetBody(stopAtClosingBrace: true, allowImport: false, depth: depth + 1)
                }
                return .supportsBlock(condition: condition, items: bodyItems)

            case "font-face":
                canAcceptImport = false
                _ = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                guard peek() == "{" else {
                    if peek() == ";" { index += 1 }
                    diagnostics.append(VSSDiagnostic(message: "@font-face rule missing block."))
                    return nil
                }
                let blockContent = readBalancedBlockContent()
                if let payload = parseFontFaceBlock(blockContent) {
                    fontFaces.append(payload)
                    return .fontFace(payload)
                }
                return nil

            default:
                // Unknown @at-rule (§13.4): skip cleanly to matching `;` or `{ ... }`.
                canAcceptImport = false
                _ = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
                if peek() == "{" {
                    skipBalancedBlock()
                } else if peek() == ";" {
                    index += 1
                }
                return nil
            }
        }

        private mutating func parseQualifiedRule(depth: Int) -> [VSSStylesheetItem]? {
            let prelude = readSelectorPrelude()
            guard peek() == "{" else {
                if peek() == ";" {
                    index += 1
                }
                let trimmed = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    diagnostics.append(VSSDiagnostic(message: "Expected '{' after selector prelude '\(trimmed)'."))
                }
                return nil
            }

            if depth >= LocalVSSLimits.maxNestingDepth {
                diagnostics.append(VSSDiagnostic(message: "Maximum VSS nesting depth (\(LocalVSSLimits.maxNestingDepth)) exceeded."))
                skipBalancedBlock()
                return nil
            }

            var selParser = SelectorParser(prelude, allowNesting: false, allowHas: true, depth: 0)
            guard let selectors = selParser.parseComplexSelectorList(forgiving: false), !selectors.isEmpty else {
                let trimmed = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
                diagnostics.append(VSSDiagnostic(message: "Invalid selector list '\(trimmed)'; skipping rule block."))
                skipBalancedBlock()
                return nil
            }

            index += 1 // consume '{'
            return parseRuleBody(parentSelectors: selectors, depth: depth + 1)
        }

        /// Reads a top-level selector prelude up to any unquoted `{` (or top-level `;`/`}`),
        /// ensuring malformed selectors with unclosed `[` or `(` cannot swallow subsequent rules (§13.1).
        private mutating func readSelectorPrelude() -> String {
            let start = index
            var parenDepth = 0
            var bracketDepth = 0
            var activeQuote: Character?

            while index < count {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "{" {
                    break
                }
                if c == "(" { parenDepth += 1; index += 1; continue }
                if c == "[" { bracketDepth += 1; index += 1; continue }
                if c == ")" { if parenDepth > 0 { parenDepth -= 1 }; index += 1; continue }
                if c == "]" { if bracketDepth > 0 { bracketDepth -= 1 }; index += 1; continue }
                if parenDepth == 0 && bracketDepth == 0 && (c == ";" || c == "}") {
                    break
                }
                index += 1
            }

            return String(chars[start..<index])
        }

        /// Parses a style rule body `{ ... }` supporting `--*`, `reset;`, nested at-rules,
        /// CSS Nesting Level 1 (`&` / implicit descendant / leading combinator), and opaque
        /// balanced modifier statements (§6.1, §10).
        private mutating func parseRuleBody(
            parentSelectors: [VSSComplexSelector],
            depth: Int
        ) -> [VSSStylesheetItem] {
            var emitted: [VSSStylesheetItem] = []
            var pendingCustomProps: [VSSCustomPropertyDeclaration] = []
            var pendingStatements: [VSSRuleStatement] = []

            func flushPending() {
                guard !pendingCustomProps.isEmpty || !pendingStatements.isEmpty else { return }
                emitted.append(
                    .styleRule(
                        VSSStyleRule(
                            selectors: parentSelectors,
                            customProperties: pendingCustomProps,
                            statements: pendingStatements
                        )
                    )
                )
                pendingCustomProps.removeAll(keepingCapacity: true)
                pendingStatements.removeAll(keepingCapacity: true)
            }

            var dummyAllowImport = false

            while !isAtEnd {
                skipWhitespace()
                guard let ch = peek() else { break }

                if ch == "}" {
                    index += 1
                    break
                }

                if ch == ";" {
                    index += 1
                    continue
                }

                // 1. Nested at-rule (`@media`, `@supports`, `@layer`, or unknown skipped).
                if ch == "@" {
                    flushPending()
                    if let nestedAt = parseAtRule(
                        inRuleBodyParentSelectors: parentSelectors,
                        canAcceptImport: &dummyAllowImport,
                        depth: depth
                    ) {
                        emitted.append(nestedAt)
                    }
                    continue
                }

                // 2. Custom property declaration (`--<ident> : <balanced-value>`).
                if let customProp = tryParseCustomPropertyDeclaration() {
                    pendingCustomProps.append(customProp)
                    continue
                }

                // 3. Reset directive (`reset;` or `reset}`).
                if tryParseResetDirective() {
                    pendingStatements.append(.reset)
                    continue
                }

                // 4. Scan forward to top-level `;`, `{`, or `}` (§6.1 brace disambiguation).
                let scanResult = scanRuleBodyItem()
                let trimmed = scanResult.text.trimmingCharacters(in: .whitespacesAndNewlines)

                switch scanResult.terminator {
                case .openBrace:
                    // Statement-level `{` unconditionally opens a nested rule (§6.1).
                    flushPending()
                    if depth >= LocalVSSLimits.maxNestingDepth {
                        diagnostics.append(VSSDiagnostic(message: "Maximum VSS nesting depth (\(LocalVSSLimits.maxNestingDepth)) exceeded."))
                        skipBalancedBlock()
                        continue
                    }
                    guard let desugared = parseAndDesugarNestedSelectors(
                        trimmed,
                        parentSelectors: parentSelectors
                    ) else {
                        diagnostics.append(VSSDiagnostic(message: "Invalid nested selector '\(trimmed)'; skipping block."))
                        skipBalancedBlock()
                        continue
                    }
                    index += 1 // consume '{'
                    let nestedItems = parseRuleBody(parentSelectors: desugared, depth: depth + 1)
                    emitted.append(contentsOf: nestedItems)

                case .semicolon:
                    index += 1 // consume ';'
                    if !trimmed.isEmpty {
                        if scanResult.isBalanced {
                            pendingStatements.append(.modifier(trimmed))
                        } else {
                            diagnostics.append(VSSDiagnostic(message: "Unbalanced tokens in modifier statement '\(trimmed)'; skipping."))
                        }
                    }

                case .closeBrace, .eof:
                    if !trimmed.isEmpty {
                        if scanResult.isBalanced {
                            pendingStatements.append(.modifier(trimmed))
                        } else {
                            diagnostics.append(VSSDiagnostic(message: "Unbalanced tokens in modifier statement '\(trimmed)'; skipping."))
                        }
                    }
                    if scanResult.terminator == .closeBrace {
                        index += 1 // consume '}'
                    }
                    flushPending()
                    return emitted
                }
            }

            flushPending()
            return emitted
        }

        mutating func parseInlineDeclarations() -> (
            customProperties: [VSSCustomPropertyDeclaration],
            statements: [VSSRuleStatement],
            diagnostics: [VSSDiagnostic]
        ) {
            var customProps: [VSSCustomPropertyDeclaration] = []
            var statements: [VSSRuleStatement] = []

            while !isAtEnd {
                skipWhitespace()
                guard let ch = peek() else { break }

                if ch == ";" {
                    index += 1
                    continue
                }

                if let customProp = tryParseCustomPropertyDeclaration() {
                    customProps.append(customProp)
                    continue
                }

                if tryParseResetDirective() {
                    statements.append(.reset)
                    continue
                }

                // Inline styles do not allow nested rule blocks; scan balanced statement up to `;` or EOF.
                let start = index
                var parenDepth = 0
                var bracketDepth = 0
                var braceDepth = 0
                var activeQuote: Character?
                var balanced = true

                while index < count {
                    let c = chars[index]
                    if let quote = activeQuote {
                        if c == "\\" && index + 1 < count {
                            index += 2
                            continue
                        }
                        if c == quote {
                            activeQuote = nil
                        }
                        index += 1
                        continue
                    }

                    if c == "\"" || c == "'" {
                        activeQuote = c
                        index += 1
                        continue
                    }
                    if c == "(" { parenDepth += 1; index += 1; continue }
                    if c == "[" { bracketDepth += 1; index += 1; continue }
                    if c == "{" { braceDepth += 1; index += 1; continue }
                    if c == ")" {
                        if parenDepth == 0 { balanced = false } else { parenDepth -= 1 }
                        index += 1
                        continue
                    }
                    if c == "]" {
                        if bracketDepth == 0 { balanced = false } else { bracketDepth -= 1 }
                        index += 1
                        continue
                    }
                    if c == "}" {
                        if braceDepth == 0 { balanced = false } else { braceDepth -= 1 }
                        index += 1
                        continue
                    }
                    if c == ";" && parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                        break
                    }
                    index += 1
                }

                if parenDepth != 0 || bracketDepth != 0 || braceDepth != 0 || activeQuote != nil {
                    balanced = false
                }

                let text = String(chars[start..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
                if peek() == ";" {
                    index += 1
                }
                if !text.isEmpty {
                    if balanced {
                        statements.append(.modifier(text))
                    } else {
                        diagnostics.append(VSSDiagnostic(message: "Unbalanced tokens in inline style statement '\(text)'; skipping."))
                    }
                }
            }

            return (customProps, statements, diagnostics)
        }

        private enum RuleBodyTerminator {
            case semicolon
            case openBrace
            case closeBrace
            case eof
        }

        private struct RuleBodyScanResult {
            let text: String
            let terminator: RuleBodyTerminator
            let isBalanced: Bool
        }

        private mutating func scanRuleBodyItem() -> RuleBodyScanResult {
            let start = index
            var parenDepth = 0
            var bracketDepth = 0
            var innerBraceDepth = 0
            var activeQuote: Character?
            var balanced = true

            while index < count {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }

                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }

                if c == "(" {
                    parenDepth += 1
                    index += 1
                    continue
                }
                if c == "[" {
                    bracketDepth += 1
                    index += 1
                    continue
                }
                if c == ")" {
                    if parenDepth == 0 { balanced = false } else { parenDepth -= 1 }
                    index += 1
                    continue
                }
                if c == "]" {
                    if bracketDepth == 0 { balanced = false } else { bracketDepth -= 1 }
                    index += 1
                    continue
                }

                if parenDepth == 0 && bracketDepth == 0 && innerBraceDepth == 0 {
                    if c == "{" {
                        return RuleBodyScanResult(
                            text: String(chars[start..<index]),
                            terminator: .openBrace,
                            isBalanced: balanced
                        )
                    }
                    if c == ";" {
                        return RuleBodyScanResult(
                            text: String(chars[start..<index]),
                            terminator: .semicolon,
                            isBalanced: balanced
                        )
                    }
                    if c == "}" {
                        return RuleBodyScanResult(
                            text: String(chars[start..<index]),
                            terminator: .closeBrace,
                            isBalanced: balanced
                        )
                    }
                } else {
                    // Inside `(...)` or `[...]`, `{ ... }` is balanced as part of the statement (§6.1).
                    if c == "{" {
                        innerBraceDepth += 1
                        index += 1
                        continue
                    }
                    if c == "}" {
                        if innerBraceDepth > 0 {
                            innerBraceDepth -= 1
                            index += 1
                            continue
                        } else {
                            // Hit enclosing rule's closing brace with unclosed `(` or `[`.
                            balanced = false
                            return RuleBodyScanResult(
                                text: String(chars[start..<index]),
                                terminator: .closeBrace,
                                isBalanced: false
                            )
                        }
                    }
                }

                index += 1
            }

            if parenDepth != 0 || bracketDepth != 0 || innerBraceDepth != 0 || activeQuote != nil {
                balanced = false
            }

            return RuleBodyScanResult(
                text: String(chars[start..<index]),
                terminator: .eof,
                isBalanced: balanced
            )
        }

        private mutating func tryParseCustomPropertyDeclaration() -> VSSCustomPropertyDeclaration? {
            guard index + 2 < count, chars[index] == "-", chars[index + 1] == "-" else {
                return nil
            }
            var j = index + 2
            while j < count && Self.isIdentChar(chars[j]) {
                j += 1
            }
            guard j > index + 2 else { return nil }
            let propName = String(chars[index..<j])
            while j < count && Self.isASCIIWhitespace(chars[j]) {
                j += 1
            }
            guard j < count && chars[j] == ":" else {
                return nil
            }
            // Committed to custom property declaration!
            index = j + 1 // skip ':'
            let valueStart = index
            var parenDepth = 0
            var bracketDepth = 0
            var braceDepth = 0
            var activeQuote: Character?

            while index < count {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "(" { parenDepth += 1; index += 1; continue }
                if c == "[" { bracketDepth += 1; index += 1; continue }
                if c == "{" { braceDepth += 1; index += 1; continue }
                if c == ")" { if parenDepth > 0 { parenDepth -= 1 }; index += 1; continue }
                if c == "]" { if bracketDepth > 0 { bracketDepth -= 1 }; index += 1; continue }
                if c == "}" {
                    if braceDepth > 0 {
                        braceDepth -= 1
                        index += 1
                        continue
                    } else if parenDepth == 0 && bracketDepth == 0 {
                        break
                    }
                }
                if c == ";" && parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                    break
                }
                index += 1
            }

            let rawVal = String(chars[valueStart..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            if peek() == ";" {
                index += 1
            }
            return VSSCustomPropertyDeclaration(name: propName, value: rawVal)
        }

        private mutating func tryParseResetDirective() -> Bool {
            let keyword: [Character] = ["r", "e", "s", "e", "t"]
            guard index + keyword.count <= count else { return false }
            for k in 0..<keyword.count {
                if chars[index + k] != keyword[k] {
                    return false
                }
            }
            var j = index + keyword.count
            while j < count && Self.isASCIIWhitespace(chars[j]) {
                j += 1
            }
            if j == count || chars[j] == ";" || chars[j] == "}" {
                index = j
                if peek() == ";" {
                    index += 1
                }
                return true
            }
            return false
        }

        private mutating func readBalancedUntil(stopOnSemicolon: Bool, stopOnOpenBrace: Bool) -> String {
            let start = index
            var parenDepth = 0
            var bracketDepth = 0
            var activeQuote: Character?

            while index < count {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "(" { parenDepth += 1; index += 1; continue }
                if c == "[" { bracketDepth += 1; index += 1; continue }
                if c == ")" { if parenDepth > 0 { parenDepth -= 1 }; index += 1; continue }
                if c == "]" { if bracketDepth > 0 { bracketDepth -= 1 }; index += 1; continue }

                if parenDepth == 0 && bracketDepth == 0 {
                    if stopOnSemicolon && c == ";" { break }
                    if stopOnOpenBrace && c == "{" { break }
                    if c == "}" { break }
                }
                index += 1
            }

            return String(chars[start..<index])
        }

        private mutating func skipUntilStatementEnd() {
            _ = readBalancedUntil(stopOnSemicolon: true, stopOnOpenBrace: true)
            if peek() == "{" {
                skipBalancedBlock()
            } else if peek() == ";" {
                index += 1
            }
        }

        /// Iteratively skips a `{ ... }` block without recursion (safe for arbitrary nesting).
        private mutating func skipBalancedBlock() {
            guard peek() == "{" else { return }
            index += 1
            var braceDepth = 1
            var activeQuote: Character?

            while index < count && braceDepth > 0 {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "{" { braceDepth += 1 }
                else if c == "}" { braceDepth -= 1 }
                index += 1
            }
        }

        /// Reads the contents inside `{ ... }` iteratively and advances past the closing `}`.
        private mutating func readBalancedBlockContent() -> String {
            guard peek() == "{" else { return "" }
            index += 1
            let start = index
            var braceDepth = 1
            var activeQuote: Character?

            while index < count && braceDepth > 0 {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote {
                        activeQuote = nil
                    }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "{" { braceDepth += 1 }
                else if c == "}" {
                    braceDepth -= 1
                    if braceDepth == 0 {
                        let content = String(chars[start..<index])
                        index += 1 // consume closing '}'
                        return content
                    }
                }
                index += 1
            }

            return String(chars[start..<index])
        }

        // MARK: - @import Parsing (§9.5)

        private mutating func parseImportPrelude(_ rawPrelude: String) -> VSSStylesheetItem? {
            var p = MiniScanner(rawPrelude)
            p.skipWhitespace()

            guard let rawURL = p.readStringOrURLFunction() else {
                diagnostics.append(VSSDiagnostic(message: "Invalid @import URL in '\(rawPrelude.trimmingCharacters(in: .whitespacesAndNewlines))'."))
                return nil
            }

            let resolvedURL = LocalVSSParser.resolveAndSanitizeURL(rawURL, baseURL: baseURL, allowDataScheme: false)
            if resolvedURL == nil {
                diagnostics.append(VSSDiagnostic(message: "Rejected unsafe or invalid @import URL '\(rawURL)'."))
                return nil
            }

            var layerTarget: VSSLayerTarget?
            var supportsCond: VSSSupportsCondition?
            var mediaQuery: VSSMediaQueryList?

            p.skipWhitespace()
            if p.consumeKeywordCaseInsensitive("layer") {
                if p.peek() == "(" {
                    guard let inner = p.readParenthesizedContent() else {
                        diagnostics.append(VSSDiagnostic(message: "Malformed layer(...) clause in @import."))
                        return nil
                    }
                    let trimmedLayer = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let path = parseSingleLayerName(trimmedLayer) else {
                        diagnostics.append(VSSDiagnostic(message: "Invalid layer name '\(trimmedLayer)' in @import."))
                        return nil
                    }
                    layerTarget = .named(path)
                } else if p.isAtEnd || Scanner.isASCIIWhitespace(p.peek() ?? " ") {
                    layerTarget = .anonymous
                } else {
                    diagnostics.append(VSSDiagnostic(message: "Invalid layer clause in @import."))
                    return nil
                }
            }

            p.skipWhitespace()
            if p.peekKeywordCaseInsensitive("supports") {
                _ = p.consumeKeywordCaseInsensitive("supports")
                guard p.peek() == "(", let inner = p.readParenthesizedContent() else {
                    diagnostics.append(VSSDiagnostic(message: "Malformed supports(...) clause in @import."))
                    return nil
                }
                supportsCond = SupportsParser.parse(inner, allowBareQuery: true, depth: 0)
            }

            p.skipWhitespace()
            let remaining = p.remainingString().trimmingCharacters(in: .whitespacesAndNewlines)
            if !remaining.isEmpty {
                mediaQuery = MediaQueryParser.parseList(remaining)
            }

            return .importRule(
                VSSImportRule(
                    rawURL: rawURL,
                    resolvedURL: resolvedURL,
                    layer: layerTarget,
                    supportsCondition: supportsCond,
                    mediaQuery: mediaQuery
                )
            )
        }

        // MARK: - @layer Name Parsing (§9.1)

        private func parseLayerNameList(_ raw: String) -> [[String]] {
            var result: [[String]] = []
            for part in raw.split(separator: ",", omittingEmptySubsequences: false) {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let path = parseSingleLayerName(trimmed) else {
                    return []
                }
                result.append(path)
            }
            return result
        }

        private func parseSingleLayerName(_ raw: String) -> [String]? {
            guard !raw.isEmpty else { return nil }
            let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
            var result: [String] = []
            for part in parts {
                guard !part.isEmpty else { return nil }
                let str = String(part)
                var first = true
                for ch in str {
                    if first {
                        guard Self.isIdentStart(ch) || ch == "-" else { return nil }
                        first = false
                    } else {
                        guard Self.isIdentChar(ch) else { return nil }
                    }
                }
                result.append(str)
            }
            return result.isEmpty ? nil : result
        }

        // MARK: - @font-face Parsing (§9.4)

        private mutating func parseFontFaceBlock(_ content: String) -> FyreFontFacePayload? {
            var descriptors: [String: String] = [:]
            for rawDecl in splitTopLevel(content, separator: ";") {
                let trimmed = rawDecl.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, let colonIdx = trimmed.firstIndex(of: ":") else {
                    continue
                }
                let name = trimmed[..<colonIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let value = trimmed[trimmed.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty && !value.isEmpty {
                    descriptors[name] = value
                }
            }

            guard let rawFamily = descriptors["font-family"] else {
                diagnostics.append(VSSDiagnostic(message: "@font-face missing required 'font-family' descriptor."))
                return nil
            }
            let family = unquoteCSSString(rawFamily).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !family.isEmpty else {
                diagnostics.append(VSSDiagnostic(message: "@font-face has empty 'font-family' descriptor."))
                return nil
            }

            guard let rawSrc = descriptors["src"] else {
                diagnostics.append(VSSDiagnostic(message: "@font-face '\(family)' missing required 'src' descriptor."))
                return nil
            }

            guard let chosenSource = selectBestFontSource(from: rawSrc) else {
                diagnostics.append(VSSDiagnostic(message: "@font-face '\(family)' had no valid or safe 'src' URL."))
                return nil
            }

            let weight = parseFontWeight(descriptors["font-weight"]) ?? .regular
            let style = parseFontStyle(descriptors["font-style"]) ?? .normal
            let display = descriptors["font-display"].flatMap(FyreFontDisplay.init(cssValue:)) ?? .swap

            let descriptor = FyreFontFaceDescriptor(
                family: family,
                sourceURL: chosenSource.url,
                weight: weight,
                style: style,
                display: display
            )
            return FyreFontFacePayload(
                descriptor: descriptor,
                data: nil,
                fileExtension: chosenSource.fileExtension
            )
        }

        private struct ParsedFontSource {
            let url: URL
            let fileExtension: String?
            let isPreferredNativeSFNT: Bool
        }

        private mutating func selectBestFontSource(from rawSrc: String) -> ParsedFontSource? {
            let entries = splitTopLevel(rawSrc, separator: ",")
            var bestNative: ParsedFontSource?
            var bestFallback: ParsedFontSource?

            for entry in entries {
                var mini = MiniScanner(entry)
                mini.skipWhitespace()
                guard let rawURL = mini.readURLFunction() else {
                    // Could be `local(...)` — skip cleanly.
                    continue
                }
                guard let resolved = LocalVSSParser.resolveAndSanitizeURL(
                    rawURL,
                    baseURL: baseURL,
                    allowDataScheme: true
                ) else {
                    diagnostics.append(VSSDiagnostic(message: "Rejected unsafe @font-face src URL '\(rawURL)'."))
                    continue
                }

                var formatHint: String?
                mini.skipWhitespace()
                if mini.consumeKeywordCaseInsensitive("format"), mini.peek() == "(" {
                    if let inner = mini.readParenthesizedContent() {
                        formatHint = unquoteCSSString(inner).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    }
                }

                let urlExt = resolved.pathExtension.lowercased()
                let ext: String?
                if !urlExt.isEmpty {
                    ext = urlExt
                } else {
                    switch formatHint {
                    case "truetype", "truetype-variations": ext = "ttf"
                    case "opentype", "opentype-variations": ext = "otf"
                    case "collection": ext = "ttc"
                    case "woff2": ext = "woff2"
                    case "woff": ext = "woff"
                    default: ext = nil
                    }
                }

                let isNative: Bool = {
                    if let formatHint {
                        if formatHint == "truetype" || formatHint == "opentype" || formatHint == "collection"
                            || formatHint == "truetype-variations" || formatHint == "opentype-variations"
                        {
                            return true
                        }
                        if formatHint == "woff2" || formatHint == "woff" {
                            return false
                        }
                    }
                    return ext == "ttf" || ext == "otf" || ext == "ttc"
                }()

                let candidate = ParsedFontSource(
                    url: resolved,
                    fileExtension: ext,
                    isPreferredNativeSFNT: isNative
                )
                if isNative {
                    if bestNative == nil {
                        bestNative = candidate
                    }
                } else if bestFallback == nil {
                    bestFallback = candidate
                }
            }

            return bestNative ?? bestFallback
        }

        private func parseFontWeight(_ raw: String?) -> FyreFontWeight? {
            guard let raw else { return nil }
            let tokens = raw.split(whereSeparator: { $0.isWhitespace })
            if tokens.count == 1 {
                return FyreFontWeight(cssValue: String(tokens[0]))
            }
            if tokens.count == 2,
               let first = FyreFontWeight(cssValue: String(tokens[0])),
               let second = FyreFontWeight(cssValue: String(tokens[1]))
            {
                let lo = min(first, second)
                let hi = max(first, second)
                if lo <= .regular && .regular <= hi {
                    return .regular
                }
                return lo
            }
            return nil
        }

        private func parseFontStyle(_ raw: String?) -> FyreFontStyle? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed == "oblique" || trimmed.hasPrefix("oblique ") {
                return .oblique
            }
            return FyreFontStyle(cssValue: trimmed)
        }

        // MARK: - CSS Nesting Level 1 Desugaring (§10)

        private func parseAndDesugarNestedSelectors(
            _ raw: String,
            parentSelectors: [VSSComplexSelector]
        ) -> [VSSComplexSelector]? {
            var parser = SelectorParser(raw, allowNesting: true, allowHas: true, depth: 0)
            guard let parsed = parser.parseNestedSelectorList(), !parsed.isEmpty else {
                return nil
            }

            var output: [VSSComplexSelector] = []
            output.reserveCapacity(parsed.count)

            for item in parsed {
                if let leadingCombinator = item.leadingCombinator {
                    let parentCompound = VSSCompoundSelector(
                        simples: [.pseudoClass(.isSelectors(parentSelectors))]
                    )
                    let replaced = replaceNestingParent(in: item.selector, with: parentSelectors)
                    var tail: [VSSComplexSelectorSegment] = [
                        VSSComplexSelectorSegment(combinator: leadingCombinator, compound: replaced.head),
                    ]
                    tail.append(contentsOf: replaced.tail)
                    output.append(VSSComplexSelector(head: parentCompound, tail: tail))
                } else if containsNestingParent(in: item.selector) {
                    output.append(replaceNestingParent(in: item.selector, with: parentSelectors))
                } else {
                    let parentCompound = VSSCompoundSelector(
                        simples: [.pseudoClass(.isSelectors(parentSelectors))]
                    )
                    var tail: [VSSComplexSelectorSegment] = [
                        VSSComplexSelectorSegment(combinator: .descendant, compound: item.selector.head),
                    ]
                    tail.append(contentsOf: item.selector.tail)
                    output.append(VSSComplexSelector(head: parentCompound, tail: tail))
                }
            }

            return output
        }

        private func containsNestingParent(in selector: VSSComplexSelector) -> Bool {
            if containsNestingParent(in: selector.head) { return true }
            for seg in selector.tail where containsNestingParent(in: seg.compound) {
                return true
            }
            return false
        }

        private func containsNestingParent(in compound: VSSCompoundSelector) -> Bool {
            for simple in compound.simples {
                switch simple {
                case .nestingParent:
                    return true
                case let .pseudoClass(pc):
                    switch pc {
                    case let .isSelectors(list), let .whereSelectors(list), let .notSelectors(list):
                        if list.contains(where: { containsNestingParent(in: $0) }) { return true }
                    case let .hasSelectors(list):
                        if list.contains(where: { containsNestingParent(in: $0.selector) }) { return true }
                    default:
                        break
                    }
                default:
                    break
                }
            }
            return false
        }

        private func replaceNestingParent(
            in selector: VSSComplexSelector,
            with parentSelectors: [VSSComplexSelector]
        ) -> VSSComplexSelector {
            let newHead = replaceNestingParent(in: selector.head, with: parentSelectors)
            let newTail = selector.tail.map { seg in
                VSSComplexSelectorSegment(
                    combinator: seg.combinator,
                    compound: replaceNestingParent(in: seg.compound, with: parentSelectors)
                )
            }
            return VSSComplexSelector(head: newHead, tail: newTail)
        }

        private func replaceNestingParent(
            in compound: VSSCompoundSelector,
            with parentSelectors: [VSSComplexSelector]
        ) -> VSSCompoundSelector {
            let newSimples: [VSSSimpleSelector] = compound.simples.map { simple in
                switch simple {
                case .nestingParent:
                    return .pseudoClass(.isSelectors(parentSelectors))
                case let .pseudoClass(pc):
                    switch pc {
                    case let .isSelectors(list):
                        return .pseudoClass(.isSelectors(list.map { replaceNestingParent(in: $0, with: parentSelectors) }))
                    case let .whereSelectors(list):
                        return .pseudoClass(.whereSelectors(list.map { replaceNestingParent(in: $0, with: parentSelectors) }))
                    case let .notSelectors(list):
                        return .pseudoClass(.notSelectors(list.map { replaceNestingParent(in: $0, with: parentSelectors) }))
                    case let .hasSelectors(list):
                        return .pseudoClass(
                            .hasSelectors(
                                list.map {
                                    VSSRelativeSelector(
                                        leadingCombinator: $0.leadingCombinator,
                                        selector: replaceNestingParent(in: $0.selector, with: parentSelectors)
                                    )
                                }
                            )
                        )
                    default:
                        return simple
                    }
                default:
                    return simple
                }
            }
            return VSSCompoundSelector(simples: newSimples, pseudoElement: compound.pseudoElement)
        }
    }

    // MARK: - Shared String / Token Utilities

    private static func splitTopLevel(_ input: String, separator: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var activeQuote: Character?
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if let quote = activeQuote {
                current.append(ch)
                if ch == "\\" && i + 1 < chars.count {
                    i += 1
                    current.append(chars[i])
                } else if ch == quote {
                    activeQuote = nil
                }
                i += 1
                continue
            }

            if ch == "\"" || ch == "'" {
                activeQuote = ch
                current.append(ch)
                i += 1
                continue
            }
            if ch == "(" { parenDepth += 1 }
            else if ch == ")" && parenDepth > 0 { parenDepth -= 1 }
            else if ch == "[" { bracketDepth += 1 }
            else if ch == "]" && bracketDepth > 0 { bracketDepth -= 1 }
            else if ch == "{" { braceDepth += 1 }
            else if ch == "}" && braceDepth > 0 { braceDepth -= 1 }

            if ch == separator && parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current)
        return result
    }

    private static func unquoteCSSString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let first = trimmed.first,
              let last = trimmed.last,
              (first == "\"" || first == "'"),
              first == last
        else {
            return trimmed
        }
        let inner = Array(trimmed.dropFirst().dropLast())
        var out = ""
        out.reserveCapacity(inner.count)
        var i = 0
        while i < inner.count {
            if inner[i] == "\\" && i + 1 < inner.count {
                i += 1
                out.append(inner[i])
            } else {
                out.append(inner[i])
            }
            i += 1
        }
        return out
    }

    private struct MiniScanner {
        let chars: [Character]
        let count: Int
        var index: Int = 0

        init(_ source: String) {
            self.chars = Array(source)
            self.count = chars.count
        }

        var isAtEnd: Bool { index >= count }

        func peek(_ offset: Int = 0) -> Character? {
            let pos = index + offset
            guard pos >= 0 && pos < count else { return nil }
            return chars[pos]
        }

        mutating func skipWhitespace() {
            while index < count && Scanner.isASCIIWhitespace(chars[index]) {
                index += 1
            }
        }

        func remainingString() -> String {
            guard index < count else { return "" }
            return String(chars[index..<count])
        }

        func peekKeywordCaseInsensitive(_ keyword: String) -> Bool {
            let keyChars = Array(keyword.lowercased())
            guard index + keyChars.count <= count else { return false }
            for k in 0..<keyChars.count {
                if chars[index + k].lowercased() != String(keyChars[k]) {
                    return false
                }
            }
            let after = index + keyChars.count
            if after < count && Scanner.isIdentChar(chars[after]) {
                return false
            }
            return true
        }

        mutating func consumeKeywordCaseInsensitive(_ keyword: String) -> Bool {
            guard peekKeywordCaseInsensitive(keyword) else { return false }
            index += keyword.count
            return true
        }

        mutating func readQuotedString() -> String? {
            guard let quote = peek(), quote == "\"" || quote == "'" else { return nil }
            index += 1
            var out = ""
            while index < count {
                let c = chars[index]
                if c == "\\" && index + 1 < count {
                    index += 1
                    out.append(chars[index])
                    index += 1
                    continue
                }
                if c == quote {
                    index += 1
                    return out
                }
                out.append(c)
                index += 1
            }
            return nil
        }

        mutating func readParenthesizedContent() -> String? {
            guard peek() == "(" else { return nil }
            index += 1
            let start = index
            var depth = 1
            var activeQuote: Character?

            while index < count && depth > 0 {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote { activeQuote = nil }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "(" { depth += 1 }
                else if c == ")" {
                    depth -= 1
                    if depth == 0 {
                        let content = String(chars[start..<index])
                        index += 1
                        return content
                    }
                }
                index += 1
            }
            return nil
        }

        mutating func readURLFunction() -> String? {
            let saved = index
            guard consumeKeywordCaseInsensitive("url"), peek() == "(" else {
                index = saved
                return nil
            }
            guard let inner = readParenthesizedContent() else {
                index = saved
                return nil
            }
            let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                index = saved
                return nil
            }
            if trimmed.first == "\"" || trimmed.first == "'" {
                var innerScan = MiniScanner(trimmed)
                guard let unquoted = innerScan.readQuotedString() else {
                    index = saved
                    return nil
                }
                innerScan.skipWhitespace()
                guard innerScan.isAtEnd else {
                    index = saved
                    return nil
                }
                return unquoted
            }
            // Unquoted URL must not contain whitespace or quotes.
            for ch in trimmed {
                if Scanner.isASCIIWhitespace(ch) || ch == "\"" || ch == "'" || ch == "(" || ch == ")" {
                    index = saved
                    return nil
                }
            }
            return trimmed
        }

        mutating func readStringOrURLFunction() -> String? {
            if let quoted = readQuotedString() {
                return quoted
            }
            return readURLFunction()
        }
    }

    // MARK: - Selector Parser (§5)

    private struct ParsedNestedSelector {
        let leadingCombinator: VSSCombinator?
        let selector: VSSComplexSelector
    }

    private struct SelectorParser {
        let chars: [Character]
        let count: Int
        var index: Int = 0
        let allowNesting: Bool
        let allowHas: Bool
        let depth: Int

        init(_ source: String, allowNesting: Bool, allowHas: Bool, depth: Int) {
            self.chars = Array(source)
            self.count = chars.count
            self.allowNesting = allowNesting
            self.allowHas = allowHas
            self.depth = depth
        }

        var isAtEnd: Bool { index >= count }

        func peek(_ offset: Int = 0) -> Character? {
            let pos = index + offset
            guard pos >= 0 && pos < count else { return nil }
            return chars[pos]
        }

        @discardableResult
        mutating func skipWhitespace() -> Bool {
            let start = index
            while index < count && Scanner.isASCIIWhitespace(chars[index]) {
                index += 1
            }
            return index > start
        }

        mutating func parseComplexSelectorList(forgiving: Bool) -> [VSSComplexSelector]? {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return nil }
            let rawItems = LocalVSSParser.splitTopLevel(String(chars), separator: ",")
            var selectors: [VSSComplexSelector] = []

            for raw in rawItems {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    if forgiving { continue }
                    return nil
                }
                var sub = SelectorParser(trimmed, allowNesting: allowNesting, allowHas: allowHas, depth: depth)
                if let parsed = sub.parseSingleComplexSelector(), sub.isAtEnd {
                    selectors.append(parsed)
                } else if !forgiving {
                    return nil
                }
            }

            if !forgiving && selectors.isEmpty {
                return nil
            }
            return selectors
        }

        mutating func parseNestedSelectorList() -> [ParsedNestedSelector]? {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return nil }
            let rawItems = LocalVSSParser.splitTopLevel(String(chars), separator: ",")
            var results: [ParsedNestedSelector] = []

            for raw in rawItems {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                var sub = SelectorParser(trimmed, allowNesting: true, allowHas: allowHas, depth: depth)
                sub.skipWhitespace()
                let leading: VSSCombinator?
                if let c = sub.peek(), c == ">" || c == "+" || c == "~" {
                    sub.index += 1
                    _ = sub.skipWhitespace()
                    switch c {
                    case ">": leading = .child
                    case "+": leading = .nextSibling
                    default: leading = .subsequentSibling
                    }
                } else {
                    leading = nil
                }
                guard let complex = sub.parseSingleComplexSelector(), sub.isAtEnd else {
                    return nil
                }
                results.append(ParsedNestedSelector(leadingCombinator: leading, selector: complex))
            }

            return results.isEmpty ? nil : results
        }

        mutating func parseRelativeSelectorList() -> [VSSRelativeSelector]? {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return nil }
            let rawItems = LocalVSSParser.splitTopLevel(String(chars), separator: ",")
            var results: [VSSRelativeSelector] = []

            for raw in rawItems {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                var sub = SelectorParser(trimmed, allowNesting: allowNesting, allowHas: false, depth: depth)
                sub.skipWhitespace()
                let leading: VSSCombinator
                if let c = sub.peek(), c == ">" || c == "+" || c == "~" {
                    sub.index += 1
                    _ = sub.skipWhitespace()
                    switch c {
                    case ">": leading = .child
                    case "+": leading = .nextSibling
                    default: leading = .subsequentSibling
                    }
                } else {
                    leading = .descendant
                }
                guard let complex = sub.parseSingleComplexSelector(), sub.isAtEnd else {
                    return nil
                }
                results.append(VSSRelativeSelector(leadingCombinator: leading, selector: complex))
            }

            return results.isEmpty ? nil : results
        }

        private mutating func parseSingleComplexSelector() -> VSSComplexSelector? {
            _ = skipWhitespace()
            guard let head = parseCompoundSelector() else {
                return nil
            }

            var tail: [VSSComplexSelectorSegment] = []

            while !isAtEnd {
                let hadWS = skipWhitespace()
                guard let next = peek() else { break }

                let combinator: VSSCombinator
                if next == ">" {
                    index += 1
                    _ = skipWhitespace()
                    combinator = .child
                } else if next == "+" {
                    index += 1
                    _ = skipWhitespace()
                    combinator = .nextSibling
                } else if next == "~" {
                    index += 1
                    _ = skipWhitespace()
                    combinator = .subsequentSibling
                } else if hadWS {
                    combinator = .descendant
                } else {
                    // Unexpected trailing token without combinator.
                    return nil
                }

                // Pseudo-elements are only allowed on the rightmost compound selector.
                if (tail.last?.compound ?? head).pseudoElement != nil {
                    return nil
                }

                guard let compound = parseCompoundSelector() else {
                    return nil
                }
                tail.append(VSSComplexSelectorSegment(combinator: combinator, compound: compound))
            }

            return VSSComplexSelector(head: head, tail: tail)
        }

        private mutating func parseCompoundSelector() -> VSSCompoundSelector? {
            var simples: [VSSSimpleSelector] = []
            var pseudoElement: VSSPseudoElement?

            // Optional leading type, universal, or `&` selector.
            if let ch = peek() {
                if ch == "*" {
                    index += 1
                    simples.append(.universal)
                } else if ch == "&" && allowNesting {
                    index += 1
                    simples.append(.nestingParent)
                } else if Self.canStartTypeSelector(chars, at: index) {
                    guard let tag = readCSSIdentifier() else { return nil }
                    simples.append(.type(tag))
                }
            }

            // Subsequent simple selectors in this compound (no whitespace allowed between them).
            while let ch = peek() {
                if ch == "." {
                    index += 1
                    guard let className = readCSSIdentifier() else { return nil }
                    simples.append(.className(className))
                } else if ch == "#" {
                    index += 1
                    guard let idName = readCSSIdentifier() else { return nil }
                    simples.append(.id(idName))
                } else if ch == "[" {
                    guard let attr = parseAttributeSelector() else { return nil }
                    simples.append(attr)
                } else if ch == "&" && allowNesting {
                    index += 1
                    simples.append(.nestingParent)
                } else if ch == ":" {
                    if peek(1) == ":" {
                        // Pseudo-element (`::slot(name)`), only once at end of compound.
                        guard pseudoElement == nil else { return nil }
                        index += 2
                        guard let pe = parsePseudoElement() else { return nil }
                        pseudoElement = pe
                        break
                    } else {
                        index += 1
                        guard let pc = parsePseudoClass() else { return nil }
                        simples.append(.pseudoClass(pc))
                    }
                } else {
                    break
                }
            }

            guard !simples.isEmpty || pseudoElement != nil else {
                return nil
            }
            return VSSCompoundSelector(simples: simples, pseudoElement: pseudoElement)
        }

        private static func canStartTypeSelector(_ chars: [Character], at index: Int) -> Bool {
            guard index < chars.count else { return false }
            let ch = chars[index]
            if ch == "\\" { return true }
            if Scanner.isIdentStart(ch) { return true }
            if ch == "-" && index + 1 < chars.count {
                let next = chars[index + 1]
                return Scanner.isIdentStart(next) || next == "-" || next == "\\"
            }
            return false
        }

        private mutating func readCSSIdentifier() -> String? {
            guard index < count else { return nil }
            var out = ""

            if chars[index] == "-" {
                out.append("-")
                index += 1
                guard index < count else { return nil }
                if chars[index] == "-" {
                    out.append("-")
                    index += 1
                } else if chars[index] == "\\" {
                    guard let escaped = readCSSEscape() else { return nil }
                    out.append(escaped)
                } else if Scanner.isIdentStart(chars[index]) {
                    out.append(chars[index])
                    index += 1
                } else {
                    return nil
                }
            } else if chars[index] == "\\" {
                guard let escaped = readCSSEscape() else { return nil }
                out.append(escaped)
            } else if Scanner.isIdentStart(chars[index]) {
                out.append(chars[index])
                index += 1
            } else {
                return nil
            }

            while index < count {
                let c = chars[index]
                if c == "\\" {
                    guard let escaped = readCSSEscape() else { return nil }
                    out.append(escaped)
                } else if Scanner.isIdentChar(c) {
                    out.append(c)
                    index += 1
                } else {
                    break
                }
            }

            return out.isEmpty ? nil : out
        }

        private mutating func readCSSEscape() -> String? {
            guard peek() == "\\" else { return nil }
            index += 1
            guard index < count else { return nil }
            let first = chars[index]
            if Self.isHexDigit(first) {
                var hex = ""
                var hexCount = 0
                while index < count && hexCount < 6 && Self.isHexDigit(chars[index]) {
                    hex.append(chars[index])
                    index += 1
                    hexCount += 1
                }
                // Consume optional single trailing whitespace after hex escape per CSS Syntax 3.
                if index < count && Scanner.isASCIIWhitespace(chars[index]) {
                    index += 1
                }
                guard let value = UInt32(hex, radix: 16), let scalar = UnicodeScalar(value) else {
                    return "\u{FFFD}"
                }
                return String(scalar)
            }
            index += 1
            return String(first)
        }

        private static func isHexDigit(_ ch: Character) -> Bool {
            guard let ascii = ch.asciiValue else { return false }
            return (ascii >= 0x30 && ascii <= 0x39)
                || (ascii >= 0x41 && ascii <= 0x46)
                || (ascii >= 0x61 && ascii <= 0x66)
        }

        private mutating func parseAttributeSelector() -> VSSSimpleSelector? {
            guard peek() == "[" else { return nil }
            index += 1
            _ = skipWhitespace()

            guard let attrName = readCSSIdentifier() else { return nil }
            _ = skipWhitespace()

            if peek() == "]" {
                index += 1
                return .attribute(name: attrName, op: .exists, value: nil, caseSensitivity: .sensitive)
            }

            let op: VSSAttributeOperator
            guard let c = peek() else { return nil }
            if c == "=" {
                index += 1
                op = .equals
            } else if peek(1) == "=" {
                switch c {
                case "~": op = .includes
                case "|": op = .dashMatch
                case "^": op = .prefix
                case "$": op = .suffix
                case "*": op = .substring
                default: return nil
                }
                index += 2
            } else {
                return nil
            }

            _ = skipWhitespace()

            let value: String
            if let q = peek(), q == "\"" || q == "'" {
                guard let quoted = readQuotedString() else { return nil }
                value = quoted
            } else {
                guard let ident = readCSSIdentifier() else { return nil }
                value = ident
            }

            _ = skipWhitespace()

            var sensitivity: VSSAttributeCaseSensitivity = .sensitive
            if let flag = peek(), flag == "i" || flag == "I" || flag == "s" || flag == "S" {
                index += 1
                sensitivity = (flag == "i" || flag == "I") ? .insensitive : .sensitive
                _ = skipWhitespace()
            }

            guard peek() == "]" else { return nil }
            index += 1
            return .attribute(name: attrName, op: op, value: value, caseSensitivity: sensitivity)
        }

        private mutating func readQuotedString() -> String? {
            guard let quote = peek(), quote == "\"" || quote == "'" else { return nil }
            index += 1
            var out = ""
            while index < count {
                let c = chars[index]
                if c == "\\" {
                    guard let escaped = readCSSEscape() else { return nil }
                    out.append(escaped)
                    continue
                }
                if c == quote {
                    index += 1
                    return out
                }
                out.append(c)
                index += 1
            }
            return nil
        }

        private mutating func readBalancedParenArgument() -> String? {
            guard peek() == "(" else { return nil }
            index += 1
            let start = index
            var parenDepth = 1
            var activeQuote: Character?

            while index < count && parenDepth > 0 {
                let c = chars[index]
                if let quote = activeQuote {
                    if c == "\\" && index + 1 < count {
                        index += 2
                        continue
                    }
                    if c == quote { activeQuote = nil }
                    index += 1
                    continue
                }
                if c == "\"" || c == "'" {
                    activeQuote = c
                    index += 1
                    continue
                }
                if c == "(" { parenDepth += 1 }
                else if c == ")" {
                    parenDepth -= 1
                    if parenDepth == 0 {
                        let content = String(chars[start..<index])
                        index += 1
                        return content
                    }
                }
                index += 1
            }
            return nil
        }

        private mutating func parsePseudoElement() -> VSSPseudoElement? {
            guard let rawName = readCSSIdentifier() else { return nil }
            let name = rawName.lowercased()
            guard name == "slot", peek() == "(", let arg = readBalancedParenArgument() else {
                return nil
            }
            let trimmed = arg.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            var slotScan = SelectorParser(trimmed, allowNesting: false, allowHas: false, depth: depth + 1)
            guard let slotName = slotScan.readCSSIdentifier(), slotScan.isAtEnd else {
                return nil
            }
            return .slot(slotName)
        }

        private mutating func parsePseudoClass() -> VSSPseudoClass? {
            guard let rawName = readCSSIdentifier() else { return nil }
            let name = rawName.lowercased()

            if peek() == "(" {
                guard let arg = readBalancedParenArgument() else { return nil }
                guard depth < LocalVSSLimits.maxNestingDepth else { return nil }

                switch name {
                case "is":
                    var inner = SelectorParser(arg, allowNesting: allowNesting, allowHas: allowHas, depth: depth + 1)
                    guard let list = inner.parseComplexSelectorList(forgiving: true) else { return nil }
                    return .isSelectors(list)

                case "where":
                    var inner = SelectorParser(arg, allowNesting: allowNesting, allowHas: allowHas, depth: depth + 1)
                    guard let list = inner.parseComplexSelectorList(forgiving: true) else { return nil }
                    return .whereSelectors(list)

                case "not":
                    var inner = SelectorParser(arg, allowNesting: allowNesting, allowHas: allowHas, depth: depth + 1)
                    guard let list = inner.parseComplexSelectorList(forgiving: false), !list.isEmpty else {
                        return nil
                    }
                    return .notSelectors(list)

                case "has":
                    guard allowHas else { return nil }
                    var inner = SelectorParser(arg, allowNesting: allowNesting, allowHas: false, depth: depth + 1)
                    guard let list = inner.parseRelativeSelectorList(), !list.isEmpty else {
                        return nil
                    }
                    return .hasSelectors(list)

                case "nth-child":
                    guard let expr = parseNthExpression(arg) else { return nil }
                    return .nthChild(expr)

                case "nth-last-child":
                    guard let expr = parseNthExpression(arg) else { return nil }
                    return .nthLastChild(expr)

                default:
                    return nil
                }
            }

            switch name {
            case "root": return .root
            case "first-child": return .firstChild
            case "last-child": return .lastChild
            case "only-child": return .onlyChild
            case "empty": return .empty
            case "hover": return .hover
            case "active": return .active
            case "focus": return .focus
            case "focus-visible": return .focusVisible
            case "focus-within": return .focusWithin
            case "disabled": return .disabled
            case "enabled": return .enabled
            case "checked": return .checked
            case "invalid": return .invalid
            case "placeholder-shown": return .placeholderShown
            default: return nil
            }
        }

        private func parseNthExpression(_ raw: String) -> VSSNthExpression? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }

            // Optional CSS Selectors 4 `of <selector-list>` clause.
            let anbPart: String
            let ofSelectors: [VSSComplexSelector]?
            if let ofRange = findTopLevelOfClause(in: trimmed) {
                anbPart = String(trimmed[..<ofRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let selPart = String(trimmed[ofRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                var sub = SelectorParser(selPart, allowNesting: allowNesting, allowHas: allowHas, depth: depth + 1)
                guard let parsedOf = sub.parseComplexSelectorList(forgiving: false), !parsedOf.isEmpty else {
                    return nil
                }
                ofSelectors = parsedOf
            } else {
                anbPart = trimmed
                ofSelectors = nil
            }

            let lowered = anbPart.lowercased()
            if lowered == "odd" {
                return VSSNthExpression(a: 2, b: 1, ofSelectors: ofSelectors)
            }
            if lowered == "even" {
                return VSSNthExpression(a: 2, b: 0, ofSelectors: ofSelectors)
            }

            // Pure integer `B`.
            if !lowered.contains("n") {
                guard let b = parseStrictSignedInt(lowered) else { return nil }
                return VSSNthExpression(a: 0, b: b, ofSelectors: ofSelectors)
            }

            // `An`, `An+B`, `An-B`, `An + B`, `An - B`
            guard let nIdx = lowered.firstIndex(of: "n") else { return nil }
            let aRaw = String(lowered[..<nIdx])
            let afterN = String(lowered[lowered.index(after: nIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)

            let a: Int
            if aRaw.isEmpty || aRaw == "+" {
                a = 1
            } else if aRaw == "-" {
                a = -1
            } else if let parsedA = parseStrictSignedInt(aRaw) {
                a = parsedA
            } else {
                return nil
            }

            if afterN.isEmpty {
                return VSSNthExpression(a: a, b: 0, ofSelectors: ofSelectors)
            }

            guard let signChar = afterN.first, signChar == "+" || signChar == "-" else {
                return nil
            }
            let bDigits = String(afterN.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bDigits.isEmpty, bDigits.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                  let magnitude = Int(bDigits)
            else {
                return nil
            }
            let b = (signChar == "-") ? -magnitude : magnitude
            return VSSNthExpression(a: a, b: b, ofSelectors: ofSelectors)
        }

        private func parseStrictSignedInt(_ raw: String) -> Int? {
            guard !raw.isEmpty else { return nil }
            var digits = raw[...]
            if digits.first == "+" || digits.first == "-" {
                digits = digits.dropFirst()
            }
            guard !digits.isEmpty, digits.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
                return nil
            }
            return Int(raw)
        }

        private func findTopLevelOfClause(in input: String) -> Range<String.Index>? {
            let lower = input.lowercased()
            var idx = lower.startIndex
            var parenDepth = 0
            var bracketDepth = 0
            var activeQuote: Character?

            while idx < lower.endIndex {
                let ch = lower[idx]
                if let q = activeQuote {
                    if ch == "\\" {
                        idx = lower.index(after: idx)
                        if idx < lower.endIndex { idx = lower.index(after: idx) }
                        continue
                    }
                    if ch == q { activeQuote = nil }
                    idx = lower.index(after: idx)
                    continue
                }
                if ch == "\"" || ch == "'" { activeQuote = ch; idx = lower.index(after: idx); continue }
                if ch == "(" { parenDepth += 1; idx = lower.index(after: idx); continue }
                if ch == ")" && parenDepth > 0 { parenDepth -= 1; idx = lower.index(after: idx); continue }
                if ch == "[" { bracketDepth += 1; idx = lower.index(after: idx); continue }
                if ch == "]" && bracketDepth > 0 { bracketDepth -= 1; idx = lower.index(after: idx); continue }

                if parenDepth == 0 && bracketDepth == 0 && ch == "o" {
                    let prevOK = idx > lower.startIndex && Scanner.isASCIIWhitespace(lower[lower.index(before: idx)])
                    let next1 = lower.index(after: idx)
                    if prevOK && next1 < lower.endIndex && lower[next1] == "f" {
                        let next2 = lower.index(after: next1)
                        if next2 < lower.endIndex && Scanner.isASCIIWhitespace(lower[next2]) {
                            return idx..<next2
                        }
                    }
                }
                idx = lower.index(after: idx)
            }
            return nil
        }
    }

    // MARK: - Media Query Parser (§9.2)

    private enum MediaQueryParser {
        static func parseList(_ source: String) -> VSSMediaQueryList {
            let parts = LocalVSSParser.splitTopLevel(source, separator: ",")
            var queries: [VSSMediaQuery] = []
            for part in parts {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    queries.append(VSSMediaQuery(isInvalid: true))
                } else {
                    queries.append(parseSingleQuery(trimmed))
                }
            }
            if queries.isEmpty {
                queries.append(VSSMediaQuery(mediaType: .all))
            }
            return VSSMediaQueryList(queries: queries)
        }

        private static func parseSingleQuery(_ raw: String) -> VSSMediaQuery {
            var scan = MiniScanner(raw)
            scan.skipWhitespace()
            guard !scan.isAtEnd else {
                return VSSMediaQuery(isInvalid: true)
            }

            // If starts with `(` -> pure media condition.
            if scan.peek() == "(" {
                let cond = parseCondition(raw, depth: 0)
                return VSSMediaQuery(
                    negated: false,
                    mediaType: nil,
                    condition: cond,
                    isInvalid: cond == .invalid
                )
            }

            // Could be `not (...)` (condition negation) OR `not screen [and ...]` (media type negation).
            var leadingModifier: String?
            if scan.consumeKeywordCaseInsensitive("not") {
                leadingModifier = "not"
            } else if scan.consumeKeywordCaseInsensitive("only") {
                leadingModifier = "only"
            }

            scan.skipWhitespace()
            if leadingModifier == "not" && scan.peek() == "(" {
                let cond = parseCondition(raw, depth: 0)
                return VSSMediaQuery(
                    negated: false,
                    mediaType: nil,
                    condition: cond,
                    isInvalid: cond == .invalid
                )
            }

            // Parse media type identifier.
            let typeStart = scan.index
            while scan.index < scan.count && Scanner.isIdentChar(scan.chars[scan.index]) {
                scan.index += 1
            }
            let typeName = String(scan.chars[typeStart..<scan.index]).lowercased()
            guard !typeName.isEmpty,
                  typeName != "and", typeName != "or", typeName != "not", typeName != "only"
            else {
                return VSSMediaQuery(isInvalid: true)
            }

            let mediaType: VSSMediaType
            switch typeName {
            case "all": mediaType = .all
            case "screen": mediaType = .screen
            case "print": mediaType = .print
            case "speech": mediaType = .speech
            default: mediaType = .other(typeName)
            }

            scan.skipWhitespace()
            if scan.isAtEnd {
                return VSSMediaQuery(
                    negated: leadingModifier == "not",
                    mediaType: mediaType,
                    condition: nil,
                    isInvalid: false
                )
            }

            guard scan.consumeKeywordCaseInsensitive("and") else {
                return VSSMediaQuery(isInvalid: true)
            }
            scan.skipWhitespace()
            let rest = scan.remainingString()
            let cond = parseCondition(rest, depth: 0)
            return VSSMediaQuery(
                negated: leadingModifier == "not",
                mediaType: mediaType,
                condition: cond,
                isInvalid: cond == .invalid
            )
        }

        private static func parseCondition(_ raw: String, depth: Int) -> VSSMediaCondition {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return .invalid }
            var scan = MiniScanner(raw)
            scan.skipWhitespace()
            guard !scan.isAtEnd else { return .invalid }

            if scan.consumeKeywordCaseInsensitive("not") {
                scan.skipWhitespace()
                guard scan.peek() == "(", let inner = scan.readParenthesizedContent() else {
                    return .invalid
                }
                scan.skipWhitespace()
                guard scan.isAtEnd else { return .invalid }
                let child = parseInParens(inner, depth: depth + 1)
                return child == .invalid ? .invalid : .not(child)
            }

            guard scan.peek() == "(", let firstInner = scan.readParenthesizedContent() else {
                return .invalid
            }
            let first = parseInParens(firstInner, depth: depth + 1)
            var items: [VSSMediaCondition] = [first]
            var combinator: String?

            while true {
                scan.skipWhitespace()
                if scan.isAtEnd { break }

                let op: String
                if scan.consumeKeywordCaseInsensitive("and") {
                    op = "and"
                } else if scan.consumeKeywordCaseInsensitive("or") {
                    op = "or"
                } else {
                    return .invalid
                }

                if let existing = combinator, existing != op {
                    // CSS MQ4 disallows mixing `and` and `or` at the same parenthesis level.
                    return .invalid
                }
                combinator = op

                scan.skipWhitespace()
                guard scan.peek() == "(", let nextInner = scan.readParenthesizedContent() else {
                    return .invalid
                }
                items.append(parseInParens(nextInner, depth: depth + 1))
            }

            if items.count == 1 {
                return items[0]
            }
            if combinator == "or" {
                return .or(items)
            }
            return .and(items)
        }

        private static func parseInParens(_ inner: String, depth: Int) -> VSSMediaCondition {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return .invalid }
            let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .invalid }

            if trimmed.first == "(" {
                return parseCondition(trimmed, depth: depth + 1)
            }
            var checkNot = MiniScanner(trimmed)
            if checkNot.consumeKeywordCaseInsensitive("not") {
                checkNot.skipWhitespace()
                if checkNot.peek() == "(" {
                    return parseCondition(trimmed, depth: depth + 1)
                }
            }

            guard let feature = parseMediaFeature(trimmed) else {
                return .invalid
            }
            return .feature(feature)
        }

        private static func parseMediaFeature(_ raw: String) -> VSSMediaFeature? {
            // 1. Colon syntax: `<name> : <value>`
            if let colonIdx = raw.firstIndex(of: ":") {
                let name = raw[..<colonIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let value = raw[raw.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                guard isSimpleFeatureName(name), !value.isEmpty else { return nil }
                return .exact(name: name, value: value)
            }

            // 2. Range syntax: split around `<`, `<=`, `>`, `>=`, `=`.
            let tokens = splitRangeTokens(raw)
            if tokens.count == 1 {
                let name = tokens[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard isSimpleFeatureName(name) else { return nil }
                return .boolean(name: name)
            }

            if tokens.count == 3, let op = VSSComparisonOp(rawValue: tokens[1]) {
                let left = tokens[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let right = tokens[2].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !left.isEmpty && !right.isEmpty else { return nil }

                if isSimpleFeatureName(left.lowercased()) {
                    return .range(
                        name: left.lowercased(),
                        comparisons: [VSSMediaRangeComparison(op: op, value: right)]
                    )
                } else if isSimpleFeatureName(right.lowercased()) {
                    return .range(
                        name: right.lowercased(),
                        comparisons: [VSSMediaRangeComparison(op: op.flipped, value: left)]
                    )
                }
                return nil
            }

            if tokens.count == 5,
               let op1 = VSSComparisonOp(rawValue: tokens[1]),
               let op2 = VSSComparisonOp(rawValue: tokens[3])
            {
                let v1 = tokens[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let mid = tokens[2].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let v2 = tokens[4].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !v1.isEmpty, !v2.isEmpty, isSimpleFeatureName(mid) else { return nil }

                let bothAscending = (op1 == .lessThan || op1 == .lessThanOrEqual)
                    && (op2 == .lessThan || op2 == .lessThanOrEqual)
                let bothDescending = (op1 == .greaterThan || op1 == .greaterThanOrEqual)
                    && (op2 == .greaterThan || op2 == .greaterThanOrEqual)
                guard bothAscending || bothDescending else { return nil }

                return .range(
                    name: mid,
                    comparisons: [
                        VSSMediaRangeComparison(op: op1.flipped, value: v1),
                        VSSMediaRangeComparison(op: op2, value: v2),
                    ]
                )
            }

            return nil
        }

        private static func isSimpleFeatureName(_ raw: String) -> Bool {
            guard !raw.isEmpty else { return false }
            var first = true
            for ch in raw {
                if first {
                    guard (ch >= "a" && ch <= "z") || ch == "-" else { return false }
                    first = false
                } else {
                    guard (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "-" else {
                        return false
                    }
                }
            }
            return true
        }

        private static func splitRangeTokens(_ raw: String) -> [String] {
            let chars = Array(raw)
            let count = chars.count
            var out: [String] = []
            var current = ""
            var i = 0

            while i < count {
                let c = chars[i]
                if c == "<" || c == ">" || c == "=" {
                    if !current.isEmpty {
                        out.append(current)
                        current = ""
                    }
                    if (c == "<" || c == ">") && i + 1 < count && chars[i + 1] == "=" {
                        out.append(String([c, "="]))
                        i += 2
                    } else {
                        out.append(String(c))
                        i += 1
                    }
                    continue
                }
                current.append(c)
                i += 1
            }
            if !current.isEmpty {
                out.append(current)
            }
            return out
        }
    }

    // MARK: - Supports Condition Parser (§9.3)

    private enum SupportsParser {
        static func parse(_ raw: String, allowBareQuery: Bool, depth: Int) -> VSSSupportsCondition {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return .invalid }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .invalid }

            var scan = MiniScanner(trimmed)
            scan.skipWhitespace()

            if scan.consumeKeywordCaseInsensitive("not") {
                scan.skipWhitespace()
                guard scan.peek() == "(", let inner = scan.readParenthesizedContent() else {
                    return .invalid
                }
                scan.skipWhitespace()
                guard scan.isAtEnd else { return .invalid }
                let child = parseInParens(inner, depth: depth + 1)
                return child == .invalid ? .invalid : .not(child)
            }

            if scan.peek() == "(" {
                guard let firstInner = scan.readParenthesizedContent() else {
                    return .invalid
                }
                let first = parseInParens(firstInner, depth: depth + 1)
                var items: [VSSSupportsCondition] = [first]
                var combinator: String?

                while true {
                    scan.skipWhitespace()
                    if scan.isAtEnd { break }

                    let op: String
                    if scan.consumeKeywordCaseInsensitive("and") {
                        op = "and"
                    } else if scan.consumeKeywordCaseInsensitive("or") {
                        op = "or"
                    } else {
                        return .invalid
                    }

                    if let existing = combinator, existing != op {
                        return .invalid
                    }
                    combinator = op

                    scan.skipWhitespace()
                    guard scan.peek() == "(", let nextInner = scan.readParenthesizedContent() else {
                        return .invalid
                    }
                    items.append(parseInParens(nextInner, depth: depth + 1))
                }

                if items.count == 1 {
                    return items[0]
                }
                return combinator == "or" ? .or(items) : .and(items)
            }

            if allowBareQuery {
                return parseLeafQuery(trimmed)
            }
            return .invalid
        }

        private static func parseInParens(_ inner: String, depth: Int) -> VSSSupportsCondition {
            guard depth <= LocalVSSLimits.maxNestingDepth else { return .invalid }
            let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .invalid }

            if trimmed.first == "(" {
                return parse(trimmed, allowBareQuery: false, depth: depth + 1)
            }
            var checkNot = MiniScanner(trimmed)
            if checkNot.consumeKeywordCaseInsensitive("not") {
                checkNot.skipWhitespace()
                if checkNot.peek() == "(" {
                    return parse(trimmed, allowBareQuery: false, depth: depth + 1)
                }
            }

            return parseLeafQuery(trimmed)
        }

        private static func parseLeafQuery(_ trimmed: String) -> VSSSupportsCondition {
            var scan = MiniScanner(trimmed)
            scan.skipWhitespace()

            // Read leading identifier (`element` or modifier name).
            let nameStart = scan.index
            while scan.index < scan.count && Scanner.isIdentChar(scan.chars[scan.index]) {
                scan.index += 1
            }
            guard scan.index > nameStart else { return .invalid }
            let ident = String(scan.chars[nameStart..<scan.index])

            // Must be followed directly by `(` with balanced closing `)` at the end.
            guard scan.peek() == "(", let rawArgs = scan.readParenthesizedContent() else {
                return .invalid
            }
            scan.skipWhitespace()
            guard scan.isAtEnd else {
                return .invalid
            }

            if ident.lowercased() == "element" {
                let tagName = rawArgs.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !tagName.isEmpty, tagName.allSatisfy({ Scanner.isIdentChar($0) }) else {
                    return .invalid
                }
                return .element(tagName)
            }

            let trimmedArgs = rawArgs.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedArgs.isEmpty {
                return .modifier(
                    name: ident,
                    arguments: nil,
                    normalizedQuery: "\(ident)()"
                )
            }

            let normalizedArgs = normalizeModifierArguments(trimmedArgs)
            return .modifier(
                name: ident,
                arguments: normalizedArgs,
                normalizedQuery: "\(ident)(\(normalizedArgs))"
            )
        }

        /// Collapses runs of ASCII whitespace outside string literals for deterministic cache keys.
        private static func normalizeModifierArguments(_ raw: String) -> String {
            var out = ""
            out.reserveCapacity(raw.count)
            let chars = Array(raw)
            var i = 0
            var activeQuote: Character?
            var lastWasSpace = false

            while i < chars.count {
                let ch = chars[i]
                if let quote = activeQuote {
                    out.append(ch)
                    if ch == "\\" && i + 1 < chars.count {
                        i += 1
                        out.append(chars[i])
                    } else if ch == quote {
                        activeQuote = nil
                    }
                    lastWasSpace = false
                    i += 1
                    continue
                }
                if ch == "\"" || ch == "'" {
                    activeQuote = ch
                    out.append(ch)
                    lastWasSpace = false
                    i += 1
                    continue
                }
                if Scanner.isASCIIWhitespace(ch) {
                    if !lastWasSpace {
                        out.append(" ")
                        lastWasSpace = true
                    }
                    i += 1
                    continue
                }
                out.append(ch)
                lastWasSpace = false
                i += 1
            }

            return out.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
