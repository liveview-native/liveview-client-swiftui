import Foundation

/// Zero-dependency, bounded lexer and parser for Fyre `style="..."` SwiftUI modifier chains.
///
/// Key safety properties:
/// - **Iterative top-level chain parsing:** a 2,000-element chain (`.padding(1).padding(2)...`)
///   never recurses on the call stack and allocates only up to `maxModifiers` flat ``ModifierCall``s.
/// - **Bounded expression nesting (`maxNestingDepth = 64`):** deeply nested parentheses, brackets,
///   or sub-expressions abort cleanly with a structured `FYRE-MOD-004` issue instead of overflowing
///   the stack.
/// - **Strict statement & closure rejection:** Swift control-flow keywords (`if`, `func`, `struct`,
///   `let`, etc.) and trailing closures (`padding(8) { ... }`) are rejected without executing
///   nested calls.
public enum ModifierSyntaxParser {
    /// Maximum allowed expression nesting depth (parentheses, arrays, nested calls).
    public static let maxNestingDepth = 128

    /// Maximum allowed chained postfix segments inside a single argument expression.
    public static let maxArgumentChainSteps = 64

    /// Result of parsing a full `style="..."` modifier string.
    public struct ParseResult: Sendable {
        public let calls: [ModifierCall]
        public let issues: [ModifierResolutionIssue]
        public let wasTruncated: Bool

        public init(
            calls: [ModifierCall],
            issues: [ModifierResolutionIssue],
            wasTruncated: Bool
        ) {
            self.calls = calls
            self.issues = issues
            self.wasTruncated = wasTruncated
        }
    }

    /// Parses one or more newline- or semicolon-separated modifier call chains from `input`.
    public static func parseChains(
        from input: String,
        maxModifiers: Int = ModifierParser.maxModifiersPerStyle
    ) -> ParseResult {
        var lexer = Lexer(input)
        let tokens = lexer.tokenizeAll()
        var parser = Parser(source: input, tokens: tokens, issues: lexer.issues, maxModifiers: maxModifiers)
        return parser.parseAllChains()
    }

    /// Parses a single standalone ``ModifierExpr`` (useful for testing and direct expression parsing).
    public static func parseExpression(_ input: String) -> ModifierExpr? {
        var lexer = Lexer(input)
        let tokens = lexer.tokenizeAll()
        guard lexer.issues.isEmpty else { return nil }
        var parser = Parser(source: input, tokens: tokens, issues: [], maxModifiers: 1)
        guard let expr = parser.parseStandaloneExpression(),
              parser.isAtEOF,
              parser.issues.isEmpty else {
            return nil
        }
        return expr
    }

    // MARK: - Tokens

    private struct Token {
        enum Kind: Hashable {
            case dot
            case comma
            case colon
            case semicolon
            case leftParen
            case rightParen
            case leftBracket
            case rightBracket
            case leftBrace
            case rightBrace
            case backslash
            case op(String)
            case identifier(String)
            case integer(Int?, raw: String)
            case float(Double?, raw: String)
            case string(String, raw: String)
            case interpolatedString(raw: String)
            case unknown(String)
            case eof
        }

        let kind: Kind
        let start: String.Index
        let end: String.Index
        let precededByNewline: Bool
    }

    // MARK: - Lexer

    private struct Lexer {
        private let source: String
        private var index: String.Index
        private let endIndex: String.Index
        var issues: [ModifierResolutionIssue] = []

        init(_ source: String) {
            self.source = source
            self.index = source.startIndex
            self.endIndex = source.endIndex
        }

        mutating func tokenizeAll() -> [Token] {
            var tokens: [Token] = []
            tokens.reserveCapacity(max(8, source.utf8.count / 4))

            while true {
                let sawNewline = skipWhitespaceAndComments()
                guard index < endIndex else {
                    tokens.append(Token(kind: .eof, start: endIndex, end: endIndex, precededByNewline: sawNewline))
                    return tokens
                }

                let start = index
                let ch = source[index]

                switch ch {
                case "(":
                    advance()
                    tokens.append(Token(kind: .leftParen, start: start, end: index, precededByNewline: sawNewline))
                case ")":
                    advance()
                    tokens.append(Token(kind: .rightParen, start: start, end: index, precededByNewline: sawNewline))
                case "[":
                    advance()
                    tokens.append(Token(kind: .leftBracket, start: start, end: index, precededByNewline: sawNewline))
                case "]":
                    advance()
                    tokens.append(Token(kind: .rightBracket, start: start, end: index, precededByNewline: sawNewline))
                case "{":
                    advance()
                    tokens.append(Token(kind: .leftBrace, start: start, end: index, precededByNewline: sawNewline))
                case "}":
                    advance()
                    tokens.append(Token(kind: .rightBrace, start: start, end: index, precededByNewline: sawNewline))
                case ",":
                    advance()
                    tokens.append(Token(kind: .comma, start: start, end: index, precededByNewline: sawNewline))
                case ":":
                    advance()
                    tokens.append(Token(kind: .colon, start: start, end: index, precededByNewline: sawNewline))
                case ";":
                    advance()
                    tokens.append(Token(kind: .semicolon, start: start, end: index, precededByNewline: sawNewline))
                case "\\":
                    advance()
                    tokens.append(Token(kind: .backslash, start: start, end: index, precededByNewline: sawNewline))
                case ".":
                    if hasPrefix("...") {
                        advance(by: 3)
                        tokens.append(Token(kind: .op("..."), start: start, end: index, precededByNewline: sawNewline))
                    } else if hasPrefix("..<") {
                        advance(by: 3)
                        tokens.append(Token(kind: .op("..<"), start: start, end: index, precededByNewline: sawNewline))
                    } else {
                        advance()
                        tokens.append(Token(kind: .dot, start: start, end: index, precededByNewline: sawNewline))
                    }
                case "\"":
                    let tokenKind = lexStringLiteral(hashCount: 0, start: start)
                    tokens.append(Token(kind: tokenKind, start: start, end: index, precededByNewline: sawNewline))
                case "#":
                    if let rawStringKind = tryLexRawString(start: start) {
                        tokens.append(Token(kind: rawStringKind, start: start, end: index, precededByNewline: sawNewline))
                    } else {
                        advance()
                        let raw = String(source[start..<index])
                        tokens.append(Token(kind: .unknown(raw), start: start, end: index, precededByNewline: sawNewline))
                    }
                case "`":
                    let tokenKind = lexBacktickIdentifier(start: start)
                    tokens.append(Token(kind: tokenKind, start: start, end: index, precededByNewline: sawNewline))
                case "$":
                    let tokenKind = lexDollarIdentifier(start: start)
                    tokens.append(Token(kind: tokenKind, start: start, end: index, precededByNewline: sawNewline))
                case "0"..."9":
                    let tokenKind = lexNumberLiteral(start: start)
                    tokens.append(Token(kind: tokenKind, start: start, end: index, precededByNewline: sawNewline))
                default:
                    if Self.isIdentifierStart(ch) {
                        let tokenKind = lexIdentifier(start: start)
                        tokens.append(Token(kind: tokenKind, start: start, end: index, precededByNewline: sawNewline))
                    } else if Self.isOperatorCharacter(ch) {
                        let op = lexOperator(start: start)
                        tokens.append(Token(kind: .op(op), start: start, end: index, precededByNewline: sawNewline))
                    } else {
                        advance()
                        let raw = String(source[start..<index])
                        tokens.append(Token(kind: .unknown(raw), start: start, end: index, precededByNewline: sawNewline))
                    }
                }
            }
        }

        private mutating func advance() {
            index = source.index(after: index)
        }

        private mutating func advance(by count: Int) {
            for _ in 0..<count where index < endIndex {
                index = source.index(after: index)
            }
        }

        private func peek(offset: Int = 0) -> Character? {
            var cur = index
            for _ in 0..<offset {
                guard cur < endIndex else { return nil }
                cur = source.index(after: cur)
            }
            guard cur < endIndex else { return nil }
            return source[cur]
        }

        private func hasPrefix(_ literal: String) -> Bool {
            source[index...].hasPrefix(literal)
        }

        private mutating func skipWhitespaceAndComments() -> Bool {
            var sawNewline = false
            while index < endIndex {
                let ch = source[index]
                if ch == "\n" || ch == "\r" || ch == "\r\n" {
                    sawNewline = true
                    advance()
                    continue
                }
                if ch.isWhitespace {
                    advance()
                    continue
                }
                if hasPrefix("//") {
                    advance(by: 2)
                    while index < endIndex {
                        let c = source[index]
                        if c == "\n" || c == "\r" || c == "\r\n" {
                            sawNewline = true
                            advance()
                            break
                        }
                        advance()
                    }
                    continue
                }
                if hasPrefix("/*") {
                    let commentStart = index
                    advance(by: 2)
                    var depth = 1
                    while index < endIndex && depth > 0 {
                        if hasPrefix("/*") {
                            depth += 1
                            advance(by: 2)
                        } else if hasPrefix("*/") {
                            depth -= 1
                            advance(by: 2)
                        } else {
                            let c = source[index]
                            if c == "\n" || c == "\r" || c == "\r\n" {
                                sawNewline = true
                            }
                            advance()
                        }
                    }
                    if depth > 0 {
                        let snippet = String(source[commentStart..<index].prefix(80))
                        issues.append(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: snippet,
                            message: "Unterminated block comment in modifier chain — skipped.",
                            hint: "Close all '/*' comments with '*/'."
                        ))
                    }
                    continue
                }
                break
            }
            return sawNewline
        }

        private static func isIdentifierStart(_ ch: Character) -> Bool {
            ch == "_" || ch.isLetter
        }

        private static func isIdentifierContinue(_ ch: Character) -> Bool {
            ch == "_" || ch.isLetter || ch.isNumber
        }

        private static func isASCIIDigit(_ ch: Character) -> Bool {
            guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
            return scalar.value >= 0x30 && scalar.value <= 0x39
        }

        private static func isASCIIHexDigit(_ ch: Character) -> Bool {
            guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x46)
                || (v >= 0x61 && v <= 0x66)
        }

        private static func isOperatorCharacter(_ ch: Character) -> Bool {
            switch ch {
            case "+", "-", "*", "/", "%", "=", "!", "<", ">", "&", "|", "^", "~", "?":
                return true
            default:
                return false
            }
        }

        private mutating func lexIdentifier(start: String.Index) -> Token.Kind {
            advance()
            while index < endIndex && Self.isIdentifierContinue(source[index]) {
                advance()
            }
            return .identifier(String(source[start..<index]))
        }

        private mutating func lexDollarIdentifier(start: String.Index) -> Token.Kind {
            advance() // consume '$'
            while index < endIndex && Self.isIdentifierContinue(source[index]) {
                advance()
            }
            return .identifier(String(source[start..<index]))
        }

        private mutating func lexBacktickIdentifier(start: String.Index) -> Token.Kind {
            advance() // opening '`'
            let nameStart = index
            while index < endIndex {
                let c = source[index]
                if c == "`" {
                    let name = String(source[nameStart..<index])
                    advance() // closing '`'
                    return name.isEmpty ? .unknown("``") : .identifier(name)
                }
                if c == "\n" || c == "\r" || c == "\r\n" {
                    break
                }
                advance()
            }
            let raw = String(source[start..<index])
            issues.append(ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: String(raw.prefix(80)),
                message: "Unterminated backtick identifier '\(raw.prefix(40))' in modifier chain.",
                hint: "Close backtick-escaped identifiers with a matching '`'."
            ))
            return .unknown(raw)
        }

        private mutating func lexOperator(start: String.Index) -> String {
            let first = source[index]
            advance()
            // Keep unary '+' / '-' separate when immediately followed by a digit, '.', or identifier
            // unless it is a multi-char operator like '--', '++', '->', '-=', '+='.
            if first == "-" || first == "+" {
                if let next = peek(), (next == first || next == ">" || next == "=") {
                    advance()
                    while index < endIndex && Self.isOperatorCharacter(source[index]) {
                        advance()
                    }
                }
                return String(source[start..<index])
            }
            while index < endIndex && Self.isOperatorCharacter(source[index]) {
                // Stop before '//' or '/*' comment starts
                if source[index] == "/", hasPrefix("//") || hasPrefix("/*") {
                    break
                }
                advance()
            }
            return String(source[start..<index])
        }

        private mutating func lexNumberLiteral(start: String.Index) -> Token.Kind {
            // Handle 0x / 0b / 0o integer literals
            if source[index] == "0", let next = peek(offset: 1) {
                if next == "x" || next == "X" {
                    advance(by: 2)
                    let digitsStart = index
                    while index < endIndex && (Self.isASCIIHexDigit(source[index]) || source[index] == "_") {
                        advance()
                    }
                    // Check for hex float exponent (p/P) or fraction (.hex)
                    if index < endIndex && (source[index] == "." || source[index] == "p" || source[index] == "P") {
                        if source[index] == ".", let afterDot = peek(offset: 1), Self.isASCIIHexDigit(afterDot) {
                            advance()
                            while index < endIndex && (Self.isASCIIHexDigit(source[index]) || source[index] == "_") {
                                advance()
                            }
                        }
                        if index < endIndex && (source[index] == "p" || source[index] == "P") {
                            advance()
                            if index < endIndex && (source[index] == "+" || source[index] == "-") {
                                advance()
                            }
                            while index < endIndex && (Self.isASCIIDigit(source[index]) || source[index] == "_") {
                                advance()
                            }
                            let raw = String(source[start..<index])
                            let cleaned = raw.replacingOccurrences(of: "_", with: "")
                            return .float(Double(cleaned), raw: raw)
                        }
                    }
                    let raw = String(source[start..<index])
                    let digits = String(source[digitsStart..<index]).replacingOccurrences(of: "_", with: "")
                    let value = digits.isEmpty ? nil : Int(digits, radix: 16)
                    return .integer(value, raw: raw)
                } else if next == "b" || next == "B" {
                    advance(by: 2)
                    let digitsStart = index
                    while index < endIndex && (source[index] == "0" || source[index] == "1" || source[index] == "_") {
                        advance()
                    }
                    let raw = String(source[start..<index])
                    let digits = String(source[digitsStart..<index]).replacingOccurrences(of: "_", with: "")
                    let value = digits.isEmpty ? nil : Int(digits, radix: 2)
                    return .integer(value, raw: raw)
                } else if next == "o" || next == "O" {
                    advance(by: 2)
                    let digitsStart = index
                    while index < endIndex && ((source[index] >= "0" && source[index] <= "7") || source[index] == "_") {
                        advance()
                    }
                    let raw = String(source[start..<index])
                    let digits = String(source[digitsStart..<index]).replacingOccurrences(of: "_", with: "")
                    let value = digits.isEmpty ? nil : Int(digits, radix: 8)
                    return .integer(value, raw: raw)
                }
            }

            // Decimal integer / float
            while index < endIndex && (Self.isASCIIDigit(source[index]) || source[index] == "_") {
                advance()
            }

            var isFloat = false
            // Only consume '.' as a fractional separator when followed by an ASCII digit
            // so range operators like `2...5`, `5...`, `1..<10` and member accesses remain intact.
            if index < endIndex && source[index] == ".",
               let afterDot = peek(offset: 1),
               Self.isASCIIDigit(afterDot)
            {
                isFloat = true
                advance() // '.'
                while index < endIndex && (Self.isASCIIDigit(source[index]) || source[index] == "_") {
                    advance()
                }
            }

            if index < endIndex && (source[index] == "e" || source[index] == "E") {
                isFloat = true
                advance()
                if index < endIndex && (source[index] == "+" || source[index] == "-") {
                    advance()
                }
                while index < endIndex && (Self.isASCIIDigit(source[index]) || source[index] == "_") {
                    advance()
                }
            }

            let raw = String(source[start..<index])
            let cleaned = raw.replacingOccurrences(of: "_", with: "")
            if isFloat {
                return .float(Double(cleaned), raw: raw)
            }
            return .integer(Int(cleaned), raw: raw)
        }

        private mutating func tryLexRawString(start: String.Index) -> Token.Kind? {
            var cursor = start
            var hashCount = 0
            while cursor < endIndex && source[cursor] == "#" {
                hashCount += 1
                cursor = source.index(after: cursor)
            }
            guard hashCount > 0, cursor < endIndex, source[cursor] == "\"" else {
                return nil
            }
            index = cursor
            return lexStringLiteral(hashCount: hashCount, start: start)
        }

        private mutating func lexStringLiteral(hashCount: Int, start: String.Index) -> Token.Kind {
            let isMultiline = hasPrefix("\"\"\"")
            if isMultiline {
                advance(by: 3)
                if index < endIndex && (source[index] == "\n" || source[index] == "\r" || source[index] == "\r\n") {
                    advance()
                }
            } else {
                advance() // opening '"'
            }

            var decoded = ""
            var sawInterpolation = false
            var sawInvalidEscape = false
            var closed = false

            while index < endIndex {
                // Check closing delimiter
                if isMultiline {
                    if matchesClosingQuotes(quoteCount: 3, hashCount: hashCount) {
                        advance(by: 3 + hashCount)
                        closed = true
                        break
                    }
                } else {
                    if matchesClosingQuotes(quoteCount: 1, hashCount: hashCount) {
                        advance(by: 1 + hashCount)
                        closed = true
                        break
                    }
                    let ch = source[index]
                    if ch == "\n" || ch == "\r" || ch == "\r\n" {
                        break
                    }
                }

                // Check escape / interpolation sequence (`\` followed by `hashCount` `#`s)
                if source[index] == "\\", matchesEscapeHashes(hashCount: hashCount) {
                    advance(by: 1 + hashCount)
                    guard index < endIndex else {
                        sawInvalidEscape = true
                        break
                    }
                    let esc = source[index]
                    if esc == "(" {
                        sawInterpolation = true
                        advance() // '('
                        var parenDepth = 1
                        while index < endIndex && parenDepth > 0 {
                            let ic = source[index]
                            if ic == "(" {
                                parenDepth += 1
                            } else if ic == ")" {
                                parenDepth -= 1
                            } else if ic == "\"" {
                                // Skip nested string inside interpolation best-effort
                                advance()
                                while index < endIndex && source[index] != "\"" {
                                    if source[index] == "\\" {
                                        advance()
                                    }
                                    if index < endIndex { advance() }
                                }
                            }
                            if index < endIndex { advance() }
                        }
                        continue
                    }

                    switch esc {
                    case "n":
                        decoded.append("\n")
                        advance()
                    case "r":
                        decoded.append("\r")
                        advance()
                    case "t":
                        decoded.append("\t")
                        advance()
                    case "\\":
                        decoded.append("\\")
                        advance()
                    case "\"":
                        decoded.append("\"")
                        advance()
                    case "'":
                        decoded.append("'")
                        advance()
                    case "0":
                        decoded.append("\0")
                        advance()
                    case "u":
                        advance()
                        if index < endIndex && source[index] == "{" {
                            advance()
                            let hexStart = index
                            var hexCount = 0
                            while index < endIndex && Self.isASCIIHexDigit(source[index]) && hexCount < 8 {
                                advance()
                                hexCount += 1
                            }
                            let hexStr = String(source[hexStart..<index])
                            if index < endIndex && source[index] == "}",
                               hexCount >= 1,
                               let codePoint = UInt32(hexStr, radix: 16),
                               let scalar = Unicode.Scalar(codePoint)
                            {
                                advance() // '}'
                                decoded.unicodeScalars.append(scalar)
                            } else {
                                sawInvalidEscape = true
                                if index < endIndex && source[index] == "}" {
                                    advance()
                                }
                            }
                        } else {
                            sawInvalidEscape = true
                        }
                    default:
                        sawInvalidEscape = true
                        advance()
                    }
                    continue
                }

                decoded.append(source[index])
                advance()
            }

            let raw = String(source[start..<index])
            if !closed {
                issues.append(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: String(raw.prefix(80)),
                    message: "Unterminated string literal in modifier chain.",
                    hint: "Close every string literal with a matching quote."
                ))
                return .interpolatedString(raw: raw)
            }
            if sawInterpolation || sawInvalidEscape {
                return .interpolatedString(raw: raw)
            }
            return .string(decoded, raw: raw)
        }

        private func matchesClosingQuotes(quoteCount: Int, hashCount: Int) -> Bool {
            var cur = index
            for _ in 0..<quoteCount {
                guard cur < endIndex && source[cur] == "\"" else { return false }
                cur = source.index(after: cur)
            }
            for _ in 0..<hashCount {
                guard cur < endIndex && source[cur] == "#" else { return false }
                cur = source.index(after: cur)
            }
            return true
        }

        private func matchesEscapeHashes(hashCount: Int) -> Bool {
            var cur = source.index(after: index)
            for _ in 0..<hashCount {
                guard cur < endIndex && source[cur] == "#" else { return false }
                cur = source.index(after: cur)
            }
            return true
        }
    }

    // MARK: - Parser

    private struct Parser {
        private static let statementKeywords: Set<String> = [
            "let", "var", "func", "struct", "class", "enum", "protocol", "extension",
            "import", "if", "else", "for", "while", "repeat", "switch", "case",
            "guard", "do", "try", "catch", "throw", "return", "break", "continue",
            "defer", "typealias", "actor", "macro",
        ]

        private let source: String
        private let tokens: [Token]
        private var pos: Int = 0
        private let maxModifiers: Int
        private var nestingDepth: Int = 0
        var issues: [ModifierResolutionIssue]
        private var calls: [ModifierCall] = []
        private var wasTruncated: Bool = false

        init(source: String, tokens: [Token], issues: [ModifierResolutionIssue], maxModifiers: Int) {
            self.source = source
            self.tokens = tokens
            self.issues = issues
            self.maxModifiers = max(1, maxModifiers)
        }

        var isAtEOF: Bool {
            current.kind == .eof
        }

        private var current: Token {
            tokens[min(pos, tokens.count - 1)]
        }

        private func peek(offset: Int = 1) -> Token {
            tokens[min(pos + offset, tokens.count - 1)]
        }

        @discardableResult
        private mutating func advance() -> Token {
            let tok = current
            if pos < tokens.count - 1 {
                pos += 1
            }
            return tok
        }

        private func sliceText(from start: String.Index, to end: String.Index) -> String {
            guard start <= end else { return "" }
            return String(source[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // MARK: - Top-Level Iterative Chain Parsing

        mutating func parseAllChains() -> ParseResult {
            while !isAtEOF {
                // Skip redundant semicolons between statements
                if current.kind == .semicolon {
                    advance()
                    continue
                }

                // Reject Swift statements/declarations cleanly without harvesting calls inside their bodies
                if case .identifier(let kw) = current.kind, Self.statementKeywords.contains(kw) {
                    let stmtStart = current.start
                    skipStatementBody()
                    let snippet = String(sliceText(from: stmtStart, to: previousEndIndex).prefix(80))
                    issues.append(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet,
                        message: "Unsupported syntax in modifier chain '\(snippet)' — only modifier call expressions are allowed.",
                        hint: "Use chained modifier calls such as '.padding(16).foregroundStyle(.blue)' without Swift statements or declarations."
                    ))
                    continue
                }

                // A valid top-level chain begins with `.name` or `name`
                if current.kind == .dot || isIdentifierToken(current.kind) {
                    parseTopLevelChain()
                    continue
                }

                // Unexpected leading token (e.g. `)((())){{{[[[`) — diagnose and skip monotonically
                let badStart = current.start
                skipToNextStatementBoundary()
                let snippet = String(sliceText(from: badStart, to: previousEndIndex).prefix(80))
                if !snippet.isEmpty {
                    issues.append(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet,
                        message: "Unsupported expression in modifier chain '\(snippet)' — skipped.",
                        hint: "Use only modifier function call chains in style=\"...\"."
                    ))
                }
            }

            return ParseResult(calls: calls, issues: issues, wasTruncated: wasTruncated)
        }

        private var previousEndIndex: String.Index {
            guard pos > 0 else { return source.startIndex }
            return tokens[min(pos - 1, tokens.count - 1)].end
        }

        private func isIdentifierToken(_ kind: Token.Kind) -> Bool {
            if case .identifier = kind { return true }
            return false
        }

        /// Parses one top-level modifier chain iteratively (`.a().b().c()...` or `a().b()`)
        /// without recursion so arbitrarily long chains use O(1) stack space.
        private mutating func parseTopLevelChain() {
            var isFirstSegment = true

            while !isAtEOF {
                let hadLeadingDot: Bool
                if current.kind == .dot {
                    hadLeadingDot = true
                    advance() // '.'
                } else if isFirstSegment {
                    hadLeadingDot = false
                } else {
                    break
                }

                let segStart = current.start
                guard case .identifier(let name) = current.kind else {
                    // Dangling dot(s) like `.....` or `.123`
                    let dotSnippet = hadLeadingDot ? "." : ""
                    if current.kind != .dot && !isAtEOF && current.kind != .semicolon {
                        advance()
                    }
                    let raw = String((dotSnippet + sliceText(from: segStart, to: previousEndIndex)).prefix(80))
                    issues.append(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: raw.isEmpty ? "." : raw,
                        message: "Unsupported expression in modifier chain '\(raw.isEmpty ? "." : raw)' — skipped.",
                        hint: "Use named modifier calls such as '.padding(16)' or 'padding(16)'."
                    ))
                    // Consume any consecutive stray dots
                    while current.kind == .dot {
                        advance()
                    }
                    isFirstSegment = false
                    break
                }
                advance() // identifier

                // Check for call arguments `( ... )` (on the same line as the identifier)
                if current.kind == .leftParen && !current.precededByNewline {
                    if calls.count >= maxModifiers {
                        wasTruncated = true
                        skipBalancedDelimiters(open: .leftParen, close: .rightParen)
                        // Also skip any trailing closure if present
                        if current.kind == .leftBrace && !current.precededByNewline {
                            skipTrailingClosures()
                        }
                        isFirstSegment = false
                        continue
                    }

                    let parsedArgs = parseArgumentList()
                    let callEnd = previousEndIndex

                    // Reject trailing closures attached to a modifier call (e.g. `padding(16) { ... }`)
                    if current.kind == .leftBrace && !current.precededByNewline {
                        skipTrailingClosures()
                        let snippet = String(sliceText(from: segStart, to: previousEndIndex).prefix(80))
                        issues.append(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: snippet,
                            message: "Trailing closures are not supported in modifier call '\(snippet)' — skipped.",
                            hint: "Pass template names as arguments (e.g., content: myTemplate) instead of inline Swift closures."
                        ))
                        isFirstSegment = false
                        continue
                    }

                    let rawCall = sliceText(from: segStart, to: callEnd)
                    let callee: ModifierExpr = hadLeadingDot ? .member(name: name) : .identifier(name)
                    calls.append(ModifierCall(callee: callee, arguments: parsedArgs, rawSource: rawCall))
                } else {
                    // Non-call member access or bare identifier (e.g. `.padding(10).foo.background(.red)`)
                    let snippet = hadLeadingDot ? ".\(name)" : name
                    // If followed by `{` (e.g. `foo { ... }`), reject trailing closure and skip body
                    if current.kind == .leftBrace && !current.precededByNewline {
                        skipTrailingClosures()
                        let fullSnippet = String(sliceText(from: segStart, to: previousEndIndex).prefix(80))
                        issues.append(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: fullSnippet,
                            message: "Trailing closures are not supported in modifier call '\(fullSnippet)' — skipped.",
                            hint: "Pass template names as arguments (e.g., content: myTemplate) instead of inline Swift closures."
                        ))
                    } else {
                        issues.append(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: name.isEmpty ? "style" : name,
                            rawSyntax: snippet,
                            message: "Non-call member access '\(snippet)' in modifier chain is invalid — skipped.",
                            hint: "Add parentheses if '\(name)' is a modifier call (e.g., '.\(name)()')."
                        ))
                    }
                }

                isFirstSegment = false

                // If next token is NOT `.dot`, this chain ends here
                if current.kind != .dot {
                    // Reject stray trailing tokens on the same line (like `padding(8) + 1`)
                    if !isAtEOF && !current.precededByNewline && current.kind != .semicolon {
                        let strayStart = current.start
                        skipToNextStatementBoundary()
                        let stray = String(sliceText(from: strayStart, to: previousEndIndex).prefix(80))
                        if !stray.isEmpty {
                            issues.append(ModifierResolutionIssue(
                                code: "FYRE-MOD-004",
                                name: "style",
                                rawSyntax: stray,
                                message: "Unexpected trailing syntax '\(stray)' in modifier chain — skipped.",
                                hint: "Separate multiple modifiers with '.' or newlines."
                            ))
                        }
                    }
                    break
                }
            }
        }

        // MARK: - Expression Parsing (Bounded Recursion)

        mutating func parseStandaloneExpression() -> ModifierExpr? {
            parseExpression()
        }

        private mutating func parseExpression() -> ModifierExpr? {
            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                issues.append(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: String(sliceText(from: current.start, to: current.end).prefix(80)),
                    message: "Modifier expression exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — aborted.",
                    hint: "Simplify deeply nested expressions in style=\"...\"."
                ))
                return nil
            }
            nestingDepth += 1
            defer { nestingDepth -= 1 }
            return parseRangeExpression()
        }

        private mutating func parseRangeExpression() -> ModifierExpr? {
            // Prefix range: `...5` or `...-1`
            if case .op("...") = current.kind {
                advance()
                guard let rhs = parseUnaryExpression() else { return nil }
                return .prefix(op: "...", operand: rhs)
            }

            guard let lhs = parseUnaryExpression() else { return nil }

            // Infix or postfix range: `2...5`, `1..<10`, `5...`
            if case .op(let op) = current.kind, op == "..." || op == "..<" {
                advance()
                if canStartUnaryExpression(current.kind) && !current.precededByNewline {
                    guard let rhs = parseUnaryExpression() else { return nil }
                    return .infix(lhs: lhs, op: op, rhs: rhs)
                }
                if op == "..." {
                    return .postfix(operand: lhs, op: "...")
                }
                return nil
            }

            return lhs
        }

        private func canStartUnaryExpression(_ kind: Token.Kind) -> Bool {
            switch kind {
            case .dot, .identifier, .integer, .float, .string, .interpolatedString,
                 .leftParen, .leftBracket, .backslash:
                return true
            case .op("+"), .op("-"):
                return true
            default:
                return false
            }
        }

        private mutating func parseUnaryExpression() -> ModifierExpr? {
            if case .op(let op) = current.kind, op == "-" || op == "+" {
                advance()
                guard let operand = parsePostfixExpression() else { return nil }
                return .prefix(op: op, operand: operand)
            }
            return parsePostfixExpression()
        }

        private mutating func parsePostfixExpression() -> ModifierExpr? {
            guard var expr = parsePrimaryExpression() else { return nil }

            var steps = 0
            while !isAtEOF && steps < ModifierSyntaxParser.maxArgumentChainSteps {
                if current.kind == .dot {
                    advance()
                    switch current.kind {
                    case .identifier(let memberName):
                        advance()
                        expr = .member(base: expr, name: memberName)
                    case .integer(_, let raw):
                        advance()
                        expr = .member(base: expr, name: raw)
                    default:
                        return nil
                    }
                    steps += 1
                } else if current.kind == .leftParen && !current.precededByNewline {
                    let args = parseArgumentList()
                    if current.kind == .leftBrace && !current.precededByNewline {
                        skipTrailingClosures()
                        return nil
                    }
                    expr = .call(ModifierCall(callee: expr, arguments: args))
                    steps += 1
                } else {
                    break
                }
            }

            return expr
        }

        private mutating func parsePrimaryExpression() -> ModifierExpr? {
            switch current.kind {
            case .dot:
                advance()
                guard case .identifier(let memberName) = current.kind else {
                    return nil
                }
                advance()
                return .member(base: nil, name: memberName)

            case .identifier(let text):
                advance()
                switch text {
                case "true":
                    return .bool(true)
                case "false":
                    return .bool(false)
                case "nil":
                    return .nil
                default:
                    return .identifier(text)
                }

            case .integer(let value, let raw):
                advance()
                return .integer(value, raw: raw)

            case .float(let value, let raw):
                advance()
                return .float(value, raw: raw)

            case .string(let value, let raw):
                advance()
                return .string(value, raw: raw)

            case .interpolatedString(let raw):
                advance()
                return .interpolatedString(raw: raw)

            case .backslash:
                return parseKeyPathExpression()

            case .leftBracket:
                return parseArrayLiteral()

            case .leftParen:
                return parseParenthesizedOrTupleExpression()

            default:
                return nil
            }
        }

        private mutating func parseKeyPathExpression() -> ModifierExpr? {
            advance() // '\'
            var root: String?
            if case .identifier(let rootName) = current.kind {
                root = rootName
                advance()
            }
            var components: [String] = []
            while current.kind == .dot {
                advance()
                guard case .identifier(let comp) = current.kind else {
                    return nil
                }
                components.append(comp)
                advance()
            }
            guard !components.isEmpty else { return nil }
            return .keyPath(root: root, components: components)
        }

        private mutating func parseArrayLiteral() -> ModifierExpr? {
            advance() // '['
            var elements: [ModifierExpr] = []
            while !isAtEOF && current.kind != .rightBracket {
                let beforePos = pos
                guard let element = parseExpression() else {
                    skipToDelimiter(stopAt: [.comma, .rightBracket])
                    if current.kind == .comma {
                        advance()
                        continue
                    }
                    break
                }
                elements.append(element)
                if current.kind == .comma {
                    advance()
                } else if current.kind != .rightBracket {
                    // Missing comma or malformed element; abort array cleanly
                    skipToDelimiter(stopAt: [.rightBracket])
                    if current.kind == .rightBracket { advance() }
                    return nil
                }
                if pos == beforePos {
                    advance()
                }
            }
            guard current.kind == .rightBracket else {
                return nil
            }
            advance() // ']'
            return .array(elements)
        }

        private mutating func parseParenthesizedOrTupleExpression() -> ModifierExpr? {
            let args = parseArgumentList()
            if args.count == 1 && args[0].label == nil {
                return args[0].expression
            }
            return .tuple(args)
        }

        private mutating func parseArgumentList() -> [ModifierArgument] {
            guard current.kind == .leftParen else { return [] }
            advance() // '('

            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                issues.append(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: "(...)",
                    message: "Modifier argument list exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — skipped.",
                    hint: "Simplify deeply nested arguments in style=\"...\"."
                ))
                // Skip remaining tokens up to matching ')'
                var depth = 1
                while !isAtEOF && depth > 0 {
                    if current.kind == .leftParen { depth += 1 }
                    else if current.kind == .rightParen { depth -= 1 }
                    advance()
                }
                return []
            }
            nestingDepth += 1
            defer { nestingDepth -= 1 }

            var args: [ModifierArgument] = []

            while !isAtEOF && current.kind != .rightParen {
                let beforePos = pos
                var label: String?

                if case .identifier(let candidateLabel) = current.kind, peek().kind == .colon {
                    label = candidateLabel
                    advance() // label
                    advance() // ':'
                }

                if let expr = parseExpression() {
                    args.append(ModifierArgument(label: label, expression: expr))
                } else {
                    // Record placeholder invalid argument so modifiers reject malformed args
                    // (e.g. `frame(width: , height: ???)`) cleanly without crashing or looping.
                    let badStart = current.start
                    skipToDelimiter(stopAt: [.comma, .rightParen])
                    let badRaw = sliceText(from: badStart, to: previousEndIndex)
                    args.append(ModifierArgument(label: label, expression: .interpolatedString(raw: badRaw.isEmpty ? "<missing>" : badRaw)))
                }

                if current.kind == .comma {
                    advance()
                } else if current.kind != .rightParen {
                    skipToDelimiter(stopAt: [.comma, .rightParen])
                    if current.kind == .comma {
                        advance()
                    }
                }

                if pos == beforePos {
                    advance()
                }
            }

            if current.kind == .rightParen {
                advance()
            }
            return args
        }

        // MARK: - Error Recovery & Skipping Helpers

        private mutating func skipBalancedDelimiters(open: Token.Kind, close: Token.Kind) {
            guard current.kind == open else { return }
            advance()
            var depth = 1
            while !isAtEOF && depth > 0 {
                if current.kind == open {
                    depth += 1
                } else if current.kind == close {
                    depth -= 1
                }
                advance()
            }
        }

        private mutating func skipTrailingClosures() {
            while current.kind == .leftBrace {
                skipBalancedDelimiters(open: .leftBrace, close: .rightBrace)
                // Also consume additional labeled trailing closures: `label: { ... }`
                if case .identifier = current.kind,
                   peek(offset: 1).kind == .colon,
                   peek(offset: 2).kind == .leftBrace
                {
                    advance() // label
                    advance() // ':'
                    continue
                }
                break
            }
        }

        private mutating func skipStatementBody() {
            // Consume statement tokens through any balanced `{ ... }` blocks or until newline/semicolon/EOF
            var braceDepth = 0
            var parenDepth = 0
            var bracketDepth = 0
            var sawBrace = false

            while !isAtEOF {
                if braceDepth == 0 && parenDepth == 0 && bracketDepth == 0 {
                    if current.kind == .semicolon {
                        advance()
                        return
                    }
                    if sawBrace {
                        // Allow `else { ... }` / `catch { ... }` continuation right after `}`
                        if case .identifier(let nextKw) = current.kind,
                           nextKw == "else" || nextKw == "catch"
                        {
                            sawBrace = false
                        } else {
                            return
                        }
                    }
                }

                switch current.kind {
                case .leftBrace:
                    braceDepth += 1
                    sawBrace = true
                case .rightBrace:
                    if braceDepth > 0 { braceDepth -= 1 }
                case .leftParen:
                    parenDepth += 1
                case .rightParen:
                    if parenDepth > 0 { parenDepth -= 1 }
                case .leftBracket:
                    bracketDepth += 1
                case .rightBracket:
                    if bracketDepth > 0 { bracketDepth -= 1 }
                default:
                    break
                }

                advance()

                if braceDepth == 0 && parenDepth == 0 && bracketDepth == 0 && !sawBrace {
                    if current.precededByNewline {
                        return
                    }
                }
            }
        }

        private mutating func skipToNextStatementBoundary() {
            let startPos = pos
            while !isAtEOF {
                if pos > startPos && (current.precededByNewline || current.kind == .semicolon) {
                    if current.kind == .semicolon { advance() }
                    return
                }
                advance()
            }
        }

        private mutating func skipToDelimiter(stopAt delimiters: Set<Token.Kind>) {
            var parenDepth = 0
            var bracketDepth = 0
            var braceDepth = 0

            while !isAtEOF {
                if parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 && delimiters.contains(current.kind) {
                    return
                }
                switch current.kind {
                case .leftParen: parenDepth += 1
                case .rightParen:
                    if parenDepth == 0 { return }
                    parenDepth -= 1
                case .leftBracket: bracketDepth += 1
                case .rightBracket:
                    if bracketDepth == 0 { return }
                    bracketDepth -= 1
                case .leftBrace: braceDepth += 1
                case .rightBrace:
                    if braceDepth == 0 { return }
                    braceDepth -= 1
                default:
                    break
                }
                advance()
            }
        }
    }
}
