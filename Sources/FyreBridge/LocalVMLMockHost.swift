import Foundation
import Synchronization

/// Error raised by ``LocalVMLParser`` when a VML document cannot be parsed as valid XML.
public enum LocalVMLParseError: Error, Sendable, Equatable, CustomStringConvertible {
    case emptyInput
    case invalidUTF8
    case xmlParseError(message: String, line: Int, column: Int)
    case missingRootElement

    public var description: String {
        switch self {
        case .emptyInput:
            return "VML input is empty."
        case .invalidUTF8:
            return "VML input could not be encoded as UTF-8."
        case let .xmlParseError(message, line, column):
            return "VML XML parse error at line \(line), column \(column): \(message)"
        case .missingRootElement:
            return "VML document did not contain a root element."
        }
    }
}

/// Errors raised by ``LocalVMLMockHost`` lifecycle operations.
public enum LocalVMLHostError: Error, Sendable, Equatable, CustomStringConvertible {
    case hostShutDown

    public var description: String {
        switch self {
        case .hostShutDown:
            return "LocalVMLMockHost has been shut down; call start() before creating new tabs."
        }
    }
}

/// Strict case-sensitive XML parser that converts VML markup into a ``FyreSubtreeNode`` document tree.
public enum LocalVMLParser {
    /// Parses a VML XML string into a `.document` root ``FyreSubtreeNode``.
    ///
    /// Preserves exact casing for all tag names and attribute keys, and infers initial
    /// ``FyreControlState`` for built-in SwiftUI/VML form controls.
    public static func parse(_ vml: String, startingNodeID: inout FyreNodeID) throws -> FyreSubtreeNode {
        var nextID = startingNodeID
        let root = try parseInternal(vml, nextID: &nextID, allowZeroRelativeIDs: false)
        startingNodeID = nextID
        return root
    }

    /// Internal fast path that parses VML using 0-based relative IDs and returns the exact node count
    /// so `LocalVMLMockHost` can remap into a reserved non-zero ID range outside the host lock.
    fileprivate static func parseRelative(_ vml: String) throws -> (root: FyreSubtreeNode, nodeCount: UInt64) {
        var count: FyreNodeID = 0
        let root = try parseInternal(vml, nextID: &count, allowZeroRelativeIDs: true)
        return (root, count)
    }

    private static func parseInternal(
        _ vml: String,
        nextID: inout FyreNodeID,
        allowZeroRelativeIDs: Bool
    ) throws -> FyreSubtreeNode {
        if vml.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
            throw LocalVMLParseError.emptyInput
        }
        var data = Data(vml.utf8)
        switch inspectPrologAndDetectDisallowedDTD(in: data) {
        case let .failure(dtdError):
            throw dtdError
        case let .success(safeDoctypeRange):
            if let safeDoctypeRange {
                data.withUnsafeMutableBytes { rawBuffer in
                    guard rawBuffer.baseAddress != nil else { return }
                    let bytes = rawBuffer.bindMemory(to: UInt8.self)
                    for idx in safeDoctypeRange {
                        if bytes[idx] != 0x0A && bytes[idx] != 0x0D {
                            bytes[idx] = 0x20
                        }
                    }
                }
            }
        }

        var localNextID = nextID
        let documentID: FyreNodeID
        if allowZeroRelativeIDs {
            documentID = localNextID
            localNextID &+= 1
        } else {
            documentID = localNextID == 0 ? 1 : localNextID
            localNextID = documentID == UInt64.max ? 1 : documentID &+ 1
        }

        let delegate = ParserDelegate(nextID: localNextID, allowZeroRelativeIDs: allowZeroRelativeIDs)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate

        let succeeded = parser.parse()
        if !succeeded {
            if let error = delegate.parseError {
                throw error
            }
            let message = parser.parserError?.localizedDescription ?? "Unknown XML parser error"
            throw LocalVMLParseError.xmlParseError(
                message: message,
                line: parser.lineNumber,
                column: parser.columnNumber
            )
        }

        let topLevelChildren = delegate.topLevelNodes
        guard topLevelChildren.contains(where: { $0.kind == .element || $0.kind == .template }) else {
            throw LocalVMLParseError.missingRootElement
        }

        nextID = delegate.nextID
        return FyreSubtreeNode(
            id: documentID,
            kind: .document,
            children: topLevelChildren
        )
    }

    /// Validates the XML prolog and rejects all DTD/markup declarations (`<!DOCTYPE`, `<!ENTITY`,
    /// `<!ATTLIST`, `<!ELEMENT`, `<!NOTATION`, etc.) outside comments, CDATA sections, and processing
    /// instructions — EXCEPT for a single leading safe VML §3.1 doctype preamble of the exact form
    /// `<!doctype swiftui+vml>` or `<!doctype vml>` (case-insensitive, optional ASCII whitespace,
    /// no internal subset, no `SYSTEM`/`PUBLIC`, no quotes, no extra tokens).
    ///
    /// Returns the byte range of the single safe leading doctype (if present) so the caller can
    /// blank it out with spaces (preserving newlines for accurate parse-error line numbers) before
    /// invoking Foundation's `XMLParser`.
    private static func inspectPrologAndDetectDisallowedDTD(in data: Data) -> Result<Range<Int>?, LocalVMLParseError> {
        data.withUnsafeBytes { rawBuffer -> Result<Range<Int>?, LocalVMLParseError> in
            guard rawBuffer.baseAddress != nil else {
                return .success(nil)
            }
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            let count = bytes.count
            var i = 0
            var line = 1
            var col = 1
            var inProlog = true
            var sawSafeDoctype = false
            var safeDoctypeRange: Range<Int>?

            // Skip optional leading UTF-8 BOM (EF BB BF).
            if count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
                i = 3
            }

            func isASCIIWhitespace(_ byte: UInt8) -> Bool {
                byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
            }

            func asciiLowercase(_ byte: UInt8) -> UInt8 {
                (byte >= 0x41 && byte <= 0x5A) ? (byte + 0x20) : byte
            }

            func isASCIILetter(_ byte: UInt8) -> Bool {
                (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
            }

            func isASCIINameChar(_ byte: UInt8) -> Bool {
                isASCIILetter(byte)
                    || (byte >= 0x30 && byte <= 0x39)
                    || byte == 0x2B // '+'
                    || byte == 0x5F // '_'
                    || byte == 0x2D // '-'
            }

            func matchesASCII(_ prefix: StaticString, at index: Int) -> Bool {
                let length = prefix.utf8CodeUnitCount
                guard index + length <= count else { return false }
                return prefix.withUTF8Buffer { prefixBytes in
                    for k in 0..<length {
                        if bytes[index + k] != prefixBytes[k] {
                            return false
                        }
                    }
                    return true
                }
            }

            func matchesASCIICaseInsensitive(_ token: StaticString, in range: Range<Int>) -> Bool {
                let length = token.utf8CodeUnitCount
                guard range.count == length, range.upperBound <= count else { return false }
                return token.withUTF8Buffer { tokenBytes in
                    for k in 0..<length {
                        if asciiLowercase(bytes[range.lowerBound + k]) != tokenBytes[k] {
                            return false
                        }
                    }
                    return true
                }
            }

            func matchSafeLeadingDoctype(at startIndex: Int) -> Range<Int>? {
                // Must start with `<!doctype` (case-insensitive) followed by ASCII whitespace.
                guard startIndex + 9 < count,
                      matchesASCIICaseInsensitive("<!doctype", in: startIndex..<(startIndex + 9))
                else {
                    return nil
                }
                var j = startIndex + 9
                guard j < count, isASCIIWhitespace(bytes[j]) else {
                    return nil
                }
                while j < count && isASCIIWhitespace(bytes[j]) {
                    j += 1
                }

                // Simple root name strictly matching `[A-Za-z][A-Za-z0-9+_-]*` and ONLY `swiftui+vml` or `vml`.
                let nameStart = j
                guard j < count, isASCIILetter(bytes[j]) else {
                    return nil
                }
                j += 1
                while j < count && isASCIINameChar(bytes[j]) {
                    j += 1
                }
                let nameRange = nameStart..<j
                guard matchesASCIICaseInsensitive("swiftui+vml", in: nameRange)
                    || matchesASCIICaseInsensitive("vml", in: nameRange)
                else {
                    return nil
                }

                // Optional ASCII whitespace followed immediately by `>` (no `[`, SYSTEM, PUBLIC, quotes, or extra tokens).
                while j < count && isASCIIWhitespace(bytes[j]) {
                    j += 1
                }
                guard j < count, bytes[j] == 0x3E else {
                    return nil
                }
                return startIndex..<(j + 1)
            }

            while i < count {
                if bytes[i] == 0x3C { // '<'
                    // Processing instructions (`<? ... ?>`) must be skipped BEFORE checking
                    // `<!--` / `<![CDATA[` so constructs like `<?pi <!-- ?>` cannot desync scanning.
                    if i + 1 < count && bytes[i + 1] == 0x3F {
                        let startLine = line
                        let startCol = col
                        i += 2
                        col += 2
                        var closed = false
                        while i < count {
                            if bytes[i] == 0x3F, i + 1 < count, bytes[i + 1] == 0x3E {
                                i += 2
                                col += 2
                                closed = true
                                break
                            }
                            if bytes[i] == 0x0A {
                                line += 1
                                col = 1
                            } else {
                                col += 1
                            }
                            i += 1
                        }
                        guard closed else {
                            return .failure(.xmlParseError(
                                message: "Unterminated XML processing instruction.",
                                line: startLine,
                                column: startCol
                            ))
                        }
                        continue
                    }

                    if matchesASCII("<!--", at: i) {
                        let startLine = line
                        let startCol = col
                        i += 4
                        col += 4
                        var closed = false
                        while i < count {
                            if matchesASCII("-->", at: i) {
                                i += 3
                                col += 3
                                closed = true
                                break
                            }
                            if bytes[i] == 0x0A {
                                line += 1
                                col = 1
                            } else {
                                col += 1
                            }
                            i += 1
                        }
                        guard closed else {
                            return .failure(.xmlParseError(
                                message: "Unterminated XML comment.",
                                line: startLine,
                                column: startCol
                            ))
                        }
                        continue
                    }

                    if matchesASCII("<![CDATA[", at: i) {
                        inProlog = false
                        let startLine = line
                        let startCol = col
                        i += 9
                        col += 9
                        var closed = false
                        while i < count {
                            if matchesASCII("]]>", at: i) {
                                i += 3
                                col += 3
                                closed = true
                                break
                            }
                            if bytes[i] == 0x0A {
                                line += 1
                                col = 1
                            } else {
                                col += 1
                            }
                            i += 1
                        }
                        guard closed else {
                            return .failure(.xmlParseError(
                                message: "Unterminated CDATA section.",
                                line: startLine,
                                column: startCol
                            ))
                        }
                        continue
                    }

                    // Any remaining `<!` outside comments, CDATA, and PIs is a DTD/markup declaration.
                    // Only a single leading safe `<!doctype swiftui+vml>` / `<!doctype vml>` is permitted.
                    if i + 1 < count && bytes[i + 1] == 0x21 {
                        if inProlog, !sawSafeDoctype, let range = matchSafeLeadingDoctype(at: i) {
                            for idx in range {
                                if bytes[idx] == 0x0A {
                                    line += 1
                                    col = 1
                                } else {
                                    col += 1
                                }
                            }
                            i = range.upperBound
                            safeDoctypeRange = range
                            sawSafeDoctype = true
                            continue
                        }
                        return .failure(.xmlParseError(
                            message: "DTD and markup declarations are not permitted in VML.",
                            line: line,
                            column: col
                        ))
                    }

                    // Encountered an opening/closing element tag: prolog has ended.
                    inProlog = false
                } else if !isASCIIWhitespace(bytes[i]) {
                    inProlog = false
                }

                if bytes[i] == 0x0A {
                    line += 1
                    col = 1
                } else {
                    col += 1
                }
                i += 1
            }
            return .success(safeDoctypeRange)
        }
    }

    /// Evaluates an HTML/VML boolean attribute using the exact same case-sensitive rule
    /// as `FyreNode.boolAttribute`: absent is `false`; present is `true` unless equal to `"false"`.
    fileprivate static func boolAttributeValue(_ raw: String?) -> Bool {
        raw.map { $0 != "false" } ?? false
    }

    fileprivate static func inferControlState(tagName: String, attributes: [String: String]) -> FyreControlState {
        switch tagName {
        case "TextField", "SecureField", "TextEditor":
            let value = attributes["value"] ?? attributes["text"] ?? ""
            let selectionStart = attributes["selectionStart"].flatMap(Int.init)
            let selectionEnd = attributes["selectionEnd"].flatMap(Int.init)
            return .text(value: value, selectionStart: selectionStart, selectionEnd: selectionEnd)

        case "Toggle":
            let isChecked = boolAttributeValue(attributes["isOn"] ?? attributes["checked"])
            return .checked(isChecked)

        case "DisclosureGroup":
            let isExpanded = boolAttributeValue(attributes["isExpanded"])
            return .checked(isExpanded)

        case "Slider", "Stepper":
            let value = attributes["value"].flatMap(parseFiniteDecimalDouble) ?? 0
            let minValue = (attributes["min"] ?? attributes["lowerBound"]).flatMap(parseFiniteDecimalDouble)
            let maxValue = (attributes["max"] ?? attributes["upperBound"]).flatMap(parseFiniteDecimalDouble)
            let stepValue = attributes["step"].flatMap(parseFiniteDecimalDouble)
            return .numeric(value: value, min: minValue, max: maxValue, step: stepValue)

        case "Picker", "TabView":
            if let rawValues = attributes["values"] {
                let parsed = parseCommaSeparatedList(rawValues)
                return .selection(values: parsed)
            }
            if let single = attributes["selection"] ?? attributes["value"] {
                if single.isEmpty {
                    return .selection(values: [])
                }
                if boolAttributeValue(attributes["multiple"]) {
                    return .selection(values: parseCommaSeparatedList(single))
                }
                return .selection(values: [single])
            }
            return .selection(values: [])

        case "DatePicker":
            let iso = attributes["selection"] ?? attributes["value"] ?? attributes["date"] ?? ""
            return .date(iso8601: iso)

        case "MultiDatePicker":
            let raw = attributes["selection"]
                ?? attributes["values"]
                ?? attributes["value"]
                ?? attributes["dates"]
                ?? ""
            return .multiDate(iso8601Values: parseStringList(raw))

        case "ColorPicker":
            let css = attributes["selection"] ?? attributes["value"] ?? attributes["color"] ?? ""
            return .color(cssValue: css)

        default:
            return .none
        }
    }

    fileprivate static func inferInteractionStates(
        attributes: [String: String],
        controlState: FyreControlState
    ) -> FyreInteractionStates {
        var states: FyreInteractionStates = []
        if boolAttributeValue(attributes["disabled"]) {
            states.insert(.disabled)
        }
        if case .checked(true) = controlState {
            states.insert(.checked)
        }
        return states
    }

    fileprivate static func parseFiniteDecimalDouble(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let unsigned: Substring
        if trimmed.hasPrefix("+") || trimmed.hasPrefix("-") {
            unsigned = trimmed.dropFirst()
        } else {
            unsigned = trimmed[...]
        }
        if unsigned.hasPrefix("0x") || unsigned.hasPrefix("0X") {
            return nil
        }
        guard let value = Double(trimmed), value.isFinite else {
            return nil
        }
        return value
    }

    fileprivate static func parseCommaSeparatedList(_ raw: String) -> [String] {
        guard !raw.isEmpty else {
            return []
        }
        return raw
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    fileprivate static func parseStringList(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }
        if trimmed.first == "[",
           let decoded = try? JSONDecoder().decode([String].self, from: Data(trimmed.utf8))
        {
            return decoded
        }
        return parseCommaSeparatedList(trimmed)
    }

    private final class ElementBuilder {
        let id: FyreNodeID
        let kind: FyreNodeKind
        let tagName: String
        let attributes: [String: String]
        let controlState: FyreControlState
        let interactionStates: FyreInteractionStates
        var children: [FyreSubtreeNode] = []
        var pendingText: String = ""
        var pendingTextPreserveWhitespace: Bool = false

        init(
            id: FyreNodeID,
            kind: FyreNodeKind,
            tagName: String,
            attributes: [String: String],
            controlState: FyreControlState,
            interactionStates: FyreInteractionStates
        ) {
            self.id = id
            self.kind = kind
            self.tagName = tagName
            self.attributes = attributes
            self.controlState = controlState
            self.interactionStates = interactionStates
        }

        func build() -> FyreSubtreeNode {
            FyreSubtreeNode(
                id: id,
                kind: kind,
                tagName: tagName,
                textValue: "",
                attributes: attributes,
                controlState: controlState,
                interactionStates: interactionStates,
                children: children
            )
        }
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var nextID: FyreNodeID
        let allowZeroRelativeIDs: Bool
        var topLevelNodes: [FyreSubtreeNode] = []
        var stack: [ElementBuilder] = []
        var parseError: LocalVMLParseError?
        var lastLineNumber: Int = 1
        var lastColumnNumber: Int = 1

        init(nextID: FyreNodeID, allowZeroRelativeIDs: Bool) {
            self.nextID = nextID
            self.allowZeroRelativeIDs = allowZeroRelativeIDs
        }

        private func allocateID() -> FyreNodeID {
            if allowZeroRelativeIDs {
                let id = nextID
                nextID &+= 1
                return id
            }
            let id = nextID == 0 ? 1 : nextID
            nextID = id == UInt64.max ? 1 : id &+ 1
            return id
        }

        private func recordParserPosition(_ parser: XMLParser) {
            lastLineNumber = parser.lineNumber
            lastColumnNumber = parser.columnNumber
        }

        private func flushPendingText() {
            guard let current = stack.last, !current.pendingText.isEmpty else {
                return
            }
            let text = current.pendingText
            let preserveWhitespace = current.pendingTextPreserveWhitespace
            current.pendingText = ""
            current.pendingTextPreserveWhitespace = false

            if !preserveWhitespace && text.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
                if text.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D }) {
                    return
                }
            }

            let textNode = FyreSubtreeNode(
                id: allocateID(),
                kind: .text,
                textValue: text
            )
            current.children.append(textNode)
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            recordParserPosition(parser)
            flushPendingText()

            let kind: FyreNodeKind = elementName == "template" ? .template : .element
            let controlState = LocalVMLParser.inferControlState(tagName: elementName, attributes: attributeDict)
            let interactionStates = LocalVMLParser.inferInteractionStates(
                attributes: attributeDict,
                controlState: controlState
            )
            let builder = ElementBuilder(
                id: allocateID(),
                kind: kind,
                tagName: elementName,
                attributes: attributeDict,
                controlState: controlState,
                interactionStates: interactionStates
            )
            stack.append(builder)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            let currentLine = parser.lineNumber
            let currentColumn = parser.columnNumber
            defer {
                lastLineNumber = currentLine
                lastColumnNumber = currentColumn
            }
            guard let current = stack.last else {
                return
            }
            // Numeric newline character references (`&#10;`, `&#x0A;`, `&#13;`, `&#x0D;`)
            // are delivered on the same source line with >= 5 columns consumed for a single
            // newline character, distinguishing intentional entities from literal indentation.
            if (string == "\n" || string == "\r"),
               currentLine == lastLineNumber,
               (currentColumn - lastColumnNumber) >= 5
            {
                current.pendingTextPreserveWhitespace = true
            }
            current.pendingText.append(string)
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            recordParserPosition(parser)
            guard let current = stack.last,
                  let text = String(data: CDATABlock, encoding: .utf8) else {
                return
            }
            if !text.isEmpty {
                current.pendingText.append(text)
                current.pendingTextPreserveWhitespace = true
            }
        }

        func parser(_ parser: XMLParser, foundComment comment: String) {
            recordParserPosition(parser)
            flushPendingText()
            let commentNode = FyreSubtreeNode(
                id: allocateID(),
                kind: .comment,
                textValue: comment
            )
            if let current = stack.last {
                current.children.append(commentNode)
            } else {
                topLevelNodes.append(commentNode)
            }
        }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            recordParserPosition(parser)
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            recordParserPosition(parser)
            flushPendingText()
            guard let finished = stack.popLast() else {
                return
            }
            let node = finished.build()
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                topLevelNodes.append(node)
            }
        }

        func parser(
            _ parser: XMLParser,
            foundInternalEntityDeclarationWithName name: String,
            value: String?
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD internal entity declaration '\(name)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundExternalEntityDeclarationWithName name: String,
            publicID: String?,
            systemID: String?
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD external entity declaration '\(name)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundUnparsedEntityDeclarationWithName name: String,
            publicID: String?,
            systemID: String?,
            notationName: String?
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD unparsed entity declaration '\(name)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundAttributeDeclarationWithName attributeName: String,
            forElement elementName: String,
            type: String?,
            defaultValue: String?
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD attribute list declaration '\(elementName).\(attributeName)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundElementDeclarationWithName elementName: String,
            model: String
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD element declaration '\(elementName)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundNotationDeclarationWithName name: String,
            publicID: String?,
            systemID: String?
        ) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: "DTD notation declaration '\(name)' is disallowed.",
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
            parser.abortParsing()
        }

        func parser(_ parser: XMLParser, parseErrorOccurred error: Error) {
            if parseError == nil {
                parseError = .xmlParseError(
                    message: error.localizedDescription,
                    line: parser.lineNumber,
                    column: parser.columnNumber
                )
            }
        }
    }
}

/// Strictly iterative, deterministic XML/VML serializer for ``FyreSubtreeNode`` trees.
public enum LocalVMLSerializer {
    private enum Frame {
        case visit(FyreSubtreeNode)
        case closeTag(String)
    }

    /// Serializes `node` into canonical VML/XML markup.
    ///
    /// Uses an explicit iterative stack (zero recursion) so trees of depth 2,000+ serialize
    /// safely without call-stack overflow. Escapes XML entities (`&`, `<`, `>`, `"`, `'`) in text
    /// and attribute values, sorts attribute keys lexicographically for deterministic disk-cache
    /// diffs, skips `.comment` and `.documentType` nodes, and unwraps `.document` / `.documentFragment`.
    public static func serialize(_ node: FyreSubtreeNode) -> String {
        var output = ""
        var stack: [Frame] = [.visit(node)]

        while let frame = stack.popLast() {
            switch frame {
            case let .closeTag(tagName):
                output.append("</")
                output.append(tagName)
                output.append(">")

            case let .visit(current):
                switch current.kind {
                case .document, .documentFragment:
                    for child in current.children.reversed() {
                        stack.append(.visit(child))
                    }

                case .comment, .documentType:
                    continue

                case .text:
                    appendEscapedText(current.textValue, to: &output)

                case .element, .template:
                    let tagName: String
                    if !current.tagName.isEmpty {
                        tagName = current.tagName
                    } else if current.kind == .template {
                        tagName = "template"
                    } else {
                        continue
                    }

                    output.append("<")
                    output.append(tagName)

                    if !current.attributes.isEmpty {
                        let sortedKeys = current.attributes.keys.sorted()
                        for key in sortedKeys {
                            guard let value = current.attributes[key] else { continue }
                            output.append(" ")
                            output.append(key)
                            output.append("=\"")
                            appendEscapedAttribute(value, to: &output)
                            output.append("\"")
                        }
                    }

                    let children = current.children
                    let hasSerializableChild = children.contains {
                        $0.kind != .comment && $0.kind != .documentType
                    }
                    if !hasSerializableChild {
                        output.append("/>")
                    } else {
                        output.append(">")
                        stack.append(.closeTag(tagName))
                        for child in children.reversed() {
                            stack.append(.visit(child))
                        }
                    }
                }
            }
        }

        return output
    }

    private static func appendEscapedText(_ text: String, to output: inout String) {
        let isPureNewlineWhitespace = !text.isEmpty
            && text.allSatisfy({ $0.isWhitespace || $0.isNewline })
            && text.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D })

        let needsEscaping = isPureNewlineWhitespace || text.utf8.contains { byte in
            byte == 0x26 || byte == 0x3C || byte == 0x3E || byte == 0x22 || byte == 0x27
        }
        guard needsEscaping else {
            output.append(text)
            return
        }

        for scalar in text.unicodeScalars {
            switch scalar {
            case "&":
                output.append("&amp;")
            case "<":
                output.append("&lt;")
            case ">":
                output.append("&gt;")
            case "\"":
                output.append("&quot;")
            case "'":
                output.append("&apos;")
            case "\n" where isPureNewlineWhitespace:
                output.append("&#10;")
            case "\r" where isPureNewlineWhitespace:
                output.append("&#13;")
            default:
                output.unicodeScalars.append(scalar)
            }
        }
    }

    private static func appendEscapedAttribute(_ value: String, to output: inout String) {
        let needsEscaping = value.utf8.contains { byte in
            byte == 0x26 || byte == 0x3C || byte == 0x3E || byte == 0x22 || byte == 0x27
                || byte == 0x0A || byte == 0x0D || byte == 0x09
        }
        guard needsEscaping else {
            output.append(value)
            return
        }

        for scalar in value.unicodeScalars {
            switch scalar {
            case "&":
                output.append("&amp;")
            case "<":
                output.append("&lt;")
            case ">":
                output.append("&gt;")
            case "\"":
                output.append("&quot;")
            case "'":
                output.append("&apos;")
            case "\n":
                output.append("&#10;")
            case "\r":
                output.append("&#13;")
            case "\t":
                output.append("&#9;")
            default:
                output.unicodeScalars.append(scalar)
            }
        }
    }
}

/// Tier 2 local VML mock host implementing ``FyreEngineHost`` with strict XML parsing,
/// route dispatch, per-tab session history, live mutation commits, and input reflection.
public final class LocalVMLMockHost: FyreEngineHost, Sendable {
    public typealias DynamicRouteHandler = @Sendable (URL) -> String
    public typealias NegotiatedRouteHandler = @Sendable (URL, String, FyreAcceptHeader) -> String
    public typealias InputHandler = @Sendable (LocalVMLMockHost, FyreTabID, FyreInputEvent) -> Void
    public typealias DialogResponseHandler = @Sendable (LocalVMLMockHost, UInt64, FyreDialogResponse) -> Void
    public typealias ClientProfileHandler = @Sendable (LocalVMLMockHost, FyreClientProfile) -> Void

    private enum DeliveryEvent: Sendable {
        case commit(RenderCommit)
        case navigation(FyreNavigationEvent)
        case dialog(FyreDialogRequest)
        case console(level: FyreConsoleLevel, message: String)
        case navigationFailure(tabID: FyreTabID, failure: FyreNavigationFailure)
        case connectionState(tabID: FyreTabID, state: FyreConnectionState)
        case fontFace(FyreFontFacePayload)

        var tabID: FyreTabID? {
            switch self {
            case let .commit(commit):
                return commit.tabID
            case let .navigation(event):
                return event.tabID
            case let .dialog(request):
                return request.tabID
            case .console, .fontFace:
                return nil
            case let .navigationFailure(tabID, _):
                return tabID
            case let .connectionState(tabID, _):
                return tabID
            }
        }
    }

    /// Ring-buffer FIFO queue that immediately nils dequeued slots, compacts oversized idle buffers,
    /// and returns purged/evicted elements so callers can release them outside `Mutex`.
    private struct DeliveryQueue: Sendable {
        private static let retainedIdleCapacity = 64

        private var storage: [DeliveryEvent?] = []
        private var head: Int = 0
        private var count: Int = 0

        mutating func enqueue(_ event: DeliveryEvent) {
            if count == storage.count {
                grow()
            }
            let tailIndex = (head + count) & (storage.count - 1)
            storage[tailIndex] = event
            count += 1
        }

        mutating func dequeue() -> DeliveryEvent? {
            guard count > 0 else {
                compactIfIdle()
                return nil
            }
            let event = storage[head]
            storage[head] = nil
            head = (head + 1) & (storage.count - 1)
            count -= 1
            if count == 0 {
                compactIfIdle()
            }
            return event
        }

        mutating func purge(where shouldPurge: (DeliveryEvent) -> Bool) -> [DeliveryEvent] {
            guard count > 0 else {
                return []
            }
            let capacity = storage.count
            let mask = capacity - 1
            var purged: [DeliveryEvent] = []
            var writeOffset = 0
            for readOffset in 0..<count {
                let readIndex = (head + readOffset) & mask
                guard let item = storage[readIndex] else { continue }
                if shouldPurge(item) {
                    purged.append(item)
                    storage[readIndex] = nil
                } else {
                    if writeOffset != readOffset {
                        let writeIndex = (head + writeOffset) & mask
                        storage[writeIndex] = item
                        storage[readIndex] = nil
                    }
                    writeOffset += 1
                }
            }
            count = writeOffset
            if count == 0 {
                compactIfIdle()
            }
            return purged
        }

        mutating func removeAllReturningEvicted() -> [DeliveryEvent?] {
            let evicted = storage
            storage = []
            head = 0
            count = 0
            return evicted
        }

        private mutating func compactIfIdle() {
            guard count == 0 else { return }
            head = 0
            if storage.count > Self.retainedIdleCapacity {
                storage.removeAll(keepingCapacity: false)
            }
        }

        private mutating func grow() {
            let oldCapacity = storage.count
            let newCapacity = oldCapacity == 0 ? 16 : oldCapacity * 2
            var next = [DeliveryEvent?](repeating: nil, count: newCapacity)
            if oldCapacity > 0 {
                let mask = oldCapacity - 1
                for index in 0..<count {
                    let sourceIndex = (head + index) & mask
                    next[index] = storage[sourceIndex]
                    storage[sourceIndex] = nil
                }
            }
            storage = next
            head = 0
        }
    }

    private struct NodeIDScan: Sendable {
        var maxFiniteID: FyreNodeID?
        var sawMaxValue: Bool = false
    }

    private struct HistoryEntry: Sendable {
        var url: URL
        var vml: String
        var key: String
        var title: String?
        var presentationHint: FyrePresentationHint?
    }

    private struct MutableSubtreeNode: Sendable {
        let id: FyreNodeID
        var parentID: FyreNodeID?
        var kind: FyreNodeKind
        var tagName: String
        var textValue: String
        var attributes: [String: String]
        var controlState: FyreControlState
        var interactionStates: FyreInteractionStates
        var resolvedStyleStatements: [String]?
        var childIDs: [FyreNodeID]

        mutating func applyControlState(_ state: FyreControlState) {
            controlState = state
            if case let .checked(isChecked) = state {
                if isChecked {
                    interactionStates.insert(.checked)
                } else {
                    interactionStates.remove(.checked)
                }
            }
        }

        mutating func setAttribute(_ name: String, value: String) {
            attributes[name] = value
            syncDerivedState(mutatedAttribute: name, isRemoval: false)
        }

        mutating func removeAttribute(_ name: String) {
            _ = attributes.removeValue(forKey: name)
            syncDerivedState(mutatedAttribute: name, isRemoval: true)
        }

        private mutating func syncDerivedState(mutatedAttribute name: String, isRemoval: Bool) {
            if name == "disabled" {
                if !isRemoval && LocalVMLParser.boolAttributeValue(attributes["disabled"]) {
                    interactionStates.insert(.disabled)
                } else {
                    interactionStates.remove(.disabled)
                }
            }

            switch controlState {
            case .none:
                return

            case let .text(curValue, selectionStart, selectionEnd):
                if name == "value" || name == "text" {
                    let nextText: String
                    if !isRemoval, let direct = attributes[name] {
                        nextText = direct
                    } else {
                        nextText = attributes["value"] ?? attributes["text"] ?? ""
                    }
                    let clampedStart = selectionStart.flatMap { ($0 >= 0 && $0 <= nextText.count) ? $0 : nil }
                    let clampedEnd = selectionEnd.flatMap { ($0 >= 0 && $0 <= nextText.count) ? $0 : nil }
                    controlState = .text(value: nextText, selectionStart: clampedStart, selectionEnd: clampedEnd)
                } else if name == "selectionStart" || name == "selectionEnd" {
                    let nextStart = attributes["selectionStart"]
                        .flatMap(Int.init)
                        .flatMap { ($0 >= 0 && $0 <= curValue.count) ? $0 : nil }
                    let nextEnd = attributes["selectionEnd"]
                        .flatMap(Int.init)
                        .flatMap { ($0 >= 0 && $0 <= curValue.count) ? $0 : nil }
                    controlState = .text(value: curValue, selectionStart: nextStart, selectionEnd: nextEnd)
                }

            case .checked:
                guard name == "isOn" || name == "checked" || name == "isExpanded" else {
                    return
                }
                let nextChecked: Bool
                if !isRemoval, let raw = attributes[name] {
                    nextChecked = LocalVMLParser.boolAttributeValue(raw)
                } else if attributes["isOn"] != nil {
                    nextChecked = LocalVMLParser.boolAttributeValue(attributes["isOn"])
                } else if attributes["checked"] != nil {
                    nextChecked = LocalVMLParser.boolAttributeValue(attributes["checked"])
                } else if attributes["isExpanded"] != nil {
                    nextChecked = LocalVMLParser.boolAttributeValue(attributes["isExpanded"])
                } else {
                    nextChecked = false
                }
                applyControlState(.checked(nextChecked))

            case let .numeric(curValue, curMin, curMax, curStep):
                switch name {
                case "value":
                    let nextValue: Double
                    if isRemoval {
                        nextValue = curMin ?? 0
                    } else if let parsed = attributes["value"].flatMap(LocalVMLParser.parseFiniteDecimalDouble) {
                        nextValue = parsed
                    } else {
                        return
                    }
                    controlState = .numeric(value: nextValue, min: curMin, max: curMax, step: curStep)

                case "min", "lowerBound":
                    let raw = (!isRemoval ? attributes[name] : nil)
                        ?? attributes["lowerBound"]
                        ?? attributes["min"]
                    let nextMin = raw.flatMap(LocalVMLParser.parseFiniteDecimalDouble)
                    controlState = .numeric(value: curValue, min: nextMin, max: curMax, step: curStep)

                case "max", "upperBound":
                    let raw = (!isRemoval ? attributes[name] : nil)
                        ?? attributes["upperBound"]
                        ?? attributes["max"]
                    let nextMax = raw.flatMap(LocalVMLParser.parseFiniteDecimalDouble)
                    controlState = .numeric(value: curValue, min: curMin, max: nextMax, step: curStep)

                case "step":
                    let nextStep = attributes["step"].flatMap(LocalVMLParser.parseFiniteDecimalDouble)
                    controlState = .numeric(value: curValue, min: curMin, max: curMax, step: nextStep)

                default:
                    return
                }

            case .selection:
                guard name == "selection" || name == "value" || name == "values" || name == "multiple" else {
                    return
                }
                let isMultiple = LocalVMLParser.boolAttributeValue(attributes["multiple"])
                let nextValues: [String]
                if name == "values", let rawValues = attributes["values"] {
                    nextValues = LocalVMLParser.parseCommaSeparatedList(rawValues)
                } else if !isRemoval, name != "multiple", let raw = attributes[name] {
                    if raw.isEmpty {
                        nextValues = []
                    } else if isMultiple {
                        nextValues = LocalVMLParser.parseCommaSeparatedList(raw)
                    } else {
                        nextValues = [raw]
                    }
                } else if let rawValues = attributes["values"] {
                    nextValues = LocalVMLParser.parseCommaSeparatedList(rawValues)
                } else if let single = attributes["selection"] ?? attributes["value"], !single.isEmpty {
                    nextValues = isMultiple ? LocalVMLParser.parseCommaSeparatedList(single) : [single]
                } else {
                    nextValues = []
                }
                controlState = .selection(values: nextValues)

            case .date:
                guard name == "selection" || name == "value" || name == "date" else {
                    return
                }
                let nextISO = (!isRemoval ? attributes[name] : nil)
                    ?? attributes["selection"]
                    ?? attributes["value"]
                    ?? attributes["date"]
                    ?? ""
                controlState = .date(iso8601: nextISO)

            case .multiDate:
                guard name == "selection" || name == "value" || name == "values" || name == "dates" else {
                    return
                }
                let raw = (!isRemoval ? attributes[name] : nil)
                    ?? attributes["selection"]
                    ?? attributes["values"]
                    ?? attributes["value"]
                    ?? attributes["dates"]
                    ?? ""
                controlState = .multiDate(iso8601Values: LocalVMLParser.parseStringList(raw))

            case .color:
                guard name == "selection" || name == "value" || name == "color" else {
                    return
                }
                let nextCSS = (!isRemoval ? attributes[name] : nil)
                    ?? attributes["selection"]
                    ?? attributes["value"]
                    ?? attributes["color"]
                    ?? ""
                controlState = .color(cssValue: nextCSS)
            }
        }

        mutating func insertChild(_ childID: FyreNodeID, after previousSiblingID: FyreNodeID?) {
            if let prevID = previousSiblingID,
               let idx = childIDs.firstIndex(of: prevID)
            {
                childIDs.insert(childID, at: idx + 1)
            } else if previousSiblingID == nil {
                childIDs.insert(childID, at: 0)
            } else {
                childIDs.append(childID)
            }
        }
    }

    private struct MutableTree: Sendable {
        private enum InsertPosition {
            case prepend
            case afterSibling(FyreNodeID)
            case append
        }

        var rootID: FyreNodeID?
        var nodes: [FyreNodeID: MutableSubtreeNode] = [:]
        var focusedNodeIDs: Set<FyreNodeID> = []

        /// Iteratively verifies that every node ID inside `root` is unique, returning the
        /// collected ID set or `nil` if any duplicate ID is present.
        private static func collectUniqueSubtreeIDs(in root: FyreSubtreeNode) -> Set<FyreNodeID>? {
            var ids: Set<FyreNodeID> = []
            var stack: [FyreSubtreeNode] = [root]
            while let current = stack.popLast() {
                guard ids.insert(current.id).inserted else {
                    return nil
                }
                for child in current.children {
                    stack.append(child)
                }
            }
            return ids
        }

        @discardableResult
        mutating func reset(from root: FyreSubtreeNode) -> Bool {
            guard Self.collectUniqueSubtreeIDs(in: root) != nil else {
                return false
            }
            nodes.removeAll(keepingCapacity: nodes.count <= 256)
            focusedNodeIDs.removeAll(keepingCapacity: focusedNodeIDs.count <= 64)
            rootID = root.id
            insertSubtreeNodes(root, parentID: nil)
            return true
        }

        mutating func apply(ops: [RenderOp], styleTable: [String] = []) {
            for op in ops {
                switch op {
                case let .resetDocument(newRoot):
                    _ = reset(from: newRoot)

                case let .insertSubtree(parentID, previousSiblingID, newNode):
                    applyInsertSubtree(parentID: parentID, previousSiblingID: previousSiblingID, newNode: newNode)

                case let .removeNode(nodeID):
                    detachAndEvict(nodeID: nodeID)

                case let .setAttribute(nodeID, name, value):
                    nodes[nodeID]?.setAttribute(name, value: value)

                case let .removeAttribute(nodeID, name):
                    nodes[nodeID]?.removeAttribute(name)

                case let .setText(nodeID, text):
                    nodes[nodeID]?.textValue = text

                case let .setControlState(nodeID, controlState):
                    nodes[nodeID]?.applyControlState(controlState)

                case let .setFocus(targetID):
                    _ = setFocusTarget(targetID)

                case let .setInteractionStates(nodeID, states):
                    guard nodes[nodeID] != nil else { continue }
                    nodes[nodeID]?.interactionStates = states
                    if states.contains(.focus) {
                        focusedNodeIDs.insert(nodeID)
                    } else {
                        focusedNodeIDs.remove(nodeID)
                    }

                case let .setResolvedStyles(nodeID, statements):
                    nodes[nodeID]?.resolvedStyleStatements = statements

                case let .setInternedStyles(nodeID, indices):
                    guard nodes[nodeID] != nil else { continue }
                    var resolved: [String] = []
                    resolved.reserveCapacity(indices.count)
                    for idx in indices {
                        if idx >= 0 && idx < styleTable.count {
                            resolved.append(styleTable[idx])
                        }
                    }
                    nodes[nodeID]?.resolvedStyleStatements = resolved

                case .scrollTo, .scrollIntoView:
                    // Imperative scroll commands do not alter the structural DOM tree.
                    break
                }
            }
        }

        mutating func setHoverState(nodeID: FyreNodeID, isHovering: Bool) -> Bool {
            guard var node = nodes[nodeID] else { return false }
            let wasHovering = node.interactionStates.contains(.hover)
            guard wasHovering != isHovering else { return false }
            if isHovering {
                node.interactionStates.insert(.hover)
            } else {
                node.interactionStates.remove(.hover)
            }
            nodes[nodeID] = node
            return true
        }

        mutating func setFocusTarget(_ targetID: FyreNodeID?) -> Bool {
            let effectiveTarget: FyreNodeID? = targetID.flatMap { nodes[$0] != nil ? $0 : nil }
            let previousFocused = focusedNodeIDs
            let nextFocused: Set<FyreNodeID> = effectiveTarget.map { [$0] } ?? []
            for focusedID in focusedNodeIDs where focusedID != effectiveTarget {
                nodes[focusedID]?.interactionStates.remove(.focus)
            }
            focusedNodeIDs.removeAll(keepingCapacity: true)
            if let effectiveTarget {
                nodes[effectiveTarget]?.interactionStates.insert(.focus)
                focusedNodeIDs.insert(effectiveTarget)
            }
            return previousFocused != nextFocused
        }

        func resolvedStylesSnapshot() -> [FyreNodeID: [String]?] {
            var snapshot: [FyreNodeID: [String]?] = [:]
            snapshot.reserveCapacity(nodes.count)
            for (id, node) in nodes {
                snapshot[id] = node.resolvedStyleStatements
            }
            return snapshot
        }

        private mutating func applyInsertSubtree(
            parentID: FyreNodeID,
            previousSiblingID: FyreNodeID?,
            newNode: FyreSubtreeNode
        ) {
            guard nodes[parentID] != nil else {
                return
            }

            // Validate intra-subtree node ID uniqueness before mutating anything.
            guard let subtreeIDs = Self.collectUniqueSubtreeIDs(in: newNode) else {
                return
            }

            var existingConflicts: [FyreNodeID] = []
            for id in subtreeIDs where nodes[id] != nil {
                existingConflicts.append(id)
            }

            if !existingConflicts.isEmpty {
                // Walk ancestors with Floyd cycle detection + hop bound (`<= nodes.count`)
                // so a corrupted parent link can never hang under the host Mutex.
                var ancestor: FyreNodeID? = parentID
                var slowAncestor: FyreNodeID? = parentID
                var advanceSlow = false
                var remainingHops = nodes.count
                while let ancestorID = ancestor {
                    if subtreeIDs.contains(ancestorID) {
                        return
                    }
                    guard remainingHops > 0 else {
                        return
                    }
                    remainingHops -= 1
                    ancestor = nodes[ancestorID]?.parentID
                    if advanceSlow {
                        if let slowID = slowAncestor {
                            slowAncestor = nodes[slowID]?.parentID
                        }
                        if let fast = ancestor, fast == slowAncestor {
                            return
                        }
                    }
                    advanceSlow.toggle()
                }
            }

            // Resolve the surviving insertion anchor BEFORE evicting conflicting live nodes
            // (matching FyreNodeStore so resync preserves exact child ordering).
            let insertPosition: InsertPosition
            if let previousSiblingID {
                if let parentChildIDs = nodes[parentID]?.childIDs,
                   let siblingIndex = parentChildIDs.firstIndex(of: previousSiblingID)
                {
                    var survivingAnchor: FyreNodeID?
                    var index = siblingIndex
                    while index >= 0 {
                        let candidate = parentChildIDs[index]
                        if !subtreeIDs.contains(candidate) {
                            survivingAnchor = candidate
                            break
                        }
                        index -= 1
                    }
                    if let survivingAnchor {
                        insertPosition = .afterSibling(survivingAnchor)
                    } else {
                        insertPosition = .prepend
                    }
                } else {
                    insertPosition = .append
                }
            } else {
                insertPosition = .prepend
            }

            for conflictID in existingConflicts {
                detachAndEvict(nodeID: conflictID)
            }

            guard nodes[parentID] != nil else {
                return
            }

            insertSubtreeNodes(newNode, parentID: parentID)
            switch insertPosition {
            case .prepend:
                nodes[parentID]?.childIDs.insert(newNode.id, at: 0)
            case let .afterSibling(anchorID):
                nodes[parentID]?.insertChild(newNode.id, after: anchorID)
            case .append:
                nodes[parentID]?.childIDs.append(newNode.id)
            }
        }

        private mutating func insertSubtreeNodes(_ subtree: FyreSubtreeNode, parentID: FyreNodeID?) {
            var stack: [(FyreSubtreeNode, FyreNodeID?)] = [(subtree, parentID)]
            while let (node, parent) = stack.popLast() {
                if node.interactionStates.contains(.focus) {
                    focusedNodeIDs.insert(node.id)
                }
                var childIDs: [FyreNodeID] = []
                childIDs.reserveCapacity(node.children.count)
                for child in node.children {
                    childIDs.append(child.id)
                }
                nodes[node.id] = MutableSubtreeNode(
                    id: node.id,
                    parentID: parent,
                    kind: node.kind,
                    tagName: node.tagName,
                    textValue: node.textValue,
                    attributes: node.attributes,
                    controlState: node.controlState,
                    interactionStates: node.interactionStates,
                    resolvedStyleStatements: node.resolvedStyleStatements,
                    childIDs: childIDs
                )
                for child in node.children.reversed() {
                    stack.append((child, node.id))
                }
            }
        }

        private mutating func detachAndEvict(nodeID: FyreNodeID) {
            guard let existing = nodes[nodeID] else {
                return
            }
            if let parentID = existing.parentID {
                nodes[parentID]?.childIDs.removeAll { $0 == nodeID }
            } else if rootID == nodeID {
                rootID = nil
            }

            var stack: [FyreNodeID] = [nodeID]
            while let currentID = stack.popLast() {
                guard let removed = nodes.removeValue(forKey: currentID) else {
                    continue
                }
                focusedNodeIDs.remove(currentID)
                for childID in removed.childIDs {
                    stack.append(childID)
                }
            }
        }

        func materialize() -> FyreSubtreeNode? {
            guard let rootID, nodes[rootID] != nil else {
                return nil
            }
            var visited: Set<FyreNodeID> = [rootID]
            visited.reserveCapacity(nodes.count)
            var stack: [(FyreNodeID, Int)] = [(rootID, -1)]
            var results: [FyreSubtreeNode] = []
            while let (id, childCount) = stack.popLast() {
                guard let entry = nodes[id] else { continue }
                if childCount < 0 {
                    var validChildren: [FyreNodeID] = []
                    validChildren.reserveCapacity(entry.childIDs.count)
                    for childID in entry.childIDs where nodes[childID] != nil {
                        if visited.insert(childID).inserted {
                            validChildren.append(childID)
                        }
                    }
                    stack.append((id, validChildren.count))
                    for childID in validChildren.reversed() {
                        stack.append((childID, -1))
                    }
                } else {
                    let children: [FyreSubtreeNode]
                    if childCount == 0 {
                        children = []
                    } else {
                        let startIndex = results.count - childCount
                        children = Array(results[startIndex...])
                        results.removeLast(childCount)
                    }
                    results.append(
                        FyreSubtreeNode(
                            id: entry.id,
                            kind: entry.kind,
                            tagName: entry.tagName,
                            textValue: entry.textValue,
                            attributes: entry.attributes,
                            controlState: entry.controlState,
                            interactionStates: entry.interactionStates,
                            resolvedStyleStatements: entry.resolvedStyleStatements,
                            children: children
                        )
                    )
                }
            }
            return results.last
        }
    }

    private enum HistoryMode {
        case push(expectedGeneration: UInt64)
        case pushOrHint
        case reloadCurrent(expectedGeneration: UInt64, expectedEntryKey: String)
        case traverse(targetIndex: Int, expectedGeneration: UInt64, expectedEntryKey: String)
    }

    private static let maxHistoryEntries = 100

    private struct TabState: Sendable {
        var geometry: GeometrySnapshot
        var nextSequence: UInt64 = 1
        var nextNodeID: FyreNodeID = 1
        var history: [HistoryEntry] = []
        var historyBaseIndex: Int = 0
        var currentIndex: Int = -1
        var pendingIndex: Int = -1
        var historyGeneration: UInt64 = 0
        var tree: MutableTree = MutableTree()
        var treeVersion: UInt64 = 0
        var isVisible: Bool = true
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var hasExplicitViewport: Bool = false
        var cssEnv: FyreCSSEnv = FyreCSSEnv()
        var lastRequestAcceptHeader: String? = nil
        var isVSSActive: Bool = false
        var vssCompiledStylesheets: VSSCompiledStylesheetSet = .empty
        var vssDocumentURL: URL = LocalVMLMockHost.fallbackURL
        var vssGeneration: UInt64 = 0
        var emittedFontFaces: Set<FyreFontFaceDescriptor> = []

        var effectiveViewport: FyreViewportMetrics? {
            if hasExplicitViewport {
                return viewport
            }
            if viewport.width > 0 || viewport.height > 0 {
                return viewport
            }
            return nil
        }

        mutating func allocateSequence() -> UInt64 {
            let seq = nextSequence == 0 ? 1 : nextSequence
            nextSequence = seq == UInt64.max ? 1 : seq &+ 1
            return seq
        }

        func canCommit(historyMode: HistoryMode) -> Bool {
            switch historyMode {
            case let .push(expectedGeneration):
                return historyGeneration == expectedGeneration
            case .pushOrHint:
                return true
            case let .reloadCurrent(expectedGeneration, expectedEntryKey):
                return historyGeneration == expectedGeneration
                    && pendingIndex == currentIndex
                    && currentIndex >= 0
                    && currentIndex < history.count
                    && history[currentIndex].key == expectedEntryKey
            case let .traverse(targetIndex, expectedGeneration, expectedEntryKey):
                return historyGeneration == expectedGeneration
                    && targetIndex >= 0
                    && targetIndex < history.count
                    && history[targetIndex].key == expectedEntryKey
            }
        }

        mutating func applyEmitOps(
            tabID: FyreTabID,
            ops: [RenderOp],
            nodeIDScan: NodeIDScan,
            styleTable: [String] = []
        ) -> RenderCommit {
            let seq = allocateSequence()
            LocalVMLMockHost.advanceNextNodeID(&nextNodeID, with: nodeIDScan)
            tree.apply(ops: ops, styleTable: styleTable)
            treeVersion &+= 1
            return RenderCommit(tabID: tabID, sequence: seq, ops: ops, styleTable: styleTable)
        }

        mutating func makeResyncCommit(tabID: FyreTabID) -> RenderCommit? {
            guard let root = tree.materialize() else {
                return nil
            }
            let seq = allocateSequence()
            return RenderCommit(tabID: tabID, sequence: seq, ops: [.resetDocument(root: root)])
        }

        mutating func reserveTraversal(delta: Int) -> (index: Int, entry: HistoryEntry, expectedGeneration: UInt64)? {
            guard pendingIndex >= 0 else {
                return nil
            }
            let (nextIndex, overflow) = pendingIndex.addingReportingOverflow(delta)
            guard !overflow, nextIndex >= 0, nextIndex < history.count else {
                return nil
            }
            pendingIndex = nextIndex
            historyGeneration &+= 1
            return (nextIndex, history[nextIndex], historyGeneration)
        }

        mutating func rollbackPendingTraversal(expectedGeneration: UInt64) -> Bool {
            guard historyGeneration == expectedGeneration else {
                return false
            }
            pendingIndex = currentIndex
            historyGeneration &+= 1
            return true
        }

        private mutating func appendHistoryEntry(_ entry: HistoryEntry) -> Int {
            if currentIndex + 1 < history.count {
                history.removeSubrange((currentIndex + 1)...)
            }
            history.append(entry)
            if history.count > LocalVMLMockHost.maxHistoryEntries {
                let overflowCount = history.count - LocalVMLMockHost.maxHistoryEntries
                history.removeFirst(overflowCount)
                let (nextBase, overflow) = historyBaseIndex.addingReportingOverflow(overflowCount)
                historyBaseIndex = overflow ? Int.max - LocalVMLMockHost.maxHistoryEntries : nextBase
            }
            currentIndex = history.count - 1
            pendingIndex = currentIndex
            historyGeneration &+= 1
            return historyBaseIndex + currentIndex
        }

        mutating func commitPreparedTree(
            tabID: FyreTabID,
            remappedRoot: FyreSubtreeNode,
            builtTree: MutableTree,
            vml: String,
            url: URL,
            extractedTitle: String?,
            presentationHint: FyrePresentationHint?,
            historyMode: HistoryMode,
            isVSSActive: Bool,
            vssCompiledStylesheets: VSSCompiledStylesheetSet,
            emittedFontFaces: Set<FyreFontFaceDescriptor>
        ) -> (commit: RenderCommit, navEvent: FyreNavigationEvent, oldTree: MutableTree)? {
            guard canCommit(historyMode: historyMode) else {
                return nil
            }

            let oldTree = tree
            tree = builtTree
            treeVersion &+= 1
            self.isVSSActive = isVSSActive
            self.vssCompiledStylesheets = vssCompiledStylesheets
            self.vssDocumentURL = url
            self.vssGeneration &+= 1
            self.emittedFontFaces = emittedFontFaces
            let seq = allocateSequence()

            let entryIndex: Int
            let entryKey: String
            let navTitle: String?

            switch historyMode {
            case .push:
                let key = UUID().uuidString
                let entry = HistoryEntry(
                    url: url,
                    vml: vml,
                    key: key,
                    title: extractedTitle,
                    presentationHint: presentationHint
                )
                entryIndex = appendHistoryEntry(entry)
                entryKey = key
                navTitle = extractedTitle

            case .pushOrHint:
                switch presentationHint {
                case .replace where currentIndex >= 0 && currentIndex < history.count:
                    let preservedHint = LocalVMLMockHost.preservedModalHint(
                        from: history[currentIndex].presentationHint
                    ) ?? presentationHint
                    let key = UUID().uuidString
                    history[currentIndex] = HistoryEntry(
                        url: url,
                        vml: vml,
                        key: key,
                        title: extractedTitle,
                        presentationHint: preservedHint
                    )
                    pendingIndex = currentIndex
                    historyGeneration &+= 1
                    entryIndex = historyBaseIndex + currentIndex
                    entryKey = key
                    navTitle = extractedTitle

                case .popToRoot:
                    let key = UUID().uuidString
                    history = [
                        HistoryEntry(
                            url: url,
                            vml: vml,
                            key: key,
                            title: extractedTitle,
                            presentationHint: nil
                        )
                    ]
                    historyBaseIndex = 0
                    currentIndex = 0
                    pendingIndex = 0
                    historyGeneration &+= 1
                    entryIndex = 0
                    entryKey = key
                    navTitle = extractedTitle

                default:
                    let key = UUID().uuidString
                    let entry = HistoryEntry(
                        url: url,
                        vml: vml,
                        key: key,
                        title: extractedTitle,
                        presentationHint: presentationHint
                    )
                    entryIndex = appendHistoryEntry(entry)
                    entryKey = key
                    navTitle = extractedTitle
                }

            case .reloadCurrent:
                history[currentIndex].vml = vml
                history[currentIndex].title = extractedTitle
                pendingIndex = currentIndex
                historyGeneration &+= 1
                entryIndex = historyBaseIndex + currentIndex
                entryKey = history[currentIndex].key
                navTitle = extractedTitle

            case let .traverse(targetIndex, _, _):
                currentIndex = targetIndex
                pendingIndex = targetIndex
                historyGeneration &+= 1
                entryIndex = historyBaseIndex + targetIndex
                entryKey = history[targetIndex].key
                navTitle = history[targetIndex].title ?? extractedTitle
            }

            let commit = RenderCommit(tabID: tabID, sequence: seq, ops: [.resetDocument(root: remappedRoot)])
            let navEvent = FyreNavigationEvent(
                tabID: tabID,
                kind: .committed,
                url: url,
                title: navTitle,
                entryIndex: entryIndex,
                entryKey: entryKey,
                presentationHint: presentationHint
            )
            return (commit, navEvent, oldTree)
        }
    }

    private struct RouteFailureSpec: Sendable {
        let statusCode: Int?
        let message: String
        let isOffline: Bool
    }

    private struct RegisteredStylesheet: Sendable {
        let vss: String
        let contentType: String
    }

    private struct StylesheetFailureSpec: Sendable {
        let statusCode: Int?
        let message: String
    }

    private enum StylesheetLookup {
        case loaded(RegisteredStylesheet)
        case failed(statusCode: Int?, message: String)
        case offlineMiss
        case unregistered
    }

    private enum RouteResolution {
        case vml(String)
        case failure(FyreNavigationFailure)
        case notFound
    }

    private struct State: Sendable {
        weak var delegate: (any FyreHostDelegate)?
        var customFontResourceFetcher: (any FyreFontResourceFetcher)?
        var isStarted: Bool = false
        var isShutdown: Bool = false
        var nextTabID: FyreTabID = 1
        var tabs: [FyreTabID: TabState] = [:]
        var staticRoutes: [String: String] = [:]
        var dynamicRoutes: [String: NegotiatedRouteHandler] = [:]
        var staticOfflineCachedRoutes: [String: String] = [:]
        var dynamicOfflineCachedRoutes: [String: NegotiatedRouteHandler] = [:]
        var failingRoutes: [String: RouteFailureSpec] = [:]
        var staticStylesheets: [String: RegisteredStylesheet] = [:]
        var offlineCachedStylesheets: [String: RegisteredStylesheet] = [:]
        var failingStylesheets: [String: StylesheetFailureSpec] = [:]
        var isSimulatedOffline: Bool = false
        var recordedReachabilityStates: [FyreReachabilityState] = []
        var inputHandlers: [InputHandler] = []
        var dialogResponseHandlers: [DialogResponseHandler] = []
        var clientProfileHandlers: [ClientProfileHandler] = []
        var capabilities: [String: any FyreCapabilityProvider] = [:]
        var dialectCapabilities: FyreDialectCapabilities? = nil
        var capabilitiesVersion: UInt64 = 0
        var supportsCache: VSSSupportsCache = VSSSupportsCache()
        var preferences: FyreUserPreferences = FyreUserPreferences()
        var clientProfile: FyreClientProfile = .currentSystemDefault()
        var profileVersion: UInt64 = 0
        var dialogResponses: [UInt64: FyreDialogResponse] = [:]
        var memoryPressureEvents: [FyreMemoryPressureLevel] = []
        var flushStorageCount: Int = 0
        var layoutUpdateCount: Int = 0

        var pendingDeliveries = DeliveryQueue()
        var isDelivering: Bool = false
    }

    private static let fallbackURL: URL = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")
    private static let offlineErrorMessage = "The Internet connection appears to be offline."

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    // MARK: - Route, Input & Dialog Registration

    /// Registers static VML content for `path` (e.g. `"/home"` or a full URL string).
    public func registerRoute(_ path: String, vml: String) {
        let evictedHandler: NegotiatedRouteHandler? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            state.staticRoutes[path] = vml
            state.failingRoutes.removeValue(forKey: path)
            return state.dynamicRoutes.removeValue(forKey: path)
        }
        withExtendedLifetime(evictedHandler) {}
    }

    /// Registers a dynamic VML route generator for `path`.
    public func registerDynamicRoute(_ path: String, handler: @escaping @Sendable (URL) -> String) {
        registerDynamicRoute(path) { url, _, _ in
            handler(url)
        }
    }

    /// Registers an RFC 9110 `Accept`-negotiated dynamic VML route generator for `path`.
    ///
    /// Receives the requested URL, the raw serialized `Accept` header string (e.g.
    /// `text/swiftui+vml; target=visionos; ...`), and its parsed ``FyreAcceptHeader``.
    public func registerDynamicRoute(_ path: String, handler: @escaping NegotiatedRouteHandler) {
        let evictedHandler: NegotiatedRouteHandler? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            state.staticRoutes.removeValue(forKey: path)
            state.failingRoutes.removeValue(forKey: path)
            return state.dynamicRoutes.updateValue(handler, forKey: path)
        }
        withExtendedLifetime(evictedHandler) {}
    }

    /// Registers static VML content for `pathOrURL` that succeeds even while ``isSimulatedOffline``
    /// is `true`, simulating a Crane Service Worker / Cache API offline hit.
    public func registerOfflineCachedRoute(_ pathOrURL: String, vml: String) {
        let evictedHandler: NegotiatedRouteHandler? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            state.staticOfflineCachedRoutes[pathOrURL] = vml
            return state.dynamicOfflineCachedRoutes.removeValue(forKey: pathOrURL)
        }
        withExtendedLifetime(evictedHandler) {}
    }

    /// Registers a dynamic VML route served even while ``isSimulatedOffline`` is `true`
    /// (simulating a Crane Service Worker / Cache API offline hit).
    public func registerDynamicOfflineCachedRoute(
        _ pathOrURL: String,
        handler: @escaping @Sendable (URL) -> String
    ) {
        registerDynamicOfflineCachedRoute(pathOrURL) { url, _, _ in
            handler(url)
        }
    }

    /// Registers an RFC 9110 `Accept`-negotiated dynamic VML route served even while
    /// ``isSimulatedOffline`` is `true` (simulating a Crane Service Worker / Cache API offline hit).
    public func registerDynamicOfflineCachedRoute(
        _ pathOrURL: String,
        handler: @escaping NegotiatedRouteHandler
    ) {
        let evictedHandler: NegotiatedRouteHandler? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            state.staticOfflineCachedRoutes.removeValue(forKey: pathOrURL)
            return state.dynamicOfflineCachedRoutes.updateValue(handler, forKey: pathOrURL)
        }
        withExtendedLifetime(evictedHandler) {}
    }

    /// Registers a deterministic failing route for `pathOrURL` so tests can trigger HTTP errors
    /// (e.g. `statusCode: 500`) or explicit offline failures.
    public func registerFailingRoute(
        _ pathOrURL: String,
        statusCode: Int? = nil,
        message: String,
        isOffline: Bool = false
    ) {
        let evictedHandler: NegotiatedRouteHandler? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            state.staticRoutes.removeValue(forKey: pathOrURL)
            state.failingRoutes[pathOrURL] = RouteFailureSpec(
                statusCode: statusCode,
                message: message,
                isOffline: isOffline
            )
            return state.dynamicRoutes.removeValue(forKey: pathOrURL)
        }
        withExtendedLifetime(evictedHandler) {}
    }

    // MARK: - VSS 1.0 Stylesheet Registration

    /// Registers a static VSS stylesheet for `pathOrURL` (e.g. `"/styles/app.vss"` or a full URL).
    public func registerStylesheet(
        _ pathOrURL: String,
        vss: String,
        contentType: String = "text/swiftui+vss"
    ) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.staticStylesheets[pathOrURL] = RegisteredStylesheet(vss: vss, contentType: contentType)
            state.failingStylesheets.removeValue(forKey: pathOrURL)
        }
    }

    /// Registers an offline-cached VSS stylesheet served even while ``isSimulatedOffline`` is `true`
    /// (simulating a Crane Service Worker / Cache API offline stylesheet hit).
    public func registerOfflineCachedStylesheet(
        _ pathOrURL: String,
        vss: String,
        contentType: String = "text/swiftui+vss"
    ) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.offlineCachedStylesheets[pathOrURL] = RegisteredStylesheet(vss: vss, contentType: contentType)
        }
    }

    /// Registers a deterministic failing VSS stylesheet for `pathOrURL` (e.g. HTTP 404/500).
    public func registerFailingStylesheet(
        _ pathOrURL: String,
        statusCode: Int? = nil,
        message: String
    ) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.staticStylesheets.removeValue(forKey: pathOrURL)
            state.failingStylesheets[pathOrURL] = StylesheetFailureSpec(
                statusCode: statusCode,
                message: message
            )
        }
    }

    /// Unregisters any online, offline-cached, or failing VSS stylesheet for `pathOrURL`.
    public func unregisterStylesheet(_ pathOrURL: String) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.staticStylesheets.removeValue(forKey: pathOrURL)
            state.offlineCachedStylesheets.removeValue(forKey: pathOrURL)
            state.failingStylesheets.removeValue(forKey: pathOrURL)
        }
    }

    /// Toggles simulated network offline mode on this mock host.
    ///
    /// While offline, only routes registered via ``registerOfflineCachedRoute(_:vml:)`` or
    /// ``registerDynamicOfflineCachedRoute(_:handler:)`` succeed; all other navigations emit
    /// a ``FyreNavigationFailure`` with `isOffline: true`.
    public func setSimulatedOffline(_ offline: Bool) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.isSimulatedOffline = offline
        }
    }

    /// Whether simulated network offline mode is currently active.
    public var isSimulatedOffline: Bool {
        state.withLock { $0.isSimulatedOffline }
    }

    /// History of ``FyreReachabilityState`` snapshots delivered to ``setNetworkReachability(_:)``.
    public var recordedReachabilityStates: [FyreReachabilityState] {
        state.withLock { $0.recordedReachabilityStates }
    }

    /// Delivers a ``FyreConnectionState`` transition for `tabID` through the host's FIFO queue.
    public func simulateConnectionState(tabID: FyreTabID, state connectionState: FyreConnectionState) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.tabs[tabID] != nil else { return false }
            return Self.enqueueDelivery(.connectionState(tabID: tabID, state: connectionState), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    /// Delivers a structured ``FyreNavigationFailure`` for `tabID` through the host's FIFO queue.
    public func emitNavigationFailure(tabID: FyreTabID, failure: FyreNavigationFailure) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.tabs[tabID] != nil else { return false }
            return Self.enqueueDelivery(.navigationFailure(tabID: tabID, failure: failure), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    /// Registers a handler notified outside the host lock whenever ``setClientProfile(_:)`` updates
    /// the active client profile (e.g. orientation, size class, color scheme, or spatial mode changes).
    public func onClientProfileChanged(_ handler: @escaping ClientProfileHandler) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.clientProfileHandlers.append(handler)
        }
    }

    /// Registers an interactive input handler notified whenever `dispatchInput` is invoked.
    public func onInput(_ handler: @escaping @Sendable (LocalVMLMockHost, FyreTabID, FyreInputEvent) -> Void) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.inputHandlers.append(handler)
        }
    }

    /// Registers a handler notified outside the host lock whenever `respondToDialog` is invoked.
    public func onDialogResponse(_ handler: @escaping @Sendable (LocalVMLMockHost, UInt64, FyreDialogResponse) -> Void) {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.dialogResponseHandlers.append(handler)
        }
    }

    // MARK: - Live Mutations & Direct VML Loading

    /// Emits a ``RenderCommit`` containing `ops` for `tabID` and updates the cached document tree.
    ///
    /// If `tabID` is closed or unknown, no state is mutated and no delegate callback is emitted.
    @discardableResult
    public func emitOps(tabID: FyreTabID, ops: [RenderOp]) -> RenderCommit {
        let nodeIDScan = Self.scanNodeIDs(in: ops)
        let shouldCheckVSS = Self.opsRequireVSSRecompute(ops)
        let preScannedSubtreeTouchesStylesheet = shouldCheckVSS && Self.opsSubtreesContainStylesheetElement(ops)
        let preScannedIntroducesInlineVSS = shouldCheckVSS && Self.opsIntroduceInlineVSS(ops)
        let (commit, shouldDrain, shouldRecomputeVSS, needsRecompile) = state.withLock {
            state -> (RenderCommit, Bool, Bool, Bool) in
            guard !state.isShutdown,
                  var tab = state.tabs[tabID] else {
                return (RenderCommit(tabID: tabID, sequence: 0, ops: []), false, false, false)
            }
            let preTouchedStyleOrLink = shouldCheckVSS && (
                preScannedSubtreeTouchesStylesheet || Self.opsMutateExistingStylesheetNode(ops, in: tab.tree)
            )
            let commit = tab.applyEmitOps(tabID: tabID, ops: ops, nodeIDScan: nodeIDScan)
            let postTouchedStyleOrLink = shouldCheckVSS && !preTouchedStyleOrLink
                && Self.opsMutateExistingStylesheetNode(ops, in: tab.tree)
            let touchedStyleOrLink = preTouchedStyleOrLink || postTouchedStyleOrLink
            if preScannedIntroducesInlineVSS && !tab.isVSSActive {
                tab.isVSSActive = true
            }
            let recompute = shouldCheckVSS && (tab.isVSSActive || touchedStyleOrLink)
            state.tabs[tabID] = tab
            let drain = Self.enqueueDelivery(.commit(commit), in: &state)
            return (commit, drain, recompute, touchedStyleOrLink)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
        if shouldRecomputeVSS {
            recomputeStylesIfNeeded(for: tabID, forceRecompile: needsRecompile)
        }
        return commit
    }

    /// Parses `vml`, records a history entry, emits a `resetDocument` commit, and emits a navigation event.
    ///
    /// On malformed XML, reports the error via both `hostDidEmitConsole(level: .error, ...)` and
    /// `hostDidFailNavigation(...)` and returns `nil`.
    @discardableResult
    public func loadVML(
        _ vml: String,
        into tabID: FyreTabID,
        url: URL? = nil,
        presentationHint: FyrePresentationHint? = nil
    ) -> RenderCommit? {
        let targetURL = url ?? Self.fallbackURL
        let offlineStatus: (isOpen: Bool, isOffline: Bool) = state.withLock { state in
            guard !state.isShutdown, state.tabs[tabID] != nil else {
                return (false, false)
            }
            return (true, state.isSimulatedOffline)
        }
        guard offlineStatus.isOpen else {
            return nil
        }

        if offlineStatus.isOffline {
            if let cachedVML = resolveOfflineCachedRoute(for: targetURL, tabID: tabID) {
                return commitVML(
                    cachedVML,
                    into: tabID,
                    url: targetURL,
                    presentationHint: presentationHint,
                    historyMode: .pushOrHint
                )
            }
            let failure = FyreNavigationFailure(
                url: targetURL,
                message: Self.offlineErrorMessage,
                statusCode: nil,
                isOffline: true
            )
            let shouldDrain = state.withLock { state -> Bool in
                guard !state.isShutdown, state.tabs[tabID] != nil else {
                    return false
                }
                return Self.enqueueDelivery(.navigationFailure(tabID: tabID, failure: failure), in: &state)
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
            return nil
        }

        return commitVML(
            vml,
            into: tabID,
            url: targetURL,
            presentationHint: presentationHint,
            historyMode: .pushOrHint
        )
    }

    public func emitDialog(_ request: FyreDialogRequest) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.tabs[request.tabID] != nil else { return false }
            return Self.enqueueDelivery(.dialog(request), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func emitConsole(level: FyreConsoleLevel, message: String) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown else { return false }
            return Self.enqueueDelivery(.console(level: level, message: message), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    /// Emits a CSS `@font-face` declaration/payload to the attached renderer delegate.
    public func emitFontFace(_ payload: FyreFontFacePayload) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown else { return false }
            return Self.enqueueDelivery(.fontFace(payload), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    /// Reserves `count` unique non-zero `FyreNodeID`s from `tabID`'s monotonic node ID cursor,
    /// returning the first ID of the reserved contiguous range (or `nil` if shut down / unknown tab).
    public func allocateNodeIDs(count: UInt64 = 1, in tabID: FyreTabID) -> FyreNodeID? {
        guard count > 0 else { return nil }
        return state.withLock { state in
            guard !state.isShutdown, var tab = state.tabs[tabID] else {
                return nil
            }
            let baseID = Self.reserveNodeIDRange(nextNodeID: &tab.nextNodeID, count: count)
            state.tabs[tabID] = tab
            return baseID
        }
    }

    /// Reserves a single unique non-zero `FyreNodeID` from `tabID`'s monotonic node ID cursor.
    public func allocateNodeID(in tabID: FyreTabID) -> FyreNodeID? {
        allocateNodeIDs(count: 1, in: tabID)
    }

    // MARK: - FyreEngineHost

    public var delegate: (any FyreHostDelegate)? {
        get {
            state.withLock { $0.delegate }
        }
        set {
            state.withLock { $0.delegate = newValue }
        }
    }

    public var fontResourceFetcher: (any FyreFontResourceFetcher)? {
        get {
            state.withLock { $0.customFontResourceFetcher }
        }
        set {
            let evicted: (any FyreFontResourceFetcher)? = state.withLock { state in
                let old = state.customFontResourceFetcher
                state.customFontResourceFetcher = newValue
                return old
            }
            withExtendedLifetime(evicted) {}
        }
    }

    public var isStarted: Bool {
        state.withLock { $0.isStarted }
    }

    public var isShutdown: Bool {
        state.withLock { $0.isShutdown }
    }

    public func start() async throws {
        state.withLock { state in
            state.isStarted = true
            state.isShutdown = false
        }
    }

    public func shutdown() async {
        let evicted: (
            [FyreTabID: TabState],
            [InputHandler],
            [DialogResponseHandler],
            [ClientProfileHandler],
            [String: any FyreCapabilityProvider],
            FyreDialectCapabilities?,
            [DeliveryEvent?]
        ) = state.withLock { state in
            state.isStarted = false
            state.isShutdown = true
            let oldTabs = state.tabs
            state.tabs = [:]
            let oldInputHandlers = state.inputHandlers
            state.inputHandlers = []
            let oldDialogHandlers = state.dialogResponseHandlers
            state.dialogResponseHandlers = []
            let oldProfileHandlers = state.clientProfileHandlers
            state.clientProfileHandlers = []
            let oldCapabilities = state.capabilities
            state.capabilities = [:]
            let oldDialectCapabilities = state.dialectCapabilities
            state.dialectCapabilities = nil
            state.supportsCache = VSSSupportsCache()
            state.dialogResponses.removeAll()
            let oldDeliveries = state.pendingDeliveries.removeAllReturningEvicted()
            return (
                oldTabs,
                oldInputHandlers,
                oldDialogHandlers,
                oldProfileHandlers,
                oldCapabilities,
                oldDialectCapabilities,
                oldDeliveries
            )
        }
        withExtendedLifetime(evicted) {}
    }

    public func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let (tabID, replacedTab): (FyreTabID, TabState?) = try state.withLock { state in
            guard !state.isShutdown else {
                throw LocalVMLHostError.hostShutDown
            }
            var candidate = state.nextTabID == 0 ? 1 : state.nextTabID
            while state.tabs[candidate] != nil {
                candidate = candidate == UInt64.max ? 1 : candidate &+ 1
            }
            state.nextTabID = candidate == UInt64.max ? 1 : candidate &+ 1
            let previousTab = state.tabs.updateValue(TabState(geometry: geometry), forKey: candidate)
            return (candidate, previousTab)
        }
        withExtendedLifetime(replacedTab) {}
        if let initialURL {
            await navigate(tabID: tabID, url: initialURL)
        }
        return tabID
    }

    public func closeTab(_ tabID: FyreTabID) async {
        let evicted: (TabState?, [DeliveryEvent]) = state.withLock { state in
            let removedTab = state.tabs.removeValue(forKey: tabID)
            let purgedDeliveries = state.pendingDeliveries.purge { $0.tabID == tabID }
            return (removedTab, purgedDeliveries)
        }
        withExtendedLifetime(evicted) {}
    }

    public func navigate(tabID: FyreTabID, url: URL) async {
        let expectedGeneration: UInt64? = state.withLock { state in
            guard !state.isShutdown, let tab = state.tabs[tabID] else {
                return nil
            }
            return tab.historyGeneration
        }
        guard let expectedGeneration else {
            return
        }

        switch resolveRoute(for: url, tabID: tabID) {
        case let .vml(vml):
            commitVML(
                vml,
                into: tabID,
                url: url,
                presentationHint: nil,
                historyMode: .push(expectedGeneration: expectedGeneration)
            )
        case let .failure(failure):
            let shouldDrain = state.withLock { state -> Bool in
                guard !state.isShutdown,
                      let tab = state.tabs[tabID],
                      tab.historyGeneration == expectedGeneration else {
                    return false
                }
                return Self.enqueueDelivery(
                    .navigationFailure(tabID: tabID, failure: failure),
                    in: &state
                )
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
        case .notFound:
            let failure = FyreNavigationFailure(
                url: url,
                message: "No VML route registered for \(url.absoluteString)",
                statusCode: nil,
                isOffline: false
            )
            let shouldDrain = state.withLock { state -> Bool in
                guard !state.isShutdown,
                      let tab = state.tabs[tabID],
                      tab.historyGeneration == expectedGeneration else {
                    return false
                }
                return Self.enqueueDelivery(
                    .navigationFailure(tabID: tabID, failure: failure),
                    in: &state
                )
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
        }
    }

    public func reload(tabID: FyreTabID) async {
        let target: (entry: HistoryEntry, expectedGeneration: UInt64)? = state.withLock { state in
            guard !state.isShutdown,
                  let tab = state.tabs[tabID],
                  tab.currentIndex >= 0,
                  tab.currentIndex < tab.history.count,
                  tab.pendingIndex == tab.currentIndex else {
                return nil
            }
            return (tab.history[tab.currentIndex], tab.historyGeneration)
        }
        guard let target else {
            return
        }

        let reloadMode = HistoryMode.reloadCurrent(
            expectedGeneration: target.expectedGeneration,
            expectedEntryKey: target.entry.key
        )
        switch resolveRoute(for: target.entry.url, tabID: tabID) {
        case let .vml(routeVML):
            commitVML(
                routeVML,
                into: tabID,
                url: target.entry.url,
                presentationHint: Self.preservedModalHint(from: target.entry.presentationHint),
                historyMode: reloadMode
            )
        case let .failure(failure):
            let shouldDrain = state.withLock { state -> Bool in
                guard !state.isShutdown,
                      let tab = state.tabs[tabID],
                      tab.canCommit(historyMode: reloadMode) else {
                    return false
                }
                return Self.enqueueDelivery(.navigationFailure(tabID: tabID, failure: failure), in: &state)
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
        case .notFound:
            commitVML(
                target.entry.vml,
                into: tabID,
                url: target.entry.url,
                presentationHint: Self.preservedModalHint(from: target.entry.presentationHint),
                historyMode: reloadMode
            )
        }
    }

    public func goBack(tabID: FyreTabID) async {
        traverseHistory(tabID: tabID, delta: -1)
    }

    public func goForward(tabID: FyreTabID) async {
        traverseHistory(tabID: tabID, delta: 1)
    }

    public func goHistory(tabID: FyreTabID, delta: Int) async {
        traverseHistory(tabID: tabID, delta: delta)
    }

    public func requestResync(tabID: FyreTabID) async {
        enum ResyncCommitOutcome {
            case committed(shouldDrain: Bool)
            case staleVersion
            case unavailable
        }

        for _ in 0..<3 {
            let snapshot: (tree: MutableTree, version: UInt64)? = state.withLock { state in
                guard !state.isShutdown, let tab = state.tabs[tabID] else {
                    return nil
                }
                return (tab.tree, tab.treeVersion)
            }
            guard let snapshot, let root = snapshot.tree.materialize() else {
                return
            }

            let outcome: ResyncCommitOutcome = state.withLock { state in
                guard !state.isShutdown, var tab = state.tabs[tabID] else {
                    return .unavailable
                }
                guard tab.treeVersion == snapshot.version else {
                    return .staleVersion
                }
                let seq = tab.allocateSequence()
                state.tabs[tabID] = tab
                let commit = RenderCommit(tabID: tabID, sequence: seq, ops: [.resetDocument(root: root)])
                let drain = Self.enqueueDelivery(.commit(commit), in: &state)
                return .committed(shouldDrain: drain)
            }
            switch outcome {
            case let .committed(shouldDrain):
                if shouldDrain {
                    drainDeliveriesLoop()
                }
                return
            case .unavailable:
                return
            case .staleVersion:
                continue
            }
        }

        // Contended fallback: materialize atomically under lock so resync always terminates cleanly.
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown,
                  let commit = state.tabs[tabID]?.makeResyncCommit(tabID: tabID) else {
                return false
            }
            return Self.enqueueDelivery(.commit(commit), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {
        let isOpen = state.withLock { !$0.isShutdown && $0.tabs[tabID] != nil }
        guard isOpen else {
            return
        }

        switch event {
        case let .editControl(nodeID, controlState):
            emitOps(tabID: tabID, ops: [.setControlState(nodeID: nodeID, state: controlState)])

        case let .attributeMutation(nodeID, name, value, _, _):
            if let value {
                emitOps(tabID: tabID, ops: [.setAttribute(nodeID: nodeID, name: name, value: value)])
            } else {
                emitOps(tabID: tabID, ops: [.removeAttribute(nodeID: nodeID, name: name)])
            }

        case let .hover(nodeID, isHovering):
            let shouldRecompute = state.withLock { state -> Bool in
                guard !state.isShutdown, var tab = state.tabs[tabID] else { return false }
                guard tab.tree.setHoverState(nodeID: nodeID, isHovering: isHovering) else { return false }
                tab.treeVersion &+= 1
                state.tabs[tabID] = tab
                return tab.isVSSActive
            }
            if shouldRecompute {
                recomputeStylesIfNeeded(for: tabID, forceRecompile: false)
            }

        case let .focus(targetID):
            let shouldRecompute = state.withLock { state -> Bool in
                guard !state.isShutdown, var tab = state.tabs[tabID] else { return false }
                guard tab.tree.setFocusTarget(targetID) else { return false }
                tab.treeVersion &+= 1
                state.tabs[tabID] = tab
                return tab.isVSSActive
            }
            if shouldRecompute {
                recomputeStylesIfNeeded(for: tabID, forceRecompile: false)
            }

        case .activate, .key, .ime, .customEvent:
            break
        }

        let handlers: [InputHandler] = state.withLock { state in
            guard !state.isShutdown, state.tabs[tabID] != nil else { return [] }
            return state.inputHandlers
        }
        for handler in handlers {
            let isAlive = state.withLock { !$0.isShutdown && $0.tabs[tabID] != nil }
            guard isAlive else { break }
            handler(self, tabID, event)
        }
    }

    public func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async {
        let handlers: [DialogResponseHandler] = state.withLock { state in
            guard !state.isShutdown else { return [] }
            state.dialogResponses[requestID] = response
            return state.dialogResponseHandlers
        }
        for handler in handlers {
            let isAlive = state.withLock { !$0.isShutdown }
            guard isAlive else { break }
            handler(self, requestID, response)
        }
    }

    public func notifyLayoutUpdated(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.tabs[tabID] != nil else { return }
            state.layoutUpdateCount += 1
        }
    }

    public func setVisibility(tabID: FyreTabID, visible: Bool) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.tabs[tabID]?.isVisible = visible
        }
    }

    public func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async {
        let shouldRecompute = state.withLock { state -> Bool in
            guard !state.isShutdown, var tab = state.tabs[tabID] else { return false }
            let changed = !tab.hasExplicitViewport || tab.viewport != metrics
            tab.viewport = metrics
            tab.hasExplicitViewport = true
            state.tabs[tabID] = tab
            return changed && tab.isVSSActive
        }
        if shouldRecompute {
            recomputeStylesIfNeeded(for: tabID, forceRecompile: false)
        }
    }

    public func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.tabs[tabID]?.cssEnv = env
        }
    }

    public func setPreferences(_ preferences: FyreUserPreferences) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.preferences = preferences
        }
    }

    public func setClientProfile(_ profile: FyreClientProfile) async {
        let (handlers, activeVSSTabIDs): ([ClientProfileHandler], [FyreTabID]) = state.withLock { state in
            guard !state.isShutdown, state.clientProfile != profile else {
                return ([], [])
            }
            state.clientProfile = profile
            state.profileVersion &+= 1
            let tabIDs = state.tabs.compactMap { $0.value.isVSSActive ? $0.key : nil }.sorted()
            return (state.clientProfileHandlers, tabIDs)
        }
        for tabID in activeVSSTabIDs {
            recomputeStylesIfNeeded(for: tabID, forceRecompile: false)
        }
        for handler in handlers {
            let isAlive = state.withLock { !$0.isShutdown }
            guard isAlive else { break }
            handler(self, profile)
        }
    }

    public func setDialectCapabilities(_ capabilities: FyreDialectCapabilities) async {
        let (evicted, activeVSSTabIDs, dialectChanged): (FyreDialectCapabilities?, [FyreTabID], Bool) = state.withLock { state in
            guard !state.isShutdown else {
                return (nil, [], false)
            }
            let old = state.dialectCapabilities
            let oldDialect = old?.dialect.lowercased() ?? "swiftui"
            let newDialect = capabilities.dialect.lowercased()
            state.dialectCapabilities = capabilities
            state.capabilitiesVersion &+= 1
            state.supportsCache = VSSSupportsCache()
            let tabIDs = state.tabs.compactMap { $0.value.isVSSActive ? $0.key : nil }.sorted()
            return (old, tabIDs, oldDialect != newDialect)
        }
        withExtendedLifetime(evicted) {}
        for tabID in activeVSSTabIDs {
            recomputeStylesIfNeeded(for: tabID, forceRecompile: dialectChanged)
        }
    }

    public func setNetworkReachability(_ reachability: FyreReachabilityState) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.recordedReachabilityStates.append(reachability)
        }
    }

    public func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.memoryPressureEvents.append(level)
        }
    }

    public func flushStorage() async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.flushStorageCount += 1
        }
    }

    public func registerCapability(_ provider: any FyreCapabilityProvider) async {
        let capabilityID = provider.capabilityID
        let evicted: (any FyreCapabilityProvider)? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            return state.capabilities.updateValue(provider, forKey: capabilityID)
        }
        withExtendedLifetime(evicted) {}
    }

    public func unregisterCapability(id: String) async {
        let evicted: (any FyreCapabilityProvider)? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            return state.capabilities.removeValue(forKey: id)
        }
        withExtendedLifetime(evicted) {}
    }

    // MARK: - Inspection Helpers

    public func geometrySnapshot(for tabID: FyreTabID) -> GeometrySnapshot? {
        state.withLock { $0.tabs[tabID]?.geometry }
    }

    public func currentRoot(for tabID: FyreTabID) -> FyreSubtreeNode? {
        // Snapshot the CoW MutableTree in O(1) under lock and materialize outside the global Mutex.
        let treeSnapshot = state.withLock { $0.tabs[tabID]?.tree }
        return treeSnapshot?.materialize()
    }

    public func currentURL(for tabID: FyreTabID) -> URL? {
        state.withLock { state in
            guard let tab = state.tabs[tabID],
                  tab.currentIndex >= 0,
                  tab.currentIndex < tab.history.count else {
                return nil
            }
            return tab.history[tab.currentIndex].url
        }
    }

    public func canGoBack(tabID: FyreTabID) -> Bool {
        state.withLock { state in
            guard let tab = state.tabs[tabID] else { return false }
            return tab.currentIndex > 0
        }
    }

    public func canGoForward(tabID: FyreTabID) -> Bool {
        state.withLock { state in
            guard let tab = state.tabs[tabID] else { return false }
            return tab.currentIndex >= 0 && tab.currentIndex + 1 < tab.history.count
        }
    }

    public func dialogResponse(for requestID: UInt64) -> FyreDialogResponse? {
        state.withLock { $0.dialogResponses[requestID] }
    }

    public var currentClientProfile: FyreClientProfile {
        state.withLock { $0.clientProfile }
    }

    public func lastRequestAcceptHeader(for tabID: FyreTabID) -> String? {
        state.withLock { $0.tabs[tabID]?.lastRequestAcceptHeader }
    }

    // MARK: - Internal Implementation

    private static func preservedModalHint(from hint: FyrePresentationHint?) -> FyrePresentationHint? {
        switch hint {
        case .sheet, .fullScreenCover:
            return hint
        case .push, .replace, .popToRoot, nil:
            return nil
        }
    }

    private static func candidateRouteKeys(for url: URL) -> [String] {
        let fullKey = url.absoluteString
        let rawPath = url.path.isEmpty ? "/" : url.path
        if rawPath.count > 1 && rawPath.hasSuffix("/") {
            return [fullKey, rawPath, String(rawPath.dropLast())]
        }
        return [fullKey, rawPath]
    }

    private func invokeNegotiatedHandler(
        _ handler: NegotiatedRouteHandler,
        url: URL,
        profile: FyreClientProfile,
        acceptHeader: String
    ) -> String {
        let parsed = FyreAcceptHeader.parse(acceptHeader, fallbackProfile: profile)
            ?? FyreAcceptHeader(
                rawHeader: acceptHeader,
                mediaType: FyreMediaType.swiftUIVML,
                quality: 1.0,
                parameters: Dictionary(uniqueKeysWithValues: profile.orderedParameters),
                profile: profile
            )
        return handler(url, acceptHeader, parsed)
    }

    private func resolveOfflineCachedRoute(for url: URL, tabID: FyreTabID? = nil) -> String? {
        let candidateKeys = Self.candidateRouteKeys(for: url)
        let (dynamicHandler, staticVML, profile) = state.withLock {
            state -> (NegotiatedRouteHandler?, String?, FyreClientProfile) in
            let currentProfile = state.clientProfile
            guard !state.isShutdown else {
                return (nil, nil, currentProfile)
            }
            for key in candidateKeys {
                if let handler = state.dynamicOfflineCachedRoutes[key] {
                    return (handler, nil, currentProfile)
                }
                if let vml = state.staticOfflineCachedRoutes[key] {
                    return (nil, vml, currentProfile)
                }
            }
            return (nil, nil, currentProfile)
        }

        let acceptHeader = profile.acceptHeaderValue
        if let tabID {
            state.withLock { state in
                guard !state.isShutdown else { return }
                state.tabs[tabID]?.lastRequestAcceptHeader = acceptHeader
            }
        }

        if let dynamicHandler {
            return invokeNegotiatedHandler(dynamicHandler, url: url, profile: profile, acceptHeader: acceptHeader)
        }
        return staticVML
    }

    private func resolveRoute(for url: URL, tabID: FyreTabID? = nil) -> RouteResolution {
        let candidateKeys = Self.candidateRouteKeys(for: url)
        let (dynamicHandler, staticVML, failureSpec, isOffline, profile) = state.withLock {
            state -> (NegotiatedRouteHandler?, String?, RouteFailureSpec?, Bool, FyreClientProfile) in
            let currentProfile = state.clientProfile
            guard !state.isShutdown else {
                return (nil, nil, nil, false, currentProfile)
            }
            if state.isSimulatedOffline {
                for key in candidateKeys {
                    if let handler = state.dynamicOfflineCachedRoutes[key] {
                        return (handler, nil, nil, true, currentProfile)
                    }
                    if let vml = state.staticOfflineCachedRoutes[key] {
                        return (nil, vml, nil, true, currentProfile)
                    }
                }
                return (nil, nil, nil, true, currentProfile)
            }

            for key in candidateKeys {
                if let spec = state.failingRoutes[key] {
                    return (nil, nil, spec, false, currentProfile)
                }
                if let handler = state.dynamicRoutes[key] {
                    return (handler, nil, nil, false, currentProfile)
                }
                if let vml = state.staticRoutes[key] {
                    return (nil, vml, nil, false, currentProfile)
                }
            }

            // Fallback to offline-cached routes while online if no dedicated online route exists.
            for key in candidateKeys {
                if let handler = state.dynamicOfflineCachedRoutes[key] {
                    return (handler, nil, nil, false, currentProfile)
                }
                if let vml = state.staticOfflineCachedRoutes[key] {
                    return (nil, vml, nil, false, currentProfile)
                }
            }

            return (nil, nil, nil, false, currentProfile)
        }

        let acceptHeader = profile.acceptHeaderValue
        if let tabID {
            state.withLock { state in
                guard !state.isShutdown else { return }
                state.tabs[tabID]?.lastRequestAcceptHeader = acceptHeader
            }
        }

        if let failureSpec {
            return .failure(
                FyreNavigationFailure(
                    url: url,
                    message: failureSpec.message,
                    statusCode: failureSpec.statusCode,
                    isOffline: failureSpec.isOffline
                )
            )
        }

        if let dynamicHandler {
            return .vml(invokeNegotiatedHandler(dynamicHandler, url: url, profile: profile, acceptHeader: acceptHeader))
        }
        if let staticVML {
            return .vml(staticVML)
        }
        if isOffline {
            return .failure(
                FyreNavigationFailure(
                    url: url,
                    message: Self.offlineErrorMessage,
                    statusCode: nil,
                    isOffline: true
                )
            )
        }
        return .notFound
    }

    private func traverseHistory(tabID: FyreTabID, delta: Int) {
        guard delta != 0 else {
            return
        }
        let target: (index: Int, entry: HistoryEntry, expectedGeneration: UInt64)? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            return state.tabs[tabID]?.reserveTraversal(delta: delta)
        }

        guard let target else {
            return
        }

        commitVML(
            target.entry.vml,
            into: tabID,
            url: target.entry.url,
            presentationHint: Self.preservedModalHint(from: target.entry.presentationHint),
            historyMode: .traverse(
                targetIndex: target.index,
                expectedGeneration: target.expectedGeneration,
                expectedEntryKey: target.entry.key
            )
        )
    }

    @discardableResult
    private func commitVML(
        _ vml: String,
        into tabID: FyreTabID,
        url: URL,
        presentationHint: FyrePresentationHint?,
        historyMode: HistoryMode
    ) -> RenderCommit? {
        switch historyMode {
        case .push, .pushOrHint:
            let canProceed = state.withLock { state -> Bool in
                guard !state.isShutdown, let tab = state.tabs[tabID] else {
                    return false
                }
                return tab.canCommit(historyMode: historyMode)
            }
            guard canProceed else {
                return nil
            }
        case .reloadCurrent, .traverse:
            break
        }

        // Parse outside the lock with 0-based relative node IDs.
        let relativeRoot: FyreSubtreeNode
        let relativeCount: UInt64
        do {
            let parsed = try LocalVMLParser.parseRelative(vml)
            relativeRoot = parsed.root
            relativeCount = parsed.nodeCount
        } catch {
            let description = (error as? LocalVMLParseError)?.description ?? error.localizedDescription
            let shouldDrain = state.withLock { state -> Bool in
                guard !state.isShutdown, let tab = state.tabs[tabID] else {
                    return false
                }
                switch historyMode {
                case .pushOrHint:
                    break
                case .push, .reloadCurrent:
                    guard tab.canCommit(historyMode: historyMode) else {
                        return false
                    }
                case let .traverse(_, expectedGeneration, _):
                    guard state.tabs[tabID]?.rollbackPendingTraversal(expectedGeneration: expectedGeneration) == true else {
                        return false
                    }
                }
                let d1 = Self.enqueueDelivery(.console(level: .error, message: description), in: &state)
                let d2 = Self.enqueueDelivery(
                    .navigationFailure(
                        tabID: tabID,
                        failure: FyreNavigationFailure(
                            url: url,
                            message: description,
                            statusCode: nil,
                            isOffline: false
                        )
                    ),
                    in: &state
                )
                return d1 || d2
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
            return nil
        }

        let extractedTitle = Self.extractTitle(from: relativeRoot)

        // Reserve a non-zero ID range atomically (O(1) under lock) and snapshot VSS inputs,
        // then remap, parse/resolve VSS, and build the MutableTree completely outside the global Mutex.
        let vssSnapshot: (
            baseID: FyreNodeID,
            profile: FyreClientProfile,
            profileVersion: UInt64,
            viewport: FyreViewportMetrics?,
            capabilities: FyreDialectCapabilities?,
            capabilitiesVersion: UInt64,
            supportsCache: VSSSupportsCache
        )? = state.withLock { state in
            guard !state.isShutdown,
                  var tab = state.tabs[tabID],
                  tab.canCommit(historyMode: historyMode) else {
                return nil
            }
            let baseID = Self.reserveNodeIDRange(nextNodeID: &tab.nextNodeID, count: relativeCount)
            state.tabs[tabID] = tab
            return (
                baseID,
                state.clientProfile,
                state.profileVersion,
                tab.effectiveViewport,
                state.dialectCapabilities,
                state.capabilitiesVersion,
                state.supportsCache
            )
        }
        guard let vssSnapshot else {
            return nil
        }

        let remappedUnstyledRoot = Self.remapNodeIDs(relativeRoot, offset: vssSnapshot.baseID)
        let vssPrepared = prepareVSSForDocument(
            root: remappedUnstyledRoot,
            documentURL: url,
            profile: vssSnapshot.profile,
            viewport: vssSnapshot.viewport,
            capabilities: vssSnapshot.capabilities,
            supportsCache: vssSnapshot.supportsCache
        )
        let remappedRoot = vssPrepared.styledRoot

        var builtTree = MutableTree()
        guard builtTree.reset(from: remappedRoot) else {
            return nil
        }

        let emittedFontFaceSet = Set(vssPrepared.activeFontFaces.map(\.descriptor))

        let (commit, shouldDrain, needsPostCommitRecompute, oldTree): (RenderCommit?, Bool, Bool, MutableTree?) = state.withLock { state in
            guard !state.isShutdown,
                  let result = state.tabs[tabID]?.commitPreparedTree(
                    tabID: tabID,
                    remappedRoot: remappedRoot,
                    builtTree: builtTree,
                    vml: vml,
                    url: url,
                    extractedTitle: extractedTitle,
                    presentationHint: presentationHint,
                    historyMode: historyMode,
                    isVSSActive: vssPrepared.isVSSActive,
                    vssCompiledStylesheets: vssPrepared.compiled,
                    emittedFontFaces: emittedFontFaceSet
                  ) else {
                return (nil, false, false, nil)
            }
            var drain = false
            for diag in vssPrepared.diagnostics {
                let level: FyreConsoleLevel = diag.severity == .warning ? .warning : .info
                if Self.enqueueDelivery(.console(level: level, message: diag.message), in: &state) {
                    drain = true
                }
            }
            for fontFace in vssPrepared.activeFontFaces {
                if Self.enqueueDelivery(.fontFace(fontFace), in: &state) {
                    drain = true
                }
            }
            if Self.enqueueDelivery(.commit(result.commit), in: &state) {
                drain = true
            }
            if Self.enqueueDelivery(.navigation(result.navEvent), in: &state) {
                drain = true
            }

            let environmentShifted = vssPrepared.isVSSActive && (
                state.profileVersion != vssSnapshot.profileVersion
                    || state.capabilitiesVersion != vssSnapshot.capabilitiesVersion
                    || state.tabs[tabID]?.effectiveViewport != vssSnapshot.viewport
            )
            return (result.commit, drain, environmentShifted, result.oldTree)
        }
        withExtendedLifetime(oldTree) {}

        if shouldDrain {
            drainDeliveriesLoop()
        }
        if needsPostCommitRecompute {
            recomputeStylesIfNeeded(for: tabID, forceRecompile: false)
        }
        return commit
    }

    // MARK: - VSS 1.0 Document Resolution & Incremental Reactivity

    private struct PreparedDocumentVSS {
        let isVSSActive: Bool
        let styledRoot: FyreSubtreeNode
        let compiled: VSSCompiledStylesheetSet
        let activeFontFaces: [FyreFontFacePayload]
        let diagnostics: [VSSDiagnostic]
    }

    private func lookupStylesheet(for url: URL, rawHref: String?) -> StylesheetLookup {
        var keys = Self.candidateRouteKeys(for: url)
        if let rawHref, !rawHref.isEmpty, !keys.contains(rawHref) {
            keys.append(rawHref)
        }
        return state.withLock { state in
            guard !state.isShutdown else { return .unregistered }
            if state.isSimulatedOffline {
                for key in keys {
                    if let cached = state.offlineCachedStylesheets[key] {
                        return .loaded(cached)
                    }
                }
                return .offlineMiss
            }
            for key in keys {
                if let failure = state.failingStylesheets[key] {
                    return .failed(statusCode: failure.statusCode, message: failure.message)
                }
                if let sheet = state.staticStylesheets[key] {
                    return .loaded(sheet)
                }
            }
            for key in keys {
                if let cached = state.offlineCachedStylesheets[key] {
                    return .loaded(cached)
                }
            }
            return .unregistered
        }
    }

    private func prepareVSSForDocument(
        root: FyreSubtreeNode,
        documentURL: URL,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?,
        capabilities: FyreDialectCapabilities?,
        supportsCache: VSSSupportsCache
    ) -> PreparedDocumentVSS {
        let activeDialect = capabilities?.dialect.lowercased() ?? "swiftui"
        let extraction = extractStylesheetSources(
            from: root,
            documentURL: documentURL,
            activeDialect: activeDialect
        )

        let isVSSActive = extraction.loadedAnyStylesheet || extraction.hasInlineVSSFeature
        guard isVSSActive else {
            return PreparedDocumentVSS(
                isVSSActive: false,
                styledRoot: root,
                compiled: .empty,
                activeFontFaces: [],
                diagnostics: extraction.diagnostics
            )
        }

        let compiled = LocalVSSEngine.compile(
            sources: extraction.sources,
            activeDialect: activeDialect
        ) { [self] importURL in
            switch self.lookupStylesheet(for: importURL, rawHref: nil) {
            case let .loaded(sheet):
                return .loaded(vss: sheet.vss, contentType: sheet.contentType)
            case let .failed(statusCode, message):
                let statusDesc = statusCode.map { "HTTP \($0): " } ?? ""
                return .failed(message: "\(statusDesc)\(message)")
            case .offlineMiss:
                return .failed(message: Self.offlineErrorMessage)
            case .unregistered:
                return .notFound
            }
        }

        let resolution = LocalVSSEngine.resolve(
            root: root,
            compiled: compiled,
            profile: profile,
            viewport: viewport,
            capabilities: capabilities,
            supportsCache: supportsCache
        )

        let styledRoot = LocalVSSEngine.attachResolvedStyles(
            root,
            resolvedByNodeID: resolution.statementsByNodeID
        )

        var allDiagnostics = extraction.diagnostics
        allDiagnostics.append(contentsOf: compiled.diagnostics)
        allDiagnostics.append(contentsOf: resolution.diagnostics)

        return PreparedDocumentVSS(
            isVSSActive: true,
            styledRoot: styledRoot,
            compiled: compiled,
            activeFontFaces: resolution.activeFontFaces,
            diagnostics: allDiagnostics
        )
    }

    private struct StylesheetExtraction {
        var sources: [VSSStylesheetSource] = []
        var loadedAnyStylesheet: Bool = false
        var hasInlineVSSFeature: Bool = false
        var diagnostics: [VSSDiagnostic] = []
    }

    private func extractStylesheetSources(
        from root: FyreSubtreeNode,
        documentURL: URL,
        activeDialect: String
    ) -> StylesheetExtraction {
        var result = StylesheetExtraction()
        let baseURLForRelative: URL? = documentURL.scheme?.lowercased() == "about" ? nil : documentURL

        // Iterative pre-order walk, skipping `<template>` subtrees.
        var stack: [(node: FyreSubtreeNode, inHead: Bool)] = [(root, false)]
        while let (node, inHead) = stack.popLast() {
            if node.kind == .template {
                continue
            }

            let lowerTag = node.kind == .element ? node.tagName.lowercased() : ""
            let nextInHead = inHead || lowerTag == "head"

            if node.kind == .element {
                if lowerTag == "link" {
                    let relTokens = (node.attributes["rel"] ?? "")
                        .lowercased()
                        .split(whereSeparator: { $0.isWhitespace })
                    if relTokens.contains("stylesheet") && !relTokens.contains("alternate"),
                       let rawHref = node.attributes["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !rawHref.isEmpty
                    {
                        let typeAttr = node.attributes["type"]
                        if LocalVSSEngine.isContentTypeCompatible(typeAttr, activeDialect: activeDialect) {
                            if let resolvedURL = LocalVSSParser.resolveAndSanitizeURL(
                                rawHref,
                                baseURL: baseURLForRelative,
                                allowDataScheme: false
                            ) {
                                switch lookupStylesheet(for: resolvedURL, rawHref: rawHref) {
                                case let .loaded(sheet):
                                    if LocalVSSEngine.isContentTypeCompatible(sheet.contentType, activeDialect: activeDialect) {
                                        result.sources.append(
                                            VSSStylesheetSource(
                                                vss: sheet.vss,
                                                url: resolvedURL,
                                                contentType: sheet.contentType
                                            )
                                        )
                                        result.loadedAnyStylesheet = true
                                    } else {
                                        result.diagnostics.append(
                                            VSSDiagnostic(
                                                severity: .info,
                                                message: "Skipped VSS stylesheet '\(rawHref)' with foreign dialect Content-Type '\(sheet.contentType)'."
                                            )
                                        )
                                    }

                                case let .failed(statusCode, message):
                                    let statusDesc = statusCode.map { " (HTTP \($0))" } ?? ""
                                    result.diagnostics.append(
                                        VSSDiagnostic(
                                            severity: .warning,
                                            message: "Failed to load VSS stylesheet '\(rawHref)'\(statusDesc): \(message)"
                                        )
                                    )

                                case .offlineMiss:
                                    result.diagnostics.append(
                                        VSSDiagnostic(
                                            severity: .warning,
                                            message: "Failed to load VSS stylesheet '\(rawHref)': \(Self.offlineErrorMessage)"
                                        )
                                    )

                                case .unregistered:
                                    // Unregistered online <link rel="stylesheet"> renders cleanly without warnings.
                                    break
                                }
                            } else {
                                result.diagnostics.append(
                                    VSSDiagnostic(
                                        severity: .warning,
                                        message: "Rejected unsafe or invalid VSS stylesheet href '\(rawHref)'."
                                    )
                                )
                            }
                        }
                    }
                    continue
                }

                if lowerTag == "style" {
                    let typeAttr = node.attributes["type"]
                    if LocalVSSEngine.isContentTypeCompatible(typeAttr, activeDialect: activeDialect) {
                        let inlineCSS = node.children
                            .filter { $0.kind == .text }
                            .map(\.textValue)
                            .joined()
                        result.sources.append(
                            VSSStylesheetSource(
                                vss: inlineCSS,
                                url: baseURLForRelative,
                                contentType: typeAttr
                            )
                        )
                        result.loadedAnyStylesheet = true
                    }
                    continue
                }

                if !nextInHead,
                   !result.hasInlineVSSFeature,
                   let inlineStyle = node.attributes["style"],
                   Self.containsInlineVSSFeature(inlineStyle)
                {
                    result.hasInlineVSSFeature = true
                }
            }

            for child in node.children.reversed() {
                stack.append((child, nextInHead))
            }
        }

        return result
    }

    private func recomputeStylesIfNeeded(for tabID: FyreTabID, forceRecompile: Bool) {
        enum RecomputeOutcome {
            case done(shouldDrain: Bool)
            case stale
            case unavailable
        }

        var needsRecompile = forceRecompile

        for _ in 0..<3 {
            let snapshot: (
                tree: MutableTree,
                treeVersion: UInt64,
                vssGeneration: UInt64,
                isVSSActive: Bool,
                compiled: VSSCompiledStylesheetSet,
                documentURL: URL,
                profile: FyreClientProfile,
                viewport: FyreViewportMetrics?,
                capabilities: FyreDialectCapabilities?,
                supportsCache: VSSSupportsCache
            )? = state.withLock { state in
                guard !state.isShutdown, let tab = state.tabs[tabID] else {
                    return nil
                }
                guard tab.isVSSActive || needsRecompile else {
                    return nil
                }
                return (
                    tab.tree,
                    tab.treeVersion,
                    tab.vssGeneration,
                    tab.isVSSActive,
                    tab.vssCompiledStylesheets,
                    tab.vssDocumentURL,
                    state.clientProfile,
                    tab.effectiveViewport,
                    state.dialectCapabilities,
                    state.supportsCache
                )
            }

            guard let snapshot, let root = snapshot.tree.materialize() else {
                return
            }

            // Compute styles completely outside the global host Mutex.
            let activeDialect = snapshot.capabilities?.dialect.lowercased() ?? "swiftui"
            var nextCompiled = snapshot.compiled
            var nextIsVSSActive = snapshot.isVSSActive
            var extraDiagnostics: [VSSDiagnostic] = []

            if needsRecompile || nextCompiled.activeDialect != activeDialect {
                let extraction = extractStylesheetSources(
                    from: root,
                    documentURL: snapshot.documentURL,
                    activeDialect: activeDialect
                )
                extraDiagnostics.append(contentsOf: extraction.diagnostics)
                nextIsVSSActive = extraction.loadedAnyStylesheet || extraction.hasInlineVSSFeature
                if nextIsVSSActive {
                    nextCompiled = LocalVSSEngine.compile(
                        sources: extraction.sources,
                        activeDialect: activeDialect
                    ) { [self] importURL in
                        switch self.lookupStylesheet(for: importURL, rawHref: nil) {
                        case let .loaded(sheet):
                            return .loaded(vss: sheet.vss, contentType: sheet.contentType)
                        case let .failed(statusCode, message):
                            let statusDesc = statusCode.map { "HTTP \($0): " } ?? ""
                            return .failed(message: "\(statusDesc)\(message)")
                        case .offlineMiss:
                            return .failed(message: Self.offlineErrorMessage)
                        case .unregistered:
                            return .notFound
                        }
                    }
                    extraDiagnostics.append(contentsOf: nextCompiled.diagnostics)
                } else {
                    nextCompiled = .empty
                }
            }

            guard nextIsVSSActive else {
                return
            }

            let resolution = LocalVSSEngine.resolve(
                root: root,
                compiled: nextCompiled,
                profile: snapshot.profile,
                viewport: snapshot.viewport,
                capabilities: snapshot.capabilities,
                supportsCache: snapshot.supportsCache
            )

            let previousStyles = snapshot.tree.resolvedStylesSnapshot()
            let diff = LocalVSSEngine.buildInternedStyleDiff(
                previous: previousStyles,
                current: resolution.resolvedStyles
            )

            let outcome: RecomputeOutcome = state.withLock { state in
                guard !state.isShutdown, var tab = state.tabs[tabID] else {
                    return .unavailable
                }
                guard tab.treeVersion == snapshot.treeVersion,
                      tab.vssGeneration == snapshot.vssGeneration
                else {
                    return .stale
                }

                if needsRecompile || tab.vssCompiledStylesheets.activeDialect != activeDialect {
                    tab.vssCompiledStylesheets = nextCompiled
                    tab.isVSSActive = nextIsVSSActive
                    tab.vssGeneration &+= 1
                }

                var drain = false
                for diag in extraDiagnostics {
                    let level: FyreConsoleLevel = diag.severity == .warning ? .warning : .info
                    if Self.enqueueDelivery(.console(level: level, message: diag.message), in: &state) {
                        drain = true
                    }
                }
                for diag in resolution.diagnostics {
                    let level: FyreConsoleLevel = diag.severity == .warning ? .warning : .info
                    if Self.enqueueDelivery(.console(level: level, message: diag.message), in: &state) {
                        drain = true
                    }
                }
                for fontFace in resolution.activeFontFaces {
                    if tab.emittedFontFaces.insert(fontFace.descriptor).inserted {
                        if Self.enqueueDelivery(.fontFace(fontFace), in: &state) {
                            drain = true
                        }
                    }
                }

                if !diff.isEmpty {
                    let seq = tab.allocateSequence()
                    tab.tree.apply(ops: diff.ops, styleTable: diff.styleTable)
                    tab.treeVersion &+= 1
                    let commit = RenderCommit(
                        tabID: tabID,
                        sequence: seq,
                        ops: diff.ops,
                        styleTable: diff.styleTable
                    )
                    if Self.enqueueDelivery(.commit(commit), in: &state) {
                        drain = true
                    }
                }

                state.tabs[tabID] = tab
                return .done(shouldDrain: drain)
            }

            switch outcome {
            case let .done(shouldDrain):
                if shouldDrain {
                    drainDeliveriesLoop()
                }
                return
            case .unavailable:
                return
            case .stale:
                needsRecompile = forceRecompile
                continue
            }
        }
    }

    private static func opsRequireVSSRecompute(_ ops: [RenderOp]) -> Bool {
        for op in ops {
            switch op {
            case .resetDocument, .insertSubtree, .removeNode,
                 .setAttribute, .removeAttribute, .setText,
                 .setControlState, .setFocus, .setInteractionStates:
                return true
            case .scrollTo, .scrollIntoView, .setResolvedStyles, .setInternedStyles:
                continue
            }
        }
        return false
    }

    private static func opsSubtreesContainStylesheetElement(_ ops: [RenderOp]) -> Bool {
        func subtreeContainsStylesheetElement(_ root: FyreSubtreeNode) -> Bool {
            var stack: [FyreSubtreeNode] = [root]
            var seenIDs: Set<FyreNodeID> = []
            while let current = stack.popLast() {
                guard seenIDs.insert(current.id).inserted else {
                    // Duplicate-ID DAGs are rejected atomically by MutableTree.
                    return false
                }
                if current.kind == .element {
                    let lower = current.tagName.lowercased()
                    if lower == "style" || lower == "link" {
                        return true
                    }
                }
                for child in current.children {
                    stack.append(child)
                }
            }
            return false
        }

        for op in ops {
            switch op {
            case let .resetDocument(root):
                if subtreeContainsStylesheetElement(root) { return true }
            case let .insertSubtree(_, _, node):
                if subtreeContainsStylesheetElement(node) { return true }
            default:
                continue
            }
        }
        return false
    }

    private static func opsMutateExistingStylesheetNode(_ ops: [RenderOp], in tree: MutableTree) -> Bool {
        func isStylesheetNode(_ id: FyreNodeID) -> Bool {
            guard let node = tree.nodes[id] else { return false }
            if node.kind == .element {
                let lower = node.tagName.lowercased()
                return lower == "style" || lower == "link"
            }
            if node.kind == .text, let parentID = node.parentID, let parent = tree.nodes[parentID] {
                return parent.kind == .element && parent.tagName.lowercased() == "style"
            }
            return false
        }

        for op in ops {
            switch op {
            case let .insertSubtree(parentID, _, _):
                if isStylesheetNode(parentID) { return true }
            case let .removeNode(nodeID):
                if isStylesheetNode(nodeID) { return true }
            case let .setAttribute(nodeID, _, _), let .removeAttribute(nodeID, _), let .setText(nodeID, _):
                if isStylesheetNode(nodeID) { return true }
            default:
                continue
            }
        }
        return false
    }

    private static func opsIntroduceInlineVSS(_ ops: [RenderOp]) -> Bool {
        for op in ops {
            switch op {
            case let .setAttribute(_, name, value) where name == "style":
                if containsInlineVSSFeature(value) { return true }
            case let .insertSubtree(_, _, root), let .resetDocument(root):
                var stack: [FyreSubtreeNode] = [root]
                var seenIDs: Set<FyreNodeID> = []
                while let node = stack.popLast() {
                    guard seenIDs.insert(node.id).inserted else {
                        // Duplicate-ID DAGs are rejected atomically by MutableTree.
                        break
                    }
                    if node.kind == .template { continue }
                    if node.kind == .element, let style = node.attributes["style"], containsInlineVSSFeature(style) {
                        return true
                    }
                    for child in node.children {
                        stack.append(child)
                    }
                }
            default:
                continue
            }
        }
        return false
    }

    private static func containsInlineVSSFeature(_ rawStyle: String) -> Bool {
        guard !rawStyle.isEmpty else { return false }
        let lower = rawStyle.lowercased()
        if lower.contains("var(") || lower.contains("attr(") || rawStyle.contains("--") {
            return true
        }
        // Check for standalone `reset` statement (e.g. `reset;` or `reset` at statement boundary).
        let parsed = LocalVSSParser.parseInlineStyle(rawStyle)
        return parsed.statements.contains(.reset)
    }

    private static func extractTitle(from root: FyreSubtreeNode) -> String? {
        var stack: [FyreSubtreeNode] = [root]
        while let node = stack.popLast() {
            if node.kind == .template {
                continue
            }
            if let navTitle = node.attributes["navigationTitle"], !navTitle.isEmpty {
                return navTitle
            }
            if node.kind == .element && node.tagName.lowercased() == "title" {
                let text = node.children
                    .filter { $0.kind == .text }
                    .map(\.textValue)
                    .joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return text
                }
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    // MARK: - Node ID Helpers

    private static func reserveNodeIDRange(nextNodeID: inout FyreNodeID, count: UInt64) -> FyreNodeID {
        if nextNodeID == 0 {
            nextNodeID = 1
        }
        let (end, overflow) = nextNodeID.addingReportingOverflow(count)
        if overflow || end == 0 {
            let base: FyreNodeID = 1
            let (wrappedEnd, wrappedOverflow) = base.addingReportingOverflow(count)
            nextNodeID = (wrappedOverflow || wrappedEnd == 0) ? 1 : wrappedEnd
            return base
        } else {
            let base = nextNodeID
            nextNodeID = end
            return base
        }
    }

    private static func advanceNextNodeID(_ nextNodeID: inout FyreNodeID, with scan: NodeIDScan) {
        if let maxFinite = scan.maxFiniteID {
            let candidate = maxFinite &+ 1
            if candidate > nextNodeID {
                nextNodeID = candidate
            }
        }
        if scan.sawMaxValue && (nextNodeID == 0 || nextNodeID == UInt64.max) {
            nextNodeID = 1
        }
        if nextNodeID == 0 {
            nextNodeID = 1
        }
    }

    private static func scanNodeIDs(in ops: [RenderOp]) -> NodeIDScan {
        var scan = NodeIDScan()
        var stack: [FyreSubtreeNode] = []
        var opSeenIDs: Set<FyreNodeID> = []
        for op in ops {
            stack.removeAll(keepingCapacity: true)
            opSeenIDs.removeAll(keepingCapacity: true)
            switch op {
            case let .resetDocument(root):
                stack.append(root)
            case let .insertSubtree(_, _, node):
                stack.append(node)
            default:
                continue
            }
            var opScan = NodeIDScan()
            var hasDuplicateID = false
            while let node = stack.popLast() {
                guard opSeenIDs.insert(node.id).inserted else {
                    hasDuplicateID = true
                    break
                }
                if node.id == UInt64.max {
                    opScan.sawMaxValue = true
                } else if let current = opScan.maxFiniteID {
                    if node.id > current {
                        opScan.maxFiniteID = node.id
                    }
                } else {
                    opScan.maxFiniteID = node.id
                }
                for child in node.children {
                    stack.append(child)
                }
            }
            // Subtrees with duplicate node IDs are rejected atomically by MutableTree,
            // so do not expand shared DAG branches or advance nextNodeID for them.
            if !hasDuplicateID {
                if opScan.sawMaxValue {
                    scan.sawMaxValue = true
                }
                if let candidate = opScan.maxFiniteID {
                    if let existing = scan.maxFiniteID {
                        if candidate > existing {
                            scan.maxFiniteID = candidate
                        }
                    } else {
                        scan.maxFiniteID = candidate
                    }
                }
            }
        }
        return scan
    }

    private static func remapNodeIDs(_ root: FyreSubtreeNode, offset: FyreNodeID) -> FyreSubtreeNode {
        guard offset != 0 else {
            return root
        }
        var stack: [(FyreSubtreeNode, Bool)] = [(root, false)]
        var results: [FyreSubtreeNode] = []
        while let (node, expanded) = stack.popLast() {
            if !expanded {
                stack.append((node, true))
                for child in node.children.reversed() {
                    stack.append((child, false))
                }
            } else {
                let count = node.children.count
                let remappedChildren: [FyreSubtreeNode]
                if count == 0 {
                    remappedChildren = []
                } else {
                    let startIndex = results.count - count
                    remappedChildren = Array(results[startIndex...])
                    results.removeLast(count)
                }
                results.append(
                    FyreSubtreeNode(
                        id: node.id &+ offset,
                        kind: node.kind,
                        tagName: node.tagName,
                        textValue: node.textValue,
                        attributes: node.attributes,
                        controlState: node.controlState,
                        interactionStates: node.interactionStates,
                        resolvedStyleStatements: node.resolvedStyleStatements,
                        children: remappedChildren
                    )
                )
            }
        }
        return results.last ?? root
    }

    // MARK: - FIFO Delivery Queue

    private static func enqueueDelivery(_ event: DeliveryEvent, in state: inout State) -> Bool {
        guard state.delegate != nil else {
            return false
        }
        state.pendingDeliveries.enqueue(event)
        if !state.isDelivering {
            state.isDelivering = true
            return true
        }
        return false
    }

    private func drainDeliveriesLoop() {
        while true {
            let next: (DeliveryEvent, (any FyreHostDelegate)?)? = state.withLock { state in
                guard let event = state.pendingDeliveries.dequeue() else {
                    state.isDelivering = false
                    return nil
                }
                return (event, state.delegate)
            }

            guard let (event, currentDelegate) = next else {
                return
            }
            guard let currentDelegate else {
                continue
            }

            switch event {
            case let .commit(commit):
                currentDelegate.hostDidEmitCommit(commit)
            case let .navigation(navEvent):
                currentDelegate.hostDidEmitNavigation(navEvent)
            case let .dialog(request):
                currentDelegate.hostDidRequestDialog(request)
            case let .console(level, message):
                currentDelegate.hostDidEmitConsole(level: level, message: message)
            case let .navigationFailure(tabID, failure):
                currentDelegate.hostDidFailNavigation(tabID: tabID, failure: failure)
            case let .connectionState(tabID, connectionState):
                currentDelegate.hostDidChangeConnectionState(tabID: tabID, state: connectionState)
            case let .fontFace(payload):
                currentDelegate.hostDidDeclareFontFace(payload)
            }
        }
    }
}
