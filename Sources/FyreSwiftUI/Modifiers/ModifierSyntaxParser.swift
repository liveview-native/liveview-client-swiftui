import Foundation

/// Zero-dependency, bounded UTF-8 lexer and parser for Fyre `style="..."` SwiftUI modifier chains.
///
/// Key safety properties:
/// - **UTF-8 byte-level lexing with forward-progress invariant:** avoids Swift grapheme-cluster
///   range hazards (e.g. `1️⃣`, `"0\u{0301}"`) and guarantees strict O(n) lexing with no stalls.
/// - **Iterative top-level chain parsing:** a 2,000-element chain (`.padding(1).padding(2)...`)
///   never recurses on the call stack and allocates only up to `maxModifiers` flat ``ModifierCall``s.
/// - **Strict nesting depth (`maxNestingDepth = 64`) & global AST node budget (`maxASTNodes = 1_024`):**
///   deeply nested parentheses, brackets, calls, or postfix chains abort cleanly with a structured
///   `FYRE-MOD-004` issue instead of overflowing the stack or allocating unbounded ASTs.
/// - **Strict statement & closure rejection:** Swift control-flow/declaration keywords (`if`, `public`,
///   `func`, `struct`, `let`, etc.), `@attribute` prefixes, Allman-style `{ ... }` blocks, and trailing
///   closures (`padding(8) { ... }`) are rejected without executing nested calls.
public enum ModifierSyntaxParser {
    /// Maximum allowed expression nesting depth (calls, arrays, tuples, parens, postfix chains).
    public static let maxNestingDepth = 64

    /// Maximum allowed chained postfix segments or arguments per call/tuple.
    public static let maxArgumentChainSteps = 64

    /// Maximum total AST nodes allocated across an entire `style="..."` parse.
    public static let maxASTNodes = 1_024

    /// Maximum number of syntax issues recorded per `style="..."` parse.
    public static let maxParseIssues = 32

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
        var parser = Parser(
            source: input,
            tokens: tokens,
            issues: lexer.issues,
            suppressedIssueCount: lexer.suppressedIssueCount,
            maxModifiers: maxModifiers
        )
        return parser.parseAllChains()
    }

    /// Parses a single standalone ``ModifierExpr`` (useful for testing and direct expression parsing).
    public static func parseExpression(_ input: String) -> ModifierExpr? {
        var lexer = Lexer(input)
        let tokens = lexer.tokenizeAll()
        guard lexer.issues.isEmpty else { return nil }
        var parser = Parser(
            source: input,
            tokens: tokens,
            issues: [],
            suppressedIssueCount: 0,
            maxModifiers: 1
        )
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
            case at
            case op(String)
            case identifier(String, escaped: Bool)
            case integer(Int?, raw: String)
            case float(Double?, raw: String)
            case angleDegrees(Double, raw: String)
            case cssHexColor(String)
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

    // MARK: - UTF-8 Byte Lexer

    private struct Lexer {
        private let source: String
        private let utf8: String.UTF8View
        private let scalars: String.UnicodeScalarView
        private var cursor: String.Index
        private let end: String.Index
        var issues: [ModifierResolutionIssue] = []
        var suppressedIssueCount: Int = 0

        init(_ source: String) {
            self.source = source
            self.utf8 = source.utf8
            self.scalars = source.unicodeScalars
            self.cursor = source.utf8.startIndex
            self.end = source.utf8.endIndex
        }

        private mutating func appendIssue(_ issue: ModifierResolutionIssue) {
            if issues.count < ModifierSyntaxParser.maxParseIssues {
                issues.append(issue)
            } else {
                suppressedIssueCount += 1
            }
        }

        mutating func tokenizeAll() -> [Token] {
            var tokens: [Token] = []
            tokens.reserveCapacity(max(8, utf8.count / 4))

            while true {
                let sawNewline = skipWhitespaceAndComments()
                guard cursor < end else {
                    tokens.append(Token(kind: .eof, start: end, end: end, precededByNewline: sawNewline))
                    return tokens
                }

                let start = cursor
                let kind = lexNextToken(start: start)

                // Unconditional forward-progress invariant: guarantee at least one Unicode scalar
                // is consumed on every iteration so lexing can never stall or loop infinitely.
                if cursor == start {
                    advanceScalar()
                    let raw = sliceString(start..<cursor)
                    tokens.append(Token(kind: .unknown(raw), start: start, end: cursor, precededByNewline: sawNewline))
                } else {
                    tokens.append(Token(kind: kind, start: start, end: cursor, precededByNewline: sawNewline))
                }
            }
        }

        private mutating func lexNextToken(start: String.Index) -> Token.Kind {
            let byte = utf8[cursor]

            switch byte {
            case 0x28: // '('
                advanceByte()
                return .leftParen
            case 0x29: // ')'
                advanceByte()
                return .rightParen
            case 0x5B: // '['
                advanceByte()
                return .leftBracket
            case 0x5D: // ']'
                advanceByte()
                return .rightBracket
            case 0x7B: // '{'
                advanceByte()
                return .leftBrace
            case 0x7D: // '}'
                advanceByte()
                return .rightBrace
            case 0x2C: // ','
                advanceByte()
                return .comma
            case 0x3A: // ':'
                advanceByte()
                return .colon
            case 0x3B: // ';'
                advanceByte()
                return .semicolon
            case 0x5C: // '\'
                advanceByte()
                return .backslash
            case 0x40: // '@'
                advanceByte()
                return .at
            case 0x2E: // '.'
                if peekByte(offset: 1) == 0x2E {
                    let third = peekByte(offset: 2)
                    if third == 0x2E {
                        advanceASCIIBytes(3)
                        return .op("...")
                    } else if third == 0x3C {
                        advanceASCIIBytes(3)
                        return .op("..<")
                    }
                }
                advanceByte()
                return .dot
            case 0x22: // '"'
                return lexStringLiteral(hashCount: 0, start: start)
            case 0x27: // "'"
                return lexSingleQuotedStringLiteral(start: start)
            case 0x23: // '#'
                return lexHashOrRawString(start: start)
            case 0x60: // '`'
                return lexBacktickIdentifier(start: start)
            case 0x24: // '$'
                return lexDollarIdentifier(start: start)
            case 0x30...0x39: // ASCII '0'...'9'
                return lexNumberLiteral(start: start)
            default:
                if byte < 0x80 {
                    if Self.isASCIIIdentifierStart(byte) {
                        return lexIdentifier(start: start)
                    } else if Self.isASCIIOperatorByte(byte) {
                        return .op(lexOperator(start: start))
                    } else {
                        advanceByte()
                        return .unknown(sliceString(start..<cursor))
                    }
                } else {
                    let scalar = scalars[cursor]
                    if scalar.properties.isXIDStart {
                        return lexIdentifier(start: start)
                    }
                    advanceScalar()
                    return .unknown(sliceString(start..<cursor))
                }
            }
        }

        // MARK: - Cursor Helpers (Scalar-Aligned)

        /// Advances by 1 UTF-8 byte. Caller must guarantee `cursor < end` and `utf8[cursor] < 0x80`.
        private mutating func advanceByte() {
            cursor = utf8.index(after: cursor)
        }

        /// Advances by `count` verified ASCII bytes.
        private mutating func advanceASCIIBytes(_ count: Int) {
            for _ in 0..<count where cursor < end {
                cursor = utf8.index(after: cursor)
            }
        }

        /// Advances by 1 complete Unicode scalar (1 byte for ASCII, 2–4 bytes for non-ASCII).
        private mutating func advanceScalar() {
            guard cursor < end else { return }
            if utf8[cursor] < 0x80 {
                cursor = utf8.index(after: cursor)
            } else {
                cursor = scalars.index(after: cursor)
            }
        }

        /// Consumes `\r\n`, `\n`, or `\r` when positioned at `0x0A` or `0x0D`.
        private mutating func consumeASCIINewline() {
            guard cursor < end else { return }
            let byte = utf8[cursor]
            if byte == 0x0D { // '\r'
                advanceByte()
                if cursor < end && utf8[cursor] == 0x0A { // '\n'
                    advanceByte()
                }
            } else if byte == 0x0A { // '\n'
                advanceByte()
            }
        }

        /// Peeks the byte at `offset` bytes from `cursor` (used after verified ASCII prefixes).
        private func peekByte(offset: Int = 0) -> UInt8? {
            var idx = cursor
            for _ in 0..<offset {
                guard idx < end else { return nil }
                idx = utf8.index(after: idx)
            }
            guard idx < end else { return nil }
            return utf8[idx]
        }

        private func sliceString(_ range: Range<String.Index>) -> String {
            String(scalars[range])
        }

        private static func stripUnderscores(_ text: String) -> String {
            guard text.utf8.contains(0x5F) else { return text }
            var out = ""
            out.reserveCapacity(text.utf8.count)
            for byte in text.utf8 where byte != 0x5F {
                out.append(Character(Unicode.Scalar(byte)))
            }
            return out
        }

        // MARK: - Byte Classification

        private static func isASCIIDigit(_ byte: UInt8) -> Bool {
            byte >= 0x30 && byte <= 0x39
        }

        private static func isASCIIOctalDigit(_ byte: UInt8) -> Bool {
            byte >= 0x30 && byte <= 0x37
        }

        private static func isASCIIHexDigit(_ byte: UInt8) -> Bool {
            (byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x46)
                || (byte >= 0x61 && byte <= 0x66)
        }

        private static func isASCIIIdentifierStart(_ byte: UInt8) -> Bool {
            (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x5F // '_'
        }

        private static func isASCIIIdentifierContinue(_ byte: UInt8) -> Bool {
            isASCIIIdentifierStart(byte) || isASCIIDigit(byte)
        }

        private static func isASCIIOperatorByte(_ byte: UInt8) -> Bool {
            switch byte {
            case 0x2B, // '+'
                 0x2D, // '-'
                 0x2A, // '*'
                 0x2F, // '/'
                 0x25, // '%'
                 0x3D, // '='
                 0x21, // '!'
                 0x3C, // '<'
                 0x3E, // '>'
                 0x26, // '&'
                 0x7C, // '|'
                 0x5E, // '^'
                 0x7E, // '~'
                 0x3F: // '?'
                return true
            default:
                return false
            }
        }

        private func isIdentifierContinueAtCursor() -> Bool {
            guard cursor < end else { return false }
            let byte = utf8[cursor]
            if byte < 0x80 {
                return Self.isASCIIIdentifierContinue(byte)
            }
            return scalars[cursor].properties.isXIDContinue
        }

        // MARK: - Whitespace & Comments (O(1) Byte Peeks)

        private mutating func skipWhitespaceAndComments() -> Bool {
            var sawNewline = false
            while cursor < end {
                let byte = utf8[cursor]
                switch byte {
                case 0x20, 0x09, 0x0B, 0x0C: // ' ', '\t', '\v', '\f'
                    advanceByte()
                case 0x0A: // '\n'
                    sawNewline = true
                    advanceByte()
                case 0x0D: // '\r' or '\r\n'
                    sawNewline = true
                    consumeASCIINewline()
                case 0x2F: // '/'
                    let next = peekByte(offset: 1)
                    if next == 0x2F { // '//'
                        advanceASCIIBytes(2)
                        while cursor < end {
                            let c = utf8[cursor]
                            if c == 0x0A || c == 0x0D {
                                sawNewline = true
                                consumeASCIINewline()
                                break
                            }
                            advanceScalar()
                        }
                    } else if next == 0x2A { // '/*'
                        let commentStart = cursor
                        advanceASCIIBytes(2)
                        var depth = 1
                        while cursor < end && depth > 0 {
                            let c = utf8[cursor]
                            if c == 0x2F && peekByte(offset: 1) == 0x2A {
                                depth += 1
                                advanceASCIIBytes(2)
                            } else if c == 0x2A && peekByte(offset: 1) == 0x2F {
                                depth -= 1
                                advanceASCIIBytes(2)
                            } else if c == 0x0A || c == 0x0D {
                                sawNewline = true
                                consumeASCIINewline()
                            } else {
                                if c >= 0x80 {
                                    let val = scalars[cursor].value
                                    if val == 0x0085 || val == 0x2028 || val == 0x2029 {
                                        sawNewline = true
                                    }
                                }
                                advanceScalar()
                            }
                        }
                        if depth > 0 {
                            let snippet = String(sliceString(commentStart..<cursor).prefix(80))
                            appendIssue(ModifierResolutionIssue(
                                code: "FYRE-MOD-004",
                                name: "style",
                                rawSyntax: snippet,
                                message: "Unterminated block comment in modifier chain — skipped.",
                                hint: "Close all '/*' comments with '*/'."
                            ))
                        }
                    } else {
                        return sawNewline
                    }
                default:
                    if byte >= 0x80 {
                        let scalar = scalars[cursor]
                        if scalar.properties.isWhitespace {
                            if scalar.value == 0x0085 || scalar.value == 0x2028 || scalar.value == 0x2029 {
                                sawNewline = true
                            }
                            cursor = scalars.index(after: cursor)
                            continue
                        }
                    }
                    return sawNewline
                }
            }
            return sawNewline
        }

        // MARK: - Identifiers & Operators

        private mutating func lexIdentifier(start: String.Index) -> Token.Kind {
            advanceScalar()
            while isIdentifierContinueAtCursor() {
                advanceScalar()
            }
            return .identifier(sliceString(start..<cursor), escaped: false)
        }

        private mutating func lexDollarIdentifier(start: String.Index) -> Token.Kind {
            advanceByte() // '$'
            while isIdentifierContinueAtCursor() {
                advanceScalar()
            }
            return .identifier(sliceString(start..<cursor), escaped: false)
        }

        private mutating func lexBacktickIdentifier(start: String.Index) -> Token.Kind {
            advanceByte() // opening '`'
            let nameStart = cursor
            while cursor < end {
                let byte = utf8[cursor]
                if byte == 0x60 { // '`'
                    let name = sliceString(nameStart..<cursor)
                    advanceByte() // closing '`'
                    return name.isEmpty ? .unknown("``") : .identifier(name, escaped: true)
                }
                if byte == 0x0A || byte == 0x0D {
                    break
                }
                advanceScalar()
            }
            let raw = sliceString(start..<cursor)
            appendIssue(ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: String(raw.prefix(80)),
                message: "Unterminated backtick identifier '\(raw.prefix(40))' in modifier chain.",
                hint: "Close backtick-escaped identifiers with a matching '`'."
            ))
            return .unknown(raw)
        }

        private mutating func lexOperator(start: String.Index) -> String {
            let first = utf8[cursor]
            advanceByte()
            // Keep unary '+' / '-' separate when immediately followed by a digit, '.', or identifier
            // unless it is a multi-char operator like '--', '++', '->', '-=', '+='.
            if first == 0x2D || first == 0x2B { // '-' or '+'
                if cursor < end {
                    let next = utf8[cursor]
                    if next == first || next == 0x3E || next == 0x3D { // same, '>', '='
                        advanceByte()
                        consumeRemainingOperatorBytes()
                    }
                }
                return sliceString(start..<cursor)
            }
            consumeRemainingOperatorBytes()
            return sliceString(start..<cursor)
        }

        private mutating func consumeRemainingOperatorBytes() {
            while cursor < end && Self.isASCIIOperatorByte(utf8[cursor]) {
                // Stop before '//' or '/*' comment starts (e.g. `--//comment`, `+/*comment*/`).
                if utf8[cursor] == 0x2F,
                   let afterSlash = peekByte(offset: 1),
                   afterSlash == 0x2F || afterSlash == 0x2A
                {
                    break
                }
                advanceByte()
            }
        }

        // MARK: - Numeric Literals

        private mutating func consumeInvalidNumericSuffix() {
            while cursor < end && Self.isASCIIIdentifierContinue(utf8[cursor]) {
                advanceByte()
            }
        }

        private mutating func lexNumberLiteral(start: String.Index) -> Token.Kind {
            // Handle 0x / 0b / 0o radix literals
            if utf8[cursor] == 0x30, let next = peekByte(offset: 1) {
                if next == 0x78 || next == 0x58 { // 'x' / 'X'
                    advanceASCIIBytes(2)
                    // Require an ASCII hex digit (never '_') immediately after 0x/0X.
                    guard cursor < end && Self.isASCIIHexDigit(utf8[cursor]) else {
                        consumeInvalidNumericSuffix()
                        return .unknown(sliceString(start..<cursor))
                    }
                    let digitsStart = cursor
                    while cursor < end && (Self.isASCIIHexDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                        advanceByte()
                    }

                    // Check for hex floating-point literal (requires mandatory p/P exponent).
                    let afterIntCursor = cursor
                    if cursor < end && (utf8[cursor] == 0x2E || utf8[cursor] == 0x70 || utf8[cursor] == 0x50) {
                        var consumedDot = false
                        if utf8[cursor] == 0x2E { // '.'
                            if let afterDot = peekByte(offset: 1), Self.isASCIIHexDigit(afterDot) {
                                consumedDot = true
                                advanceByte() // '.'
                                while cursor < end && (Self.isASCIIHexDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                                    advanceByte()
                                }
                            }
                        }

                        if cursor < end && (utf8[cursor] == 0x70 || utf8[cursor] == 0x50) { // 'p' / 'P'
                            advanceByte()
                            if cursor < end && (utf8[cursor] == 0x2B || utf8[cursor] == 0x2D) {
                                advanceByte()
                            }
                            // Require an ASCII decimal digit (never '_') immediately after p/P[+-].
                            guard cursor < end && Self.isASCIIDigit(utf8[cursor]) else {
                                consumeInvalidNumericSuffix()
                                return .unknown(sliceString(start..<cursor))
                            }
                            while cursor < end && (Self.isASCIIDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                                advanceByte()
                            }
                            let raw = sliceString(start..<cursor)
                            let cleaned = Self.stripUnderscores(raw)
                            return .float(Double(cleaned), raw: raw)
                        } else if consumedDot {
                            // No `p`/`P` exponent followed `.hex` (e.g. `0xFF.bold()` or `0x1.8`):
                            // roll back to the end of the hex integer so `.` lexes as member access.
                            cursor = afterIntCursor
                        }
                    }

                    let raw = sliceString(start..<cursor)
                    let digits = Self.stripUnderscores(sliceString(digitsStart..<cursor))
                    let value = digits.isEmpty ? nil : Int(digits, radix: 16)
                    return .integer(value, raw: raw)
                } else if next == 0x62 || next == 0x42 { // 'b' / 'B'
                    advanceASCIIBytes(2)
                    guard cursor < end && (utf8[cursor] == 0x30 || utf8[cursor] == 0x31) else {
                        consumeInvalidNumericSuffix()
                        return .unknown(sliceString(start..<cursor))
                    }
                    let digitsStart = cursor
                    while cursor < end && (utf8[cursor] == 0x30 || utf8[cursor] == 0x31 || utf8[cursor] == 0x5F) {
                        advanceByte()
                    }
                    let raw = sliceString(start..<cursor)
                    let digits = Self.stripUnderscores(sliceString(digitsStart..<cursor))
                    let value = digits.isEmpty ? nil : Int(digits, radix: 2)
                    return .integer(value, raw: raw)
                } else if next == 0x6F || next == 0x4F { // 'o' / 'O'
                    advanceASCIIBytes(2)
                    guard cursor < end && Self.isASCIIOctalDigit(utf8[cursor]) else {
                        consumeInvalidNumericSuffix()
                        return .unknown(sliceString(start..<cursor))
                    }
                    let digitsStart = cursor
                    while cursor < end && (Self.isASCIIOctalDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                        advanceByte()
                    }
                    let raw = sliceString(start..<cursor)
                    let digits = Self.stripUnderscores(sliceString(digitsStart..<cursor))
                    let value = digits.isEmpty ? nil : Int(digits, radix: 8)
                    return .integer(value, raw: raw)
                }
            }

            // Decimal integer / floating-point literal (starting byte is already verified ASCII '0'...'9').
            while cursor < end && (Self.isASCIIDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                advanceByte()
            }

            var isFloat = false
            // Only consume '.' as a fractional separator when immediately followed by an ASCII digit
            // (never '_'), keeping range operators (`2...5`, `5...`, `1..<10`) and member accesses intact.
            if cursor < end && utf8[cursor] == 0x2E,
               let afterDot = peekByte(offset: 1),
               Self.isASCIIDigit(afterDot)
            {
                isFloat = true
                advanceByte() // '.'
                while cursor < end && (Self.isASCIIDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                    advanceByte()
                }
            }

            if cursor < end && (utf8[cursor] == 0x65 || utf8[cursor] == 0x45) { // 'e' / 'E'
                isFloat = true
                advanceByte()
                if cursor < end && (utf8[cursor] == 0x2B || utf8[cursor] == 0x2D) {
                    advanceByte()
                }
                // Require an ASCII digit (never '_') immediately after e/E[+-].
                guard cursor < end && Self.isASCIIDigit(utf8[cursor]) else {
                    consumeInvalidNumericSuffix()
                    return .unknown(sliceString(start..<cursor))
                }
                while cursor < end && (Self.isASCIIDigit(utf8[cursor]) || utf8[cursor] == 0x5F) {
                    advanceByte()
                }
            }

            let numberRaw = sliceString(start..<cursor)
            let cleaned = Self.stripUnderscores(numberRaw)

            // Check for VML/CSS `deg` angle suffix (e.g. `45deg`, `12.5deg`), only when
            // `deg` is not immediately followed by an identifier continuation character.
            if cursor < end,
               utf8[cursor] == 0x64, // 'd'
               peekByte(offset: 1) == 0x65, // 'e'
               peekByte(offset: 2) == 0x67  // 'g'
            {
                let continuesIdentifier: Bool
                var afterDegIdx = cursor
                for _ in 0..<3 {
                    afterDegIdx = utf8.index(after: afterDegIdx)
                }
                if afterDegIdx < end {
                    let afterByte = utf8[afterDegIdx]
                    if afterByte < 0x80 {
                        continuesIdentifier = Self.isASCIIIdentifierContinue(afterByte)
                    } else {
                        continuesIdentifier = scalars[afterDegIdx].properties.isXIDContinue
                    }
                } else {
                    continuesIdentifier = false
                }

                if !continuesIdentifier, let parsedDouble = Double(cleaned), parsedDouble.isFinite {
                    advanceASCIIBytes(3)
                    return .angleDegrees(parsedDouble, raw: sliceString(start..<cursor))
                }
            }

            if isFloat {
                return .float(Double(cleaned), raw: numberRaw)
            }
            return .integer(Int(cleaned), raw: numberRaw)
        }

        // MARK: - String & Raw String Literals

        /// Consumes a run of `#` bytes in a single O(n) pass. If followed by `"`,
        /// lexes an extended-delimiter raw string; if a single `#` is followed by 3, 4, 6, or 8
        /// ASCII hex digits not continuing an identifier, lexes a CSS hex color literal;
        /// otherwise emits ONE `.unknown` token spanning the `#` run (preventing quadratic backtracking).
        private mutating func lexHashOrRawString(start: String.Index) -> Token.Kind {
            var hashCount = 0
            while cursor < end && utf8[cursor] == 0x23 { // '#'
                hashCount += 1
                advanceByte()
            }
            if cursor < end && utf8[cursor] == 0x22 { // '"'
                return lexStringLiteral(hashCount: hashCount, start: start)
            }
            if hashCount == 1 && cursor < end && Self.isASCIIHexDigit(utf8[cursor]) {
                var scan = cursor
                var hexCount = 0
                while scan < end && hexCount < 9 && Self.isASCIIHexDigit(utf8[scan]) {
                    scan = utf8.index(after: scan)
                    hexCount += 1
                }
                let validLength = (hexCount == 3 || hexCount == 4 || hexCount == 6 || hexCount == 8)
                let followedByIdentContinue: Bool
                if scan < end {
                    let nextByte = utf8[scan]
                    if nextByte < 0x80 {
                        followedByIdentContinue = Self.isASCIIIdentifierContinue(nextByte)
                    } else {
                        followedByIdentContinue = scalars[scan].properties.isXIDContinue
                    }
                } else {
                    followedByIdentContinue = false
                }
                if validLength && !followedByIdentContinue {
                    cursor = scan
                    return .cssHexColor(sliceString(start..<cursor))
                }
            }
            return .unknown(sliceString(start..<cursor))
        }

        private mutating func lexSingleQuotedStringLiteral(start: String.Index) -> Token.Kind {
            advanceByte() // opening '\''
            var decoded = ""
            var sawInvalidEscape = false
            var closed = false

            while cursor < end {
                let byte = utf8[cursor]
                if byte == 0x27 { // '\''
                    advanceByte()
                    closed = true
                    break
                }
                if byte == 0x0A || byte == 0x0D {
                    // Unterminated single-quoted string stops before newline so subsequent lines recover cleanly.
                    break
                }
                if byte == 0x5C { // '\'
                    advanceByte()
                    guard cursor < end else {
                        sawInvalidEscape = true
                        break
                    }
                    let esc = utf8[cursor]
                    if esc == 0x0A || esc == 0x0D {
                        // Never swallow a newline after a trailing '\' in a single-line string.
                        sawInvalidEscape = true
                        break
                    }
                    if !decodeEscapeSequence(into: &decoded) {
                        sawInvalidEscape = true
                    }
                    continue
                }

                // Fast-scan plain content scalars until single quote, backslash, or newline.
                let segStart = cursor
                advanceScalar()
                while cursor < end {
                    let b = utf8[cursor]
                    if b == 0x27 || b == 0x5C || b == 0x0A || b == 0x0D {
                        break
                    }
                    advanceScalar()
                }
                decoded.unicodeScalars.append(contentsOf: scalars[segStart..<cursor])
            }

            let raw = sliceString(start..<cursor)
            if !closed {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: String(raw.prefix(80)),
                    message: "Unterminated string literal in modifier chain.",
                    hint: "Close every string literal with a matching quote."
                ))
                return .interpolatedString(raw: raw)
            }
            if sawInvalidEscape {
                return .interpolatedString(raw: raw)
            }
            return .string(decoded, raw: raw)
        }

        private struct MultilineLine {
            var leadingWhitespace: String = ""
            var rest: String = ""
            var hasContent: Bool = false
            var continued: Bool = false
        }

        private mutating func lexStringLiteral(hashCount: Int, start: String.Index) -> Token.Kind {
            let hasTripleQuote = matchesOpeningQuotes(count: 3)
            let isMultiline: Bool
            var sawOpeningNewline = false

            if hasTripleQuote {
                // Check whether `"""` is immediately followed by optional horizontal spaces/tabs + newline.
                var scan = cursor
                for _ in 0..<3 {
                    scan = utf8.index(after: scan)
                }
                while scan < end && (utf8[scan] == 0x20 || utf8[scan] == 0x09) {
                    scan = utf8.index(after: scan)
                }
                let followedByNewline = scan < end && (utf8[scan] == 0x0A || utf8[scan] == 0x0D)

                if hashCount > 0 {
                    // For raw strings (`#"""#`, `#""""#`, `#"""hello"""#`), multiline requires a newline
                    // right after the opening `#"""`; otherwise it is a single-line raw string containing `"`.
                    isMultiline = followedByNewline
                } else {
                    isMultiline = true
                }

                if isMultiline {
                    if followedByNewline {
                        cursor = scan
                        consumeASCIINewline()
                        sawOpeningNewline = true
                    } else {
                        advanceASCIIBytes(3)
                    }
                } else {
                    advanceByte() // single opening '"'
                }
            } else {
                isMultiline = false
                advanceByte() // opening '"'
            }

            if isMultiline {
                return lexMultilineStringBody(
                    hashCount: hashCount,
                    start: start,
                    sawOpeningNewline: sawOpeningNewline
                )
            } else {
                return lexSingleLineStringBody(hashCount: hashCount, start: start)
            }
        }

        private mutating func lexSingleLineStringBody(hashCount: Int, start: String.Index) -> Token.Kind {
            var decoded = ""
            var sawInterpolation = false
            var sawInvalidEscape = false
            var closed = false

            while cursor < end {
                if matchesClosingQuotes(quoteCount: 1, hashCount: hashCount) {
                    advanceASCIIBytes(1 + hashCount)
                    closed = true
                    break
                }

                let byte = utf8[cursor]
                if byte == 0x0A || byte == 0x0D {
                    // Unterminated single-line string stops before newline so subsequent lines recover cleanly.
                    break
                }

                if byte == 0x5C && matchesEscapeHashes(hashCount: hashCount) { // '\' + hashCount '#'
                    advanceASCIIBytes(1 + hashCount)
                    guard cursor < end else {
                        sawInvalidEscape = true
                        break
                    }
                    let esc = utf8[cursor]
                    if esc == 0x0A || esc == 0x0D {
                        // Never swallow a newline after a trailing '\' in a single-line string.
                        sawInvalidEscape = true
                        break
                    }
                    if esc == 0x28 { // '('
                        sawInterpolation = true
                        advanceByte()
                        skipInterpolationBody(allowNewlines: false)
                        continue
                    }
                    if !decodeEscapeSequence(into: &decoded) {
                        sawInvalidEscape = true
                    }
                    continue
                }

                // Fast-scan plain content scalars until quote, backslash, or newline.
                let segStart = cursor
                advanceScalar()
                while cursor < end {
                    let b = utf8[cursor]
                    if b == 0x22 || b == 0x5C || b == 0x0A || b == 0x0D {
                        break
                    }
                    advanceScalar()
                }
                decoded.unicodeScalars.append(contentsOf: scalars[segStart..<cursor])
            }

            let raw = sliceString(start..<cursor)
            if !closed {
                appendIssue(ModifierResolutionIssue(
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

        private mutating func lexMultilineStringBody(
            hashCount: Int,
            start: String.Index,
            sawOpeningNewline: Bool
        ) -> Token.Kind {
            var lines: [MultilineLine] = []
            var currentLine = MultilineLine()
            var sawAnyNewline = sawOpeningNewline
            var sawInterpolation = false
            var sawInvalidEscape = false
            var closed = false

            while cursor < end {
                if matchesClosingQuotes(quoteCount: 3, hashCount: hashCount) {
                    advanceASCIIBytes(3 + hashCount)
                    closed = true
                    break
                }

                let byte = utf8[cursor]
                if byte == 0x0A || byte == 0x0D {
                    consumeASCIINewline()
                    sawAnyNewline = true
                    lines.append(currentLine)
                    currentLine = MultilineLine()
                    continue
                }

                if byte == 0x5C && matchesEscapeHashes(hashCount: hashCount) {
                    advanceASCIIBytes(1 + hashCount)
                    guard cursor < end else {
                        sawInvalidEscape = true
                        break
                    }

                    // Check Swift multiline line-continuation (`\` + optional spaces/tabs + newline).
                    var scan = cursor
                    while scan < end && (utf8[scan] == 0x20 || utf8[scan] == 0x09) {
                        scan = utf8.index(after: scan)
                    }
                    if scan < end && (utf8[scan] == 0x0A || utf8[scan] == 0x0D) {
                        cursor = scan
                        consumeASCIINewline()
                        sawAnyNewline = true
                        currentLine.hasContent = true
                        currentLine.continued = true
                        lines.append(currentLine)
                        currentLine = MultilineLine()
                        continue
                    }

                    currentLine.hasContent = true
                    if utf8[cursor] == 0x28 { // '('
                        sawInterpolation = true
                        advanceByte()
                        skipInterpolationBody(allowNewlines: true)
                        continue
                    }
                    if !decodeEscapeSequence(into: &currentLine.rest) {
                        sawInvalidEscape = true
                    }
                    continue
                }

                if !currentLine.hasContent && (byte == 0x20 || byte == 0x09) {
                    let wsStart = cursor
                    while cursor < end && (utf8[cursor] == 0x20 || utf8[cursor] == 0x09) {
                        advanceByte()
                    }
                    currentLine.leadingWhitespace.unicodeScalars.append(contentsOf: scalars[wsStart..<cursor])
                } else {
                    currentLine.hasContent = true
                    let segStart = cursor
                    advanceScalar()
                    while cursor < end {
                        let b = utf8[cursor]
                        if b == 0x22 || b == 0x5C || b == 0x0A || b == 0x0D {
                            break
                        }
                        advanceScalar()
                    }
                    currentLine.rest.unicodeScalars.append(contentsOf: scalars[segStart..<cursor])
                }
            }

            let raw = sliceString(start..<cursor)
            if !closed {
                appendIssue(ModifierResolutionIssue(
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

            // Apply Swift multiline closing-delimiter indentation and trailing-newline stripping.
            let closingIndent: String
            if sawAnyNewline && !currentLine.hasContent {
                closingIndent = currentLine.leadingWhitespace
            } else {
                closingIndent = ""
                lines.append(currentLine)
            }

            var decoded = ""
            for (index, line) in lines.enumerated() {
                if !line.hasContent {
                    if !closingIndent.isEmpty {
                        if line.leadingWhitespace.hasPrefix(closingIndent) {
                            decoded.append(contentsOf: line.leadingWhitespace.dropFirst(closingIndent.count))
                        }
                    } else {
                        decoded.append(contentsOf: line.leadingWhitespace)
                    }
                } else if closingIndent.isEmpty {
                    decoded.append(contentsOf: line.leadingWhitespace)
                    decoded.append(contentsOf: line.rest)
                } else if line.leadingWhitespace.hasPrefix(closingIndent) {
                    decoded.append(contentsOf: line.leadingWhitespace.dropFirst(closingIndent.count))
                    decoded.append(contentsOf: line.rest)
                } else {
                    // Insufficient indentation relative to closing `"""` delimiter.
                    return .interpolatedString(raw: raw)
                }

                if !line.continued && index < lines.count - 1 {
                    decoded.append("\n")
                }
            }

            return .string(decoded, raw: raw)
        }

        private mutating func skipInterpolationBody(allowNewlines: Bool) {
            var parenDepth = 1
            while cursor < end && parenDepth > 0 {
                let b = utf8[cursor]
                if !allowNewlines && (b == 0x0A || b == 0x0D) {
                    // Stop before newline so unterminated single-line interpolations never eat the next line.
                    return
                }
                if b == 0x28 { // '('
                    parenDepth += 1
                    advanceByte()
                } else if b == 0x29 { // ')'
                    parenDepth -= 1
                    advanceByte()
                } else if b == 0x22 { // '"'
                    // Best-effort skip nested string literal inside interpolation
                    advanceByte()
                    while cursor < end {
                        let nb = utf8[cursor]
                        if nb == 0x22 {
                            advanceByte()
                            break
                        }
                        if !allowNewlines && (nb == 0x0A || nb == 0x0D) {
                            return
                        }
                        if nb == 0x5C {
                            advanceByte()
                            if cursor < end {
                                let eb = utf8[cursor]
                                if !allowNewlines && (eb == 0x0A || eb == 0x0D) {
                                    return
                                }
                                advanceScalar()
                            }
                            continue
                        }
                        advanceScalar()
                    }
                } else {
                    advanceScalar()
                }
            }
        }

        private mutating func decodeEscapeSequence(into output: inout String) -> Bool {
            guard cursor < end else { return false }
            let esc = utf8[cursor]
            switch esc {
            case 0x6E: // 'n'
                output.append("\n")
                advanceByte()
                return true
            case 0x72: // 'r'
                output.append("\r")
                advanceByte()
                return true
            case 0x74: // 't'
                output.append("\t")
                advanceByte()
                return true
            case 0x5C: // '\'
                output.append("\\")
                advanceByte()
                return true
            case 0x22: // '"'
                output.append("\"")
                advanceByte()
                return true
            case 0x27: // '''
                output.append("'")
                advanceByte()
                return true
            case 0x30: // '0'
                output.append("\0")
                advanceByte()
                return true
            case 0x75: // 'u'
                advanceByte()
                guard cursor < end && utf8[cursor] == 0x7B else { // '{'
                    return false
                }
                advanceByte()
                let hexStart = cursor
                var hexCount = 0
                while cursor < end && Self.isASCIIHexDigit(utf8[cursor]) && hexCount < 8 {
                    advanceByte()
                    hexCount += 1
                }
                let hexStr = sliceString(hexStart..<cursor)
                if cursor < end && utf8[cursor] == 0x7D, // '}'
                   hexCount >= 1,
                   let codePoint = UInt32(hexStr, radix: 16),
                   let scalar = Unicode.Scalar(codePoint)
                {
                    advanceByte() // '}'
                    output.unicodeScalars.append(scalar)
                    return true
                } else {
                    if cursor < end && utf8[cursor] == 0x7D {
                        advanceByte()
                    }
                    return false
                }
            default:
                advanceScalar()
                return false
            }
        }

        private func matchesOpeningQuotes(count: Int) -> Bool {
            var cur = cursor
            for _ in 0..<count {
                guard cur < end && utf8[cur] == 0x22 else { return false }
                cur = utf8.index(after: cur)
            }
            return true
        }

        private func matchesClosingQuotes(quoteCount: Int, hashCount: Int) -> Bool {
            var cur = cursor
            for _ in 0..<quoteCount {
                guard cur < end && utf8[cur] == 0x22 else { return false }
                cur = utf8.index(after: cur)
            }
            for _ in 0..<hashCount {
                guard cur < end && utf8[cur] == 0x23 else { return false }
                cur = utf8.index(after: cur)
            }
            return true
        }

        private func matchesEscapeHashes(hashCount: Int) -> Bool {
            var cur = utf8.index(after: cursor) // after '\'
            for _ in 0..<hashCount {
                guard cur < end && utf8[cur] == 0x23 else { return false }
                cur = utf8.index(after: cur)
            }
            return true
        }
    }

    // MARK: - Parser

    private struct Parser {
        private static let statementKeywords: Set<String> = [
            // Access & declaration modifiers
            "public", "private", "fileprivate", "internal", "open", "package",
            "static", "final",
            // Declarations
            "class", "struct", "enum", "actor", "protocol", "extension",
            "func", "init", "deinit", "subscript", "typealias", "associatedtype",
            "import", "let", "var", "macro",
            // Control flow & statements
            "if", "else", "guard", "switch", "case", "default",
            "for", "while", "repeat", "do", "catch", "try", "throw",
            "return", "break", "continue", "defer", "where",
        ]

        private let source: String
        private let scalars: String.UnicodeScalarView
        private let tokens: [Token]
        private var pos: Int = 0
        private let maxModifiers: Int
        private var nestingDepth: Int = 0
        private var astNodeCount: Int = 0
        private var didReportNodeBudgetExceeded: Bool = false
        var issues: [ModifierResolutionIssue]
        private var suppressedIssueCount: Int
        private var calls: [ModifierCall] = []
        private var wasTruncated: Bool = false

        init(
            source: String,
            tokens: [Token],
            issues: [ModifierResolutionIssue],
            suppressedIssueCount: Int,
            maxModifiers: Int
        ) {
            self.source = source
            self.scalars = source.unicodeScalars
            self.tokens = tokens
            self.issues = issues
            self.suppressedIssueCount = suppressedIssueCount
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

        private var previousEndIndex: String.Index {
            guard pos > 0 else { return source.startIndex }
            return tokens[min(pos - 1, tokens.count - 1)].end
        }

        private func sliceText(from start: String.Index, to end: String.Index) -> String {
            guard start <= end else { return "" }
            return String(scalars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private func snippetAtCurrent() -> String {
            let text = sliceText(from: current.start, to: current.end)
            return text.isEmpty ? "<eof>" : String(text.prefix(80))
        }

        private mutating func appendIssue(_ issue: ModifierResolutionIssue) {
            if issues.count < ModifierSyntaxParser.maxParseIssues {
                issues.append(issue)
            } else {
                suppressedIssueCount += 1
            }
        }

        private mutating func consumeASTNode() -> Bool {
            astNodeCount += 1
            if astNodeCount > ModifierSyntaxParser.maxASTNodes {
                if !didReportNodeBudgetExceeded {
                    didReportNodeBudgetExceeded = true
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippetAtCurrent(),
                        message: "Modifier style exceeded maximum AST complexity budget of \(ModifierSyntaxParser.maxASTNodes) nodes — aborted.",
                        hint: "Simplify complex or deeply nested expressions in style=\"...\"."
                    ))
                }
                return false
            }
            return true
        }

        private func finalizedIssues() -> [ModifierResolutionIssue] {
            guard suppressedIssueCount > 0 else { return issues }
            var result = issues
            let note = ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: "...",
                message: "Additional syntax issues (\(suppressedIssueCount + 1) more) were suppressed.",
                hint: "Fix earlier syntax errors in style=\"...\" to see remaining diagnostics."
            )
            if result.count >= ModifierSyntaxParser.maxParseIssues {
                result[ModifierSyntaxParser.maxParseIssues - 1] = note
            } else {
                result.append(note)
            }
            return result
        }

        // MARK: - Top-Level Iterative Chain Parsing

        mutating func parseAllChains() -> ParseResult {
            while !isAtEOF && !didReportNodeBudgetExceeded {
                // Skip redundant semicolons between statements
                if current.kind == .semicolon {
                    advance()
                    continue
                }

                // Reject Swift statements, declarations, and `@attribute` prefixes without executing nested bodies
                if isStatementOrAttributeStart(current.kind) {
                    let stmtStart = current.start
                    skipStatementBody()
                    let snippet = String(sliceText(from: stmtStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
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

                // Unexpected leading token (e.g. `)((())){{{[[[`, `{ padding(10) }`) — diagnose and skip monotonically
                let badStart = current.start
                skipToNextStatementBoundary()
                let snippet = String(sliceText(from: badStart, to: previousEndIndex).prefix(80))
                if !snippet.isEmpty {
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet,
                        message: "Unsupported expression in modifier chain '\(snippet)' — skipped.",
                        hint: "Use only modifier function call chains in style=\"...\"."
                    ))
                }
            }

            return ParseResult(calls: calls, issues: finalizedIssues(), wasTruncated: wasTruncated)
        }

        private func isStatementOrAttributeStart(_ kind: Token.Kind) -> Bool {
            switch kind {
            case .at:
                return true
            case .identifier(let kw, escaped: false):
                return Self.statementKeywords.contains(kw)
            default:
                return false
            }
        }

        private func isIdentifierToken(_ kind: Token.Kind) -> Bool {
            if case .identifier = kind { return true }
            return false
        }

        /// Parses one top-level modifier chain iteratively (`.a().b().c()...` or `a().b()`)
        /// without recursion so arbitrarily long chains use O(1) stack space.
        private mutating func parseTopLevelChain() {
            var isFirstSegment = true

            while !isAtEOF && !didReportNodeBudgetExceeded {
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
                guard case .identifier(let name, _) = current.kind else {
                    // Dangling dot(s) like `.....` or `.123`
                    let dotSnippet = hadLeadingDot ? "." : ""
                    if current.kind != .dot && !isAtEOF && current.kind != .semicolon {
                        advance()
                    }
                    let raw = String((dotSnippet + sliceText(from: segStart, to: previousEndIndex)).prefix(80))
                    appendIssue(ModifierResolutionIssue(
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
                        if current.kind == .leftBrace && !current.precededByNewline {
                            skipTrailingClosures()
                        }
                    } else if let parsedArgs = parseArgumentList() {
                        let callEnd = previousEndIndex

                        // Reject trailing closures attached to a modifier call (e.g. `padding(16) { ... }`)
                        if current.kind == .leftBrace && !current.precededByNewline {
                            skipTrailingClosures()
                            let snippet = String(sliceText(from: segStart, to: previousEndIndex).prefix(80))
                            appendIssue(ModifierResolutionIssue(
                                code: "FYRE-MOD-004",
                                name: "style",
                                rawSyntax: snippet,
                                message: "Trailing closures are not supported in modifier call '\(snippet)' — skipped.",
                                hint: "Pass template names as arguments (e.g., content: myTemplate) instead of inline Swift closures."
                            ))
                        } else if consumeASTNode() {
                            let rawCall = sliceText(from: segStart, to: callEnd)
                            let callee: ModifierExpr = hadLeadingDot ? .member(name: name) : .identifier(name)
                            calls.append(ModifierCall(callee: callee, arguments: parsedArgs, rawSource: rawCall))
                        }
                    } else {
                        // Malformed argument list already diagnosed; skip any attached trailing closure too.
                        if current.kind == .leftBrace && !current.precededByNewline {
                            skipTrailingClosures()
                        }
                    }
                } else {
                    // Non-call member access or bare identifier (e.g. `.padding(10).foo.background(.red)`)
                    let snippet = hadLeadingDot ? ".\(name)" : name
                    // If followed by `{` (e.g. `foo { ... }`), reject trailing closure and skip body
                    if current.kind == .leftBrace && !current.precededByNewline {
                        skipTrailingClosures()
                        let fullSnippet = String(sliceText(from: segStart, to: previousEndIndex).prefix(80))
                        appendIssue(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: fullSnippet,
                            message: "Trailing closures are not supported in modifier call '\(fullSnippet)' — skipped.",
                            hint: "Pass template names as arguments (e.g., content: myTemplate) instead of inline Swift closures."
                        ))
                    } else {
                        appendIssue(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: name.isEmpty ? "style" : name,
                            rawSyntax: snippet,
                            message: "Non-call member access '\(snippet)' in modifier chain is invalid — skipped.",
                            hint: "Add parentheses if '\(name)' is a modifier call (e.g., '.\(name)()')."
                        ))
                    }
                }

                isFirstSegment = false

                // If next token is NOT `.dot`, this chain ends here.
                // Always run this check (including after truncated calls or rejected trailing closures)
                // so same-line trailing tokens like `padding(8) { ... } opacity(0.5)` are rejected.
                if current.kind != .dot {
                    if !isAtEOF && !current.precededByNewline && current.kind != .semicolon {
                        let strayStart = current.start
                        skipToNextStatementBoundary()
                        let stray = String(sliceText(from: strayStart, to: previousEndIndex).prefix(80))
                        if !stray.isEmpty {
                            appendIssue(ModifierResolutionIssue(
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

        // MARK: - Expression Parsing (Strict Nesting Depth, AST Height & Node Budget)

        private struct ParsedExpr {
            let expr: ModifierExpr
            let height: Int
        }

        mutating func parseStandaloneExpression() -> ModifierExpr? {
            parseExpression()?.expr
        }

        private mutating func checkHeight(_ height: Int) -> Bool {
            guard height <= ModifierSyntaxParser.maxNestingDepth else {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippetAtCurrent(),
                    message: "Modifier expression exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — aborted.",
                    hint: "Simplify deeply nested expressions in style=\"...\"."
                ))
                return false
            }
            return true
        }

        private mutating func parseExpression() -> ParsedExpr? {
            guard !didReportNodeBudgetExceeded else { return nil }
            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippetAtCurrent(),
                    message: "Modifier expression exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — aborted.",
                    hint: "Simplify deeply nested expressions in style=\"...\"."
                ))
                return nil
            }
            return parseRangeExpression()
        }

        private mutating func parseRangeExpression() -> ParsedExpr? {
            // Prefix range: `...5`, `...-1`, `..<5`
            if case .op(let op) = current.kind, op == "..." || op == "..<" {
                advance()
                guard let rhs = parseUnaryExpression() else { return nil }
                let height = rhs.height + 1
                guard checkHeight(height), consumeASTNode() else { return nil }
                return ParsedExpr(expr: .prefix(op: op, operand: rhs.expr), height: height)
            }

            guard let lhs = parseUnaryExpression() else { return nil }

            // Infix or postfix range: `2...5`, `1..<10`, `5...`
            if case .op(let op) = current.kind, op == "..." || op == "..<" {
                advance()
                if canStartUnaryExpression(current.kind) && !current.precededByNewline {
                    guard let rhs = parseUnaryExpression() else { return nil }
                    let height = max(lhs.height, rhs.height) + 1
                    guard checkHeight(height), consumeASTNode() else { return nil }
                    return ParsedExpr(expr: .infix(lhs: lhs.expr, op: op, rhs: rhs.expr), height: height)
                }
                if op == "..." {
                    let height = lhs.height + 1
                    guard checkHeight(height), consumeASTNode() else { return nil }
                    return ParsedExpr(expr: .postfix(operand: lhs.expr, op: "..."), height: height)
                }
                return nil
            }

            return lhs
        }

        private func canStartUnaryExpression(_ kind: Token.Kind) -> Bool {
            switch kind {
            case .dot, .colon, .identifier, .integer, .float, .angleDegrees, .cssHexColor,
                 .string, .interpolatedString, .leftParen, .leftBracket, .backslash:
                return true
            case .op("+"), .op("-"):
                return true
            default:
                return false
            }
        }

        private mutating func parseUnaryExpression() -> ParsedExpr? {
            if case .op(let op) = current.kind, op == "-" || op == "+" {
                advance()
                guard let operand = parsePostfixExpression() else { return nil }
                let height = operand.height + 1
                guard checkHeight(height), consumeASTNode() else { return nil }
                return ParsedExpr(expr: .prefix(op: op, operand: operand.expr), height: height)
            }
            return parsePostfixExpression()
        }

        private mutating func parsePostfixExpression() -> ParsedExpr? {
            guard var currentExpr = parsePrimaryExpression() else { return nil }

            let savedDepth = nestingDepth
            defer { nestingDepth = savedDepth }

            var steps = 0
            while !isAtEOF && !didReportNodeBudgetExceeded {
                let isDot = current.kind == .dot
                let isCall = current.kind == .leftParen && !current.precededByNewline
                guard isDot || isCall else { break }

                if steps >= ModifierSyntaxParser.maxArgumentChainSteps {
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippetAtCurrent(),
                        message: "Modifier argument expression exceeded maximum chain length of \(ModifierSyntaxParser.maxArgumentChainSteps) — aborted.",
                        hint: "Simplify deeply chained argument expressions in style=\"...\"."
                    ))
                    return nil
                }

                // Count every postfix step toward global nesting depth so nested calls
                // cannot multiply AST depth beyond `maxNestingDepth`.
                guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippetAtCurrent(),
                        message: "Modifier expression exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — aborted.",
                        hint: "Simplify deeply nested expressions in style=\"...\"."
                    ))
                    return nil
                }

                if isDot {
                    advance()
                    let memberName: String
                    switch current.kind {
                    case .identifier(let name, _):
                        advance()
                        memberName = name
                    case .integer(_, let raw):
                        advance()
                        memberName = raw
                    default:
                        return nil
                    }
                    let nextHeight = currentExpr.height + 1
                    guard checkHeight(nextHeight), consumeASTNode() else { return nil }
                    currentExpr = ParsedExpr(
                        expr: .member(base: currentExpr.expr, name: memberName),
                        height: nextHeight
                    )
                    nestingDepth += 1
                    steps += 1
                } else {
                    guard let argList = parseArgumentListWithHeight() else {
                        return nil
                    }
                    if current.kind == .leftBrace && !current.precededByNewline {
                        skipTrailingClosures()
                        return nil
                    }
                    let nextHeight = max(currentExpr.height, argList.maxHeight) + 1
                    guard checkHeight(nextHeight), consumeASTNode() else { return nil }
                    currentExpr = ParsedExpr(
                        expr: .call(ModifierCall(callee: currentExpr.expr, arguments: argList.args)),
                        height: nextHeight
                    )
                    nestingDepth += 1
                    steps += 1
                }
            }

            // Support CSS percentage suffix on numeric literals (e.g. `80%`, `12.5%` in `hsl(210, 80%, 50%)`).
            if case .op("%") = current.kind,
               !current.precededByNewline,
               Self.isNumericLiteralExpr(currentExpr.expr)
            {
                advance()
                let nextHeight = currentExpr.height + 1
                guard checkHeight(nextHeight), consumeASTNode() else { return nil }
                currentExpr = ParsedExpr(
                    expr: .postfix(operand: currentExpr.expr, op: "%"),
                    height: nextHeight
                )
            }

            return didReportNodeBudgetExceeded ? nil : currentExpr
        }

        private static func isNumericLiteralExpr(_ expr: ModifierExpr) -> Bool {
            switch expr {
            case .integer, .float:
                return true
            default:
                return false
            }
        }

        private mutating func parsePrimaryExpression() -> ParsedExpr? {
            switch current.kind {
            case .dot:
                advance()
                guard case .identifier(let memberName, _) = current.kind else {
                    return nil
                }
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .member(base: nil, name: memberName), height: 1)

            case .colon:
                let nextTok = peek()
                guard case .identifier(let slotName, _) = nextTok.kind,
                      !slotName.isEmpty,
                      !slotName.hasPrefix("$"),
                      !nextTok.precededByNewline,
                      current.end == nextTok.start
                else {
                    return nil
                }
                advance() // ':'
                advance() // slot identifier
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .slot(slotName), height: 1)

            case .identifier(let text, let escaped):
                if !escaped,
                   text == "attr",
                   peek().kind == .leftParen,
                   !peek().precededByNewline
                {
                    return parseAttrExpression()
                }
                advance()
                guard consumeASTNode() else { return nil }
                if !escaped {
                    switch text {
                    case "true":
                        return ParsedExpr(expr: .bool(true), height: 1)
                    case "false":
                        return ParsedExpr(expr: .bool(false), height: 1)
                    case "nil":
                        return ParsedExpr(expr: .nil, height: 1)
                    default:
                        break
                    }
                }
                return ParsedExpr(expr: .identifier(text), height: 1)

            case .integer(let value, let raw):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .integer(value, raw: raw), height: 1)

            case .float(let value, let raw):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .float(value, raw: raw), height: 1)

            case .angleDegrees(let value, let raw):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .angleDegrees(value, raw: raw), height: 1)

            case .cssHexColor(let hex):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .cssColor(hex), height: 1)

            case .string(let value, let raw):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .string(value, raw: raw), height: 1)

            case .interpolatedString(let raw):
                advance()
                guard consumeASTNode() else { return nil }
                return ParsedExpr(expr: .interpolatedString(raw: raw), height: 1)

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

        private mutating func parseAttrExpression() -> ParsedExpr? {
            let attrStart = current.start
            advance() // 'attr'
            guard current.kind == .leftParen else { return nil }
            advance() // '('

            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: "attr(...)",
                    message: "attr() expression exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — skipped.",
                    hint: "Simplify deeply nested attr() expressions in style=\"...\"."
                ))
                skipToClosingParen()
                return nil
            }
            guard consumeASTNode() else {
                skipToClosingParen()
                return nil
            }
            nestingDepth += 1
            defer { nestingDepth -= 1 }

            guard case .identifier(let firstPart, _) = current.kind,
                  !firstPart.isEmpty,
                  !firstPart.hasPrefix("$")
            else {
                let bad = snippetAtCurrent()
                skipToClosingParen()
                let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippet.isEmpty ? bad : snippet,
                    message: "Expected attribute name in '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                    hint: "Provide a valid attribute name as the first argument to attr(...)."
                ))
                return nil
            }

            var attrName = firstPart
            var lastEnd = current.end
            advance()

            // Support hyphenated attribute names (e.g. `font-size`, `aria-label`, `data-item-2`)
            // when `-` and the next segment are contiguous without whitespace.
            segmentLoop: while current.kind == .op("-"),
                               current.start == lastEnd,
                               !current.precededByNewline
            {
                let nextTok = peek()
                guard nextTok.start == current.end, !nextTok.precededByNewline else {
                    break segmentLoop
                }
                switch nextTok.kind {
                case .identifier(let seg, _) where !seg.isEmpty && !seg.hasPrefix("$"):
                    advance() // '-'
                    lastEnd = nextTok.end
                    advance() // segment
                    attrName.append("-")
                    attrName.append(seg)
                case .integer(_, let raw) where !raw.isEmpty:
                    advance() // '-'
                    lastEnd = nextTok.end
                    advance() // segment
                    attrName.append("-")
                    attrName.append(raw)
                default:
                    break segmentLoop
                }
            }

            // Optional `type(<attrType>)`
            var typeHint: ModifierAttrType?
            if case .identifier("type", escaped: false) = current.kind,
               peek().kind == .leftParen,
               !peek().precededByNewline
            {
                advance() // 'type'
                advance() // '('

                guard case .op("<") = current.kind else {
                    let bad = snippetAtCurrent()
                    skipToClosingParen() // close type(
                    skipToClosingParen() // close attr(
                    let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet.isEmpty ? bad : snippet,
                        message: "Invalid type() syntax in '\(snippet.isEmpty ? "attr(...)" : snippet)' — expected '<type>'.",
                        hint: "Use type(<string>), type(<number>), type(<integer>), type(<length>), type(<angle>), type(<color>), type(<url>), or type(<boolean>)."
                    ))
                    return nil
                }
                advance() // '<'

                guard case .identifier(let rawType, _) = current.kind else {
                    let bad = snippetAtCurrent()
                    skipToClosingParen() // close type(
                    skipToClosingParen() // close attr(
                    let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet.isEmpty ? bad : snippet,
                        message: "Expected type name inside type(<...>) in '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                        hint: "Use type(<string>), type(<number>), type(<integer>), type(<length>), type(<angle>), type(<color>), type(<url>), or type(<boolean>)."
                    ))
                    return nil
                }
                advance() // rawType

                guard case .op(">") = current.kind else {
                    let bad = snippetAtCurrent()
                    skipToClosingParen() // close type(
                    skipToClosingParen() // close attr(
                    let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet.isEmpty ? bad : snippet,
                        message: "Missing '>' in type(<\(rawType)>) inside '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                        hint: "Close the type hint with '>' (e.g., type(<length>))."
                    ))
                    return nil
                }
                advance() // '>'

                guard current.kind == .rightParen else {
                    let bad = snippetAtCurrent()
                    skipToClosingParen() // close type(
                    skipToClosingParen() // close attr(
                    let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet.isEmpty ? bad : snippet,
                        message: "Expected ')' after type(<\(rawType)>) in '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                        hint: "Close type(<...>) with ')'."
                    ))
                    return nil
                }
                advance() // ')' of type(...)

                guard let parsedType = ModifierAttrType(rawValue: rawType) else {
                    skipToClosingParen() // close attr(
                    let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippet.isEmpty ? rawType : snippet,
                        message: "Unsupported attr() type hint '<\(rawType)>' in '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                        hint: "Supported attr() types are: string, number, integer, length, angle, color, url, boolean."
                    ))
                    return nil
                }
                typeHint = parsedType
            }

            // Optional `, <fallbackExpr>`
            var fallbackExpr: ModifierExpr?
            var fallbackHeight = 0
            if current.kind == .comma {
                advance() // ','
                let issuesBefore = issues.count + suppressedIssueCount
                guard let parsedFallback = parseExpression() else {
                    if issues.count + suppressedIssueCount == issuesBefore {
                        let bad = snippetAtCurrent()
                        skipToClosingParen()
                        let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                        appendIssue(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: snippet.isEmpty ? bad : snippet,
                            message: "Malformed fallback expression in '\(snippet.isEmpty ? "attr(...)" : snippet)' — skipped.",
                            hint: "Provide a valid fallback expression after ',' in attr(\(attrName), <fallback>)."
                        ))
                    } else {
                        skipToClosingParen()
                    }
                    return nil
                }
                fallbackExpr = parsedFallback.expr
                fallbackHeight = parsedFallback.height
            }

            guard current.kind == .rightParen else {
                let unexpected = snippetAtCurrent()
                skipToClosingParen()
                let snippet = String(sliceText(from: attrStart, to: previousEndIndex).prefix(80))
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippet.isEmpty ? unexpected : snippet,
                    message: "Unexpected token '\(unexpected)' in '\(snippet.isEmpty ? "attr(...)" : snippet)' — expected ')'.",
                    hint: "Close attr(...) with ')'."
                ))
                return nil
            }
            advance() // ')'

            let height = fallbackHeight + 1
            guard checkHeight(height) else { return nil }
            return ParsedExpr(
                expr: .attr(name: attrName, typeHint: typeHint, fallback: fallbackExpr),
                height: height
            )
        }

        private mutating func parseKeyPathExpression() -> ParsedExpr? {
            advance() // '\'
            var root: String?
            if case .identifier(let rootName, _) = current.kind {
                root = rootName
                advance()
            }
            var components: [String] = []
            while current.kind == .dot {
                if components.count >= ModifierSyntaxParser.maxArgumentChainSteps {
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: snippetAtCurrent(),
                        message: "Key path exceeded maximum component depth of \(ModifierSyntaxParser.maxArgumentChainSteps) — aborted.",
                        hint: "Simplify deeply chained key paths in style=\"...\"."
                    ))
                    return nil
                }
                advance()
                guard case .identifier(let comp, _) = current.kind else {
                    return nil
                }
                components.append(comp)
                advance()
            }
            guard !components.isEmpty else { return nil }
            guard consumeASTNode() else { return nil }
            return ParsedExpr(expr: .keyPath(root: root, components: components), height: 1)
        }

        private mutating func parseArrayLiteral() -> ParsedExpr? {
            guard current.kind == .leftBracket else { return nil }
            let arrayStart = current.start
            advance() // '['

            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: "[...]",
                    message: "Array literal exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — skipped.",
                    hint: "Simplify deeply nested array literals in style=\"...\"."
                ))
                skipToClosingBracket()
                return nil
            }
            guard consumeASTNode() else {
                skipToClosingBracket()
                return nil
            }
            nestingDepth += 1
            defer { nestingDepth -= 1 }

            var elements: [ModifierExpr] = []
            var maxChildHeight = 0
            while !isAtEOF && current.kind != .rightBracket {
                let issuesBefore = issues.count + suppressedIssueCount
                guard let element = parseExpression() else {
                    if issues.count + suppressedIssueCount == issuesBefore {
                        let bad = snippetAtCurrent()
                        appendIssue(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: bad,
                            message: "Invalid element '\(bad)' in array literal — skipped.",
                            hint: "Provide valid comma-separated expressions inside '[...]'."
                        ))
                    }
                    skipToClosingBracket()
                    return nil
                }
                elements.append(element.expr)
                if element.height > maxChildHeight {
                    maxChildHeight = element.height
                }

                if current.kind == .comma {
                    advance()
                } else if current.kind != .rightBracket && !isAtEOF {
                    let bad = snippetAtCurrent()
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: bad,
                        message: "Unexpected token '\(bad)' in array literal — expected ',' or ']'.",
                        hint: "Separate array elements with ',' and close with ']'."
                    ))
                    skipToClosingBracket()
                    return nil
                }
            }

            guard current.kind == .rightBracket else {
                let snippet = String(sliceText(from: arrayStart, to: previousEndIndex).prefix(80))
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippet,
                    message: "Unterminated array literal '\(snippet)' — missing closing ']'.",
                    hint: "Close every '[' array literal with a matching ']'."
                ))
                return nil
            }
            advance() // ']'
            let height = maxChildHeight + 1
            guard checkHeight(height) else { return nil }
            return ParsedExpr(expr: .array(elements), height: height)
        }

        private mutating func parseParenthesizedOrTupleExpression() -> ParsedExpr? {
            guard let argList = parseArgumentListWithHeight() else { return nil }
            if argList.args.count == 1 && argList.args[0].label == nil {
                return ParsedExpr(expr: argList.args[0].expression, height: argList.maxHeight)
            }
            let height = argList.maxHeight + 1
            guard checkHeight(height), consumeASTNode() else { return nil }
            return ParsedExpr(expr: .tuple(argList.args), height: height)
        }

        private mutating func parseArgumentList() -> [ModifierArgument]? {
            parseArgumentListWithHeight()?.args
        }

        /// Parses a parenthesized argument or tuple list `( ... )`.
        ///
        /// Returns `nil` (after emitting `FYRE-MOD-004` and recovering to the matching `)` if present)
        /// on nesting/budget overflow, malformed arguments, unexpected trailing tokens between arguments,
        /// missing commas, exceeding `maxArgumentChainSteps` arguments, or a missing closing `)`.
        private mutating func parseArgumentListWithHeight() -> (args: [ModifierArgument], maxHeight: Int)? {
            guard current.kind == .leftParen else { return nil }
            let listStart = current.start
            advance() // '('

            guard nestingDepth < ModifierSyntaxParser.maxNestingDepth else {
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: "(...)",
                    message: "Modifier argument list exceeded maximum nesting depth of \(ModifierSyntaxParser.maxNestingDepth) — skipped.",
                    hint: "Simplify deeply nested arguments in style=\"...\"."
                ))
                skipToClosingParen()
                return nil
            }
            nestingDepth += 1
            defer { nestingDepth -= 1 }

            var args: [ModifierArgument] = []
            var maxChildHeight = 0

            while !isAtEOF && current.kind != .rightParen {
                if args.count >= ModifierSyntaxParser.maxArgumentChainSteps {
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: String(sliceText(from: listStart, to: previousEndIndex).prefix(80)),
                        message: "Modifier argument list exceeded maximum of \(ModifierSyntaxParser.maxArgumentChainSteps) arguments — skipped.",
                        hint: "Pass at most \(ModifierSyntaxParser.maxArgumentChainSteps) arguments to a modifier call."
                    ))
                    skipToClosingParen()
                    return nil
                }

                var label: String?
                if case .identifier(let candidateLabel, _) = current.kind, peek().kind == .colon {
                    label = candidateLabel
                    advance() // label
                    advance() // ':'
                }

                let issuesBefore = issues.count + suppressedIssueCount
                guard let parsedExpr = parseExpression() else {
                    if issues.count + suppressedIssueCount == issuesBefore {
                        let badStart = current.start
                        skipToClosingParen()
                        let rawSnippet = String(sliceText(from: listStart, to: previousEndIndex).prefix(80))
                        let badToken = String(sliceText(from: badStart, to: previousEndIndex).prefix(40))
                        appendIssue(ModifierResolutionIssue(
                            code: "FYRE-MOD-004",
                            name: "style",
                            rawSyntax: rawSnippet.isEmpty ? badToken : rawSnippet,
                            message: "Malformed argument in '\(rawSnippet.isEmpty ? badToken : rawSnippet)' — skipped.",
                            hint: "Provide valid SwiftUI modifier arguments separated by ','."
                        ))
                    } else {
                        skipToClosingParen()
                    }
                    return nil
                }

                args.append(ModifierArgument(label: label, expression: parsedExpr.expr))
                if parsedExpr.height > maxChildHeight {
                    maxChildHeight = parsedExpr.height
                }

                if current.kind == .comma {
                    advance()
                } else if current.kind != .rightParen && !isAtEOF {
                    let unexpectedToken = snippetAtCurrent()
                    skipToClosingParen()
                    let fullSnippet = String(sliceText(from: listStart, to: previousEndIndex).prefix(80))
                    appendIssue(ModifierResolutionIssue(
                        code: "FYRE-MOD-004",
                        name: "style",
                        rawSyntax: fullSnippet.isEmpty ? unexpectedToken : fullSnippet,
                        message: "Unexpected token '\(unexpectedToken)' in argument list '\(fullSnippet)' — expected ',' or ')'.",
                        hint: "Separate arguments with ',' and avoid unsupported operators inside modifier arguments."
                    ))
                    return nil
                }
            }

            guard current.kind == .rightParen else {
                let snippet = String(sliceText(from: listStart, to: previousEndIndex).prefix(80))
                appendIssue(ModifierResolutionIssue(
                    code: "FYRE-MOD-004",
                    name: "style",
                    rawSyntax: snippet,
                    message: "Unterminated argument list '\(snippet)' — missing closing ')'.",
                    hint: "Close every '(' argument list with a matching ')'."
                ))
                return nil
            }
            advance() // ')'
            return (args, maxChildHeight)
        }

        // MARK: - Error Recovery & Skipping Helpers

        /// Skips tokens until the closing `)` matching an already-consumed `(` (or EOF).
        private mutating func skipToClosingParen() {
            var parenDepth = 1
            var braceDepth = 0
            while !isAtEOF && parenDepth > 0 {
                switch current.kind {
                case .leftBrace:
                    braceDepth += 1
                case .rightBrace:
                    if braceDepth > 0 { braceDepth -= 1 }
                case .leftParen:
                    if braceDepth == 0 { parenDepth += 1 }
                case .rightParen:
                    if braceDepth == 0 { parenDepth -= 1 }
                default:
                    break
                }
                advance()
            }
        }

        /// Skips tokens until the closing `]` matching an already-consumed `[` (stopping
        /// before an unmatched enclosing `)` at depth 0 so outer call recovery stays aligned).
        private mutating func skipToClosingBracket() {
            var bracketDepth = 1
            var parenDepth = 0
            var braceDepth = 0
            while !isAtEOF && bracketDepth > 0 {
                switch current.kind {
                case .leftBracket:
                    bracketDepth += 1
                case .rightBracket:
                    bracketDepth -= 1
                case .leftParen:
                    parenDepth += 1
                case .rightParen:
                    if parenDepth == 0 && braceDepth == 0 {
                        // Do not consume an outer call's closing `)`.
                        return
                    }
                    if parenDepth > 0 { parenDepth -= 1 }
                case .leftBrace:
                    braceDepth += 1
                case .rightBrace:
                    if braceDepth > 0 { braceDepth -= 1 }
                default:
                    break
                }
                advance()
            }
        }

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
            // Consume statement/declaration tokens through any balanced `{ ... }`, `( ... )`, `[ ... ]`
            // blocks (including Allman-style `{` on the next line and `else`/`catch`/`while` continuations).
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
                        // Allow `else { ... }`, `catch { ... }`, or `repeat { ... } while ...` after `}`
                        if case .identifier(let nextKw, escaped: false) = current.kind,
                           nextKw == "else" || nextKw == "catch" || nextKw == "while"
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
                    // Stop at newline UNLESS the next line begins an Allman-style `{` block
                    // belonging to this statement/declaration (e.g. `if false\n{\n opacity(0)\n}`).
                    if current.precededByNewline && current.kind != .leftBrace {
                        return
                    }
                }
            }
        }

        private mutating func skipToNextStatementBoundary() {
            let startPos = pos
            var braceDepth = 0
            var parenDepth = 0
            var bracketDepth = 0
            var sawBrace = false

            while !isAtEOF {
                if pos > startPos && braceDepth == 0 && parenDepth == 0 && bracketDepth == 0 {
                    if current.kind == .semicolon {
                        advance()
                        return
                    }
                    if sawBrace {
                        if case .identifier(let nextKw, escaped: false) = current.kind,
                           nextKw == "else" || nextKw == "catch" || nextKw == "while"
                        {
                            sawBrace = false
                        } else {
                            return
                        }
                    } else if current.precededByNewline && current.kind != .leftBrace {
                        return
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
            }
        }
    }
}
