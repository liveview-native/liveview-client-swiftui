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
        if vml.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
            throw LocalVMLParseError.emptyInput
        }
        if let dtdError = detectDisallowedDTD(in: vml) {
            throw dtdError
        }
        guard let data = vml.data(using: .utf8) else {
            throw LocalVMLParseError.invalidUTF8
        }

        var nextID = startingNodeID
        let documentID = nextID
        nextID &+= 1

        let delegate = ParserDelegate(nextID: nextID)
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

        startingNodeID = delegate.nextID
        return FyreSubtreeNode(
            id: documentID,
            kind: .document,
            children: topLevelChildren
        )
    }

    /// Rejects DTD (`<!DOCTYPE`) and entity (`<!ENTITY`) declarations outside XML comments
    /// and CDATA sections before invoking Foundation's `XMLParser` (since libxml2 does not
    /// fire entity callbacks for all declarations when external entity resolution is disabled).
    private static func detectDisallowedDTD(in vml: String) -> LocalVMLParseError? {
        let bytes = Array(vml.utf8)
        let count = bytes.count
        var i = 0
        var line = 1
        var col = 1

        func matchesASCII(_ prefix: [UInt8], at index: Int, caseInsensitive: Bool = false) -> Bool {
            guard index + prefix.count <= count else { return false }
            for k in 0..<prefix.count {
                var b = bytes[index + k]
                let p = prefix[k]
                if caseInsensitive && b >= 97 && b <= 122 {
                    b -= 32
                }
                if b != p { return false }
            }
            return true
        }

        let commentOpen: [UInt8] = Array("<!--".utf8)
        let commentClose: [UInt8] = Array("-->".utf8)
        let cdataOpen: [UInt8] = Array("<![CDATA[".utf8)
        let cdataClose: [UInt8] = Array("]]>".utf8)
        let doctypeOpen: [UInt8] = Array("<!DOCTYPE".utf8)
        let entityOpen: [UInt8] = Array("<!ENTITY".utf8)

        while i < count {
            if bytes[i] == 60 { // '<'
                if matchesASCII(commentOpen, at: i) {
                    i += commentOpen.count
                    col += commentOpen.count
                    while i < count && !matchesASCII(commentClose, at: i) {
                        if bytes[i] == 10 { line += 1; col = 1 } else { col += 1 }
                        i += 1
                    }
                    if i < count {
                        i += commentClose.count
                        col += commentClose.count
                    }
                    continue
                }
                if matchesASCII(cdataOpen, at: i) {
                    i += cdataOpen.count
                    col += cdataOpen.count
                    while i < count && !matchesASCII(cdataClose, at: i) {
                        if bytes[i] == 10 { line += 1; col = 1 } else { col += 1 }
                        i += 1
                    }
                    if i < count {
                        i += cdataClose.count
                        col += cdataClose.count
                    }
                    continue
                }
                if matchesASCII(doctypeOpen, at: i, caseInsensitive: true)
                    || matchesASCII(entityOpen, at: i, caseInsensitive: true)
                {
                    return .xmlParseError(
                        message: "DTD and entity declarations are not permitted in VML.",
                        line: line,
                        column: col
                    )
                }
            }
            if bytes[i] == 10 {
                line += 1
                col = 1
            } else {
                col += 1
            }
            i += 1
        }
        return nil
    }

    fileprivate static func inferControlState(tagName: String, attributes: [String: String]) -> FyreControlState {
        switch tagName {
        case "TextField", "SecureField", "TextEditor":
            let value = attributes["value"] ?? attributes["text"] ?? ""
            let selectionStart = attributes["selectionStart"].flatMap(Int.init)
            let selectionEnd = attributes["selectionEnd"].flatMap(Int.init)
            return .text(value: value, selectionStart: selectionStart, selectionEnd: selectionEnd)

        case "Toggle":
            let isChecked = (attributes["isOn"] ?? attributes["checked"])?.lowercased() == "true"
            return .checked(isChecked)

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
                if attributes["multiple"]?.lowercased() == "true" {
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
            return .multiDate(iso8601Values: parseCommaSeparatedList(raw))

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
        if attributes["disabled"]?.lowercased() == "true" {
            states.insert(.disabled)
        }
        if case .checked(true) = controlState {
            states.insert(.checked)
        }
        return states
    }

    private static func parseFiniteDecimalDouble(_ raw: String) -> Double? {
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

    private static func parseCommaSeparatedList(_ raw: String) -> [String] {
        guard !raw.isEmpty else {
            return []
        }
        return raw
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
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
        var pendingTextContainsCDATA: Bool = false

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
        var topLevelNodes: [FyreSubtreeNode] = []
        var stack: [ElementBuilder] = []
        var parseError: LocalVMLParseError?

        init(nextID: FyreNodeID) {
            self.nextID = nextID
        }

        private func allocateID() -> FyreNodeID {
            let id = nextID
            nextID &+= 1
            return id
        }

        private func flushPendingText() {
            guard let current = stack.last, !current.pendingText.isEmpty else {
                return
            }
            let text = current.pendingText
            let containsCDATA = current.pendingTextContainsCDATA
            current.pendingText = ""
            current.pendingTextContainsCDATA = false

            if !containsCDATA && text.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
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
            guard let current = stack.last else {
                return
            }
            current.pendingText.append(string)
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard let current = stack.last,
                  let text = String(data: CDATABlock, encoding: .utf8) else {
                return
            }
            if !text.isEmpty {
                current.pendingText.append(text)
                current.pendingTextContainsCDATA = true
            }
        }

        func parser(_ parser: XMLParser, foundComment comment: String) {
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

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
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

/// Tier 2 local VML mock host implementing ``FyreEngineHost`` with strict XML parsing,
/// route dispatch, per-tab session history, live mutation commits, and input reflection.
public final class LocalVMLMockHost: FyreEngineHost, Sendable {
    public typealias DynamicRouteHandler = @Sendable (URL) -> String
    public typealias InputHandler = @Sendable (LocalVMLMockHost, FyreTabID, FyreInputEvent) -> Void
    public typealias DialogResponseHandler = @Sendable (LocalVMLMockHost, UInt64, FyreDialogResponse) -> Void

    private enum DeliveryEvent: Sendable {
        case commit(RenderCommit)
        case navigation(FyreNavigationEvent)
        case dialog(FyreDialogRequest)
        case console(level: FyreConsoleLevel, message: String)
        case navigationFailure(tabID: FyreTabID, url: URL, errorDescription: String)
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
        var rootID: FyreNodeID?
        var nodes: [FyreNodeID: MutableSubtreeNode] = [:]
        var focusedNodeIDs: Set<FyreNodeID> = []

        mutating func reset(from root: FyreSubtreeNode) {
            nodes.removeAll(keepingCapacity: true)
            focusedNodeIDs.removeAll(keepingCapacity: true)
            rootID = root.id
            insertSubtreeNodes(root, parentID: nil)
        }

        mutating func apply(ops: [RenderOp]) {
            for op in ops {
                switch op {
                case let .resetDocument(newRoot):
                    reset(from: newRoot)

                case let .insertSubtree(parentID, previousSiblingID, newNode):
                    applyInsertSubtree(parentID: parentID, previousSiblingID: previousSiblingID, newNode: newNode)

                case let .removeNode(nodeID):
                    detachAndEvict(nodeID: nodeID)

                case let .setAttribute(nodeID, name, value):
                    nodes[nodeID]?.attributes[name] = value

                case let .removeAttribute(nodeID, name):
                    _ = nodes[nodeID]?.attributes.removeValue(forKey: name)

                case let .setText(nodeID, text):
                    nodes[nodeID]?.textValue = text

                case let .setControlState(nodeID, controlState):
                    nodes[nodeID]?.applyControlState(controlState)

                case let .setFocus(targetID):
                    for focusedID in focusedNodeIDs where focusedID != targetID {
                        nodes[focusedID]?.interactionStates.remove(.focus)
                    }
                    focusedNodeIDs.removeAll(keepingCapacity: true)
                    if let targetID, nodes[targetID] != nil {
                        nodes[targetID]?.interactionStates.insert(.focus)
                        focusedNodeIDs.insert(targetID)
                    }

                case let .setInteractionStates(nodeID, states):
                    guard nodes[nodeID] != nil else { continue }
                    nodes[nodeID]?.interactionStates = states
                    if states.contains(.focus) {
                        focusedNodeIDs.insert(nodeID)
                    } else {
                        focusedNodeIDs.remove(nodeID)
                    }
                }
            }
        }

        private mutating func applyInsertSubtree(
            parentID: FyreNodeID,
            previousSiblingID: FyreNodeID?,
            newNode: FyreSubtreeNode
        ) {
            guard nodes[parentID] != nil else {
                return
            }

            // Iteratively scan incoming subtree for any node IDs already present in this tree.
            var existingConflicts: [FyreNodeID] = []
            var scanStack: [FyreSubtreeNode] = [newNode]
            while let current = scanStack.popLast() {
                if nodes[current.id] != nil {
                    existingConflicts.append(current.id)
                }
                for child in current.children {
                    scanStack.append(child)
                }
            }

            if !existingConflicts.isEmpty {
                let conflictSet = Set(existingConflicts)
                var ancestor: FyreNodeID? = parentID
                while let ancestorID = ancestor {
                    if conflictSet.contains(ancestorID) {
                        return
                    }
                    ancestor = nodes[ancestorID]?.parentID
                }
                for conflictID in existingConflicts {
                    detachAndEvict(nodeID: conflictID)
                }
            }

            guard nodes[parentID] != nil else {
                return
            }

            insertSubtreeNodes(newNode, parentID: parentID)
            nodes[parentID]?.insertChild(newNode.id, after: previousSiblingID)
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
            var stack: [(FyreNodeID, Int)] = [(rootID, -1)]
            var results: [FyreSubtreeNode] = []
            while let (id, childCount) = stack.popLast() {
                guard let entry = nodes[id] else { continue }
                if childCount < 0 {
                    var validChildren: [FyreNodeID] = []
                    validChildren.reserveCapacity(entry.childIDs.count)
                    for childID in entry.childIDs where nodes[childID] != nil {
                        validChildren.append(childID)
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
                            children: children
                        )
                    )
                }
            }
            return results.last
        }
    }

    private enum HistoryMode {
        case push
        case pushOrHint
        case reloadCurrent(expectedGeneration: UInt64, expectedEntryKey: String)
        case traverse(targetIndex: Int, expectedGeneration: UInt64, expectedEntryKey: String)
    }

    private struct TabState: Sendable {
        var geometry: GeometrySnapshot
        var nextSequence: UInt64 = 1
        var nextNodeID: FyreNodeID = 1
        var history: [HistoryEntry] = []
        var currentIndex: Int = -1
        var pendingIndex: Int = -1
        var historyGeneration: UInt64 = 0
        var tree: MutableTree = MutableTree()
        var isVisible: Bool = true
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var cssEnv: FyreCSSEnv = FyreCSSEnv()

        mutating func allocateSequence() -> UInt64 {
            let seq = nextSequence == 0 ? 1 : nextSequence
            nextSequence = seq == UInt64.max ? 1 : seq &+ 1
            return seq
        }

        mutating func applyEmitOps(tabID: FyreTabID, ops: [RenderOp], maxNodeID: FyreNodeID?) -> RenderCommit {
            let seq = allocateSequence()
            if let maxNodeID {
                LocalVMLMockHost.advanceNextNodeID(&nextNodeID, past: maxNodeID)
            }
            tree.apply(ops: ops)
            return RenderCommit(tabID: tabID, sequence: seq, ops: ops)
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

        mutating func commitParsedTree(
            tabID: FyreTabID,
            relativeRoot: FyreSubtreeNode,
            nodeCount: UInt64,
            vml: String,
            url: URL,
            extractedTitle: String?,
            presentationHint: FyrePresentationHint?,
            historyMode: HistoryMode
        ) -> (RenderCommit, FyreNavigationEvent)? {
            switch historyMode {
            case .push, .pushOrHint:
                break
            case let .reloadCurrent(expectedGeneration, expectedEntryKey):
                guard historyGeneration == expectedGeneration,
                      pendingIndex == currentIndex,
                      currentIndex >= 0,
                      currentIndex < history.count,
                      history[currentIndex].key == expectedEntryKey else {
                    return nil
                }
            case let .traverse(targetIndex, expectedGeneration, expectedEntryKey):
                guard historyGeneration == expectedGeneration,
                      targetIndex >= 0,
                      targetIndex < history.count,
                      history[targetIndex].key == expectedEntryKey else {
                    return nil
                }
            }

            let baseID = LocalVMLMockHost.reserveNodeIDRange(nextNodeID: &nextNodeID, count: nodeCount)
            let remappedRoot = LocalVMLMockHost.remapNodeIDs(relativeRoot, offset: baseID)
            tree.reset(from: remappedRoot)
            let seq = allocateSequence()

            let entryIndex: Int
            let entryKey: String
            let navTitle: String?

            switch historyMode {
            case .push:
                if currentIndex + 1 < history.count {
                    history.removeSubrange((currentIndex + 1)...)
                }
                let key = UUID().uuidString
                let entry = HistoryEntry(
                    url: url,
                    vml: vml,
                    key: key,
                    title: extractedTitle,
                    presentationHint: presentationHint
                )
                history.append(entry)
                currentIndex = history.count - 1
                pendingIndex = currentIndex
                historyGeneration &+= 1
                entryIndex = currentIndex
                entryKey = key
                navTitle = extractedTitle

            case .pushOrHint:
                switch presentationHint {
                case .replace where currentIndex >= 0 && currentIndex < history.count:
                    let key = UUID().uuidString
                    history[currentIndex] = HistoryEntry(
                        url: url,
                        vml: vml,
                        key: key,
                        title: extractedTitle,
                        presentationHint: presentationHint
                    )
                    pendingIndex = currentIndex
                    historyGeneration &+= 1
                    entryIndex = currentIndex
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
                            presentationHint: presentationHint
                        )
                    ]
                    currentIndex = 0
                    pendingIndex = 0
                    historyGeneration &+= 1
                    entryIndex = 0
                    entryKey = key
                    navTitle = extractedTitle

                default:
                    if currentIndex + 1 < history.count {
                        history.removeSubrange((currentIndex + 1)...)
                    }
                    let key = UUID().uuidString
                    history.append(
                        HistoryEntry(
                            url: url,
                            vml: vml,
                            key: key,
                            title: extractedTitle,
                            presentationHint: presentationHint
                        )
                    )
                    currentIndex = history.count - 1
                    pendingIndex = currentIndex
                    historyGeneration &+= 1
                    entryIndex = currentIndex
                    entryKey = key
                    navTitle = extractedTitle
                }

            case .reloadCurrent:
                history[currentIndex].vml = vml
                history[currentIndex].title = extractedTitle
                pendingIndex = currentIndex
                historyGeneration &+= 1
                entryIndex = currentIndex
                entryKey = history[currentIndex].key
                navTitle = extractedTitle

            case let .traverse(targetIndex, _, _):
                currentIndex = targetIndex
                pendingIndex = targetIndex
                historyGeneration &+= 1
                entryIndex = targetIndex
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
            return (commit, navEvent)
        }
    }

    private struct State: Sendable {
        weak var delegate: (any FyreHostDelegate)?
        var isStarted: Bool = false
        var isShutdown: Bool = false
        var nextTabID: FyreTabID = 1
        var tabs: [FyreTabID: TabState] = [:]
        var staticRoutes: [String: String] = [:]
        var dynamicRoutes: [String: DynamicRouteHandler] = [:]
        var inputHandlers: [InputHandler] = []
        var dialogResponseHandlers: [DialogResponseHandler] = []
        var capabilities: [String: any FyreCapabilityProvider] = [:]
        var preferences: FyreUserPreferences = FyreUserPreferences()
        var dialogResponses: [UInt64: FyreDialogResponse] = [:]
        var memoryPressureEvents: [FyreMemoryPressureLevel] = []
        var flushStorageCount: Int = 0
        var layoutUpdateCount: Int = 0

        var pendingDeliveries: [DeliveryEvent] = []
        var pendingDeliveryHead: Int = 0
        var isDelivering: Bool = false
    }

    private static let fallbackURL: URL = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    // MARK: - Route, Input & Dialog Registration

    /// Registers static VML content for `path` (e.g. `"/home"` or a full URL string).
    public func registerRoute(_ path: String, vml: String) {
        state.withLock { state in
            state.staticRoutes[path] = vml
            state.dynamicRoutes.removeValue(forKey: path)
        }
    }

    /// Registers a dynamic VML route generator for `path`.
    public func registerDynamicRoute(_ path: String, handler: @escaping @Sendable (URL) -> String) {
        state.withLock { state in
            state.dynamicRoutes[path] = handler
            state.staticRoutes.removeValue(forKey: path)
        }
    }

    /// Registers an interactive input handler notified whenever `dispatchInput` is invoked.
    public func onInput(_ handler: @escaping @Sendable (LocalVMLMockHost, FyreTabID, FyreInputEvent) -> Void) {
        state.withLock { state in
            state.inputHandlers.append(handler)
        }
    }

    /// Registers a handler notified outside the host lock whenever `respondToDialog` is invoked.
    public func onDialogResponse(_ handler: @escaping @Sendable (LocalVMLMockHost, UInt64, FyreDialogResponse) -> Void) {
        state.withLock { state in
            state.dialogResponseHandlers.append(handler)
        }
    }

    // MARK: - Live Mutations & Direct VML Loading

    /// Emits a ``RenderCommit`` containing `ops` for `tabID` and updates the cached document tree.
    ///
    /// If `tabID` is closed or unknown, no state is mutated and no delegate callback is emitted.
    @discardableResult
    public func emitOps(tabID: FyreTabID, ops: [RenderOp]) -> RenderCommit {
        let maxID = Self.maxNodeID(in: ops)
        let (commit, shouldDrain) = state.withLock { state -> (RenderCommit, Bool) in
            guard let commit = state.tabs[tabID]?.applyEmitOps(tabID: tabID, ops: ops, maxNodeID: maxID) else {
                return (RenderCommit(tabID: tabID, sequence: 0, ops: []), false)
            }
            let drain = Self.enqueueDelivery(.commit(commit), in: &state)
            return (commit, drain)
        }
        if shouldDrain {
            drainDeliveriesLoop()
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
            guard !state.isShutdown else { return false }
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

    // MARK: - FyreEngineHost

    public var delegate: (any FyreHostDelegate)? {
        get {
            state.withLock { $0.delegate }
        }
        set {
            state.withLock { $0.delegate = newValue }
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
        state.withLock { state in
            state.isStarted = false
            state.isShutdown = true
            state.tabs.removeAll()
            state.inputHandlers.removeAll()
            state.dialogResponseHandlers.removeAll()
            state.capabilities.removeAll()
            state.dialogResponses.removeAll()
            state.pendingDeliveries.removeAll()
            state.pendingDeliveryHead = 0
        }
    }

    public func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let tabID = try state.withLock { state -> FyreTabID in
            guard !state.isShutdown else {
                throw LocalVMLHostError.hostShutDown
            }
            let id = state.nextTabID
            state.nextTabID = id == UInt64.max ? 1 : id &+ 1
            state.tabs[id] = TabState(geometry: geometry)
            return id
        }
        if let initialURL {
            await navigate(tabID: tabID, url: initialURL)
        }
        return tabID
    }

    public func closeTab(_ tabID: FyreTabID) async {
        state.withLock { state in
            _ = state.tabs.removeValue(forKey: tabID)
        }
    }

    public func navigate(tabID: FyreTabID, url: URL) async {
        let isOpen = state.withLock { $0.tabs[tabID] != nil }
        guard isOpen else {
            return
        }

        let vml = resolveRoute(for: url)
        guard let vml else {
            let shouldDrain = state.withLock { state -> Bool in
                guard state.tabs[tabID] != nil else { return false }
                return Self.enqueueDelivery(
                    .navigationFailure(
                        tabID: tabID,
                        url: url,
                        errorDescription: "No VML route registered for \(url.absoluteString)"
                    ),
                    in: &state
                )
            }
            if shouldDrain {
                drainDeliveriesLoop()
            }
            return
        }
        commitVML(vml, into: tabID, url: url, presentationHint: nil, historyMode: .push)
    }

    public func reload(tabID: FyreTabID) async {
        let target: (entry: HistoryEntry, expectedGeneration: UInt64)? = state.withLock { state in
            guard let tab = state.tabs[tabID],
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

        let routeVML = resolveRoute(for: target.entry.url)
        let vmlToLoad = routeVML ?? target.entry.vml
        commitVML(
            vmlToLoad,
            into: tabID,
            url: target.entry.url,
            presentationHint: target.entry.presentationHint,
            historyMode: .reloadCurrent(
                expectedGeneration: target.expectedGeneration,
                expectedEntryKey: target.entry.key
            )
        )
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
        let shouldDrain = state.withLock { state -> Bool in
            guard let commit = state.tabs[tabID]?.makeResyncCommit(tabID: tabID) else {
                return false
            }
            return Self.enqueueDelivery(.commit(commit), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {
        let isOpen = state.withLock { $0.tabs[tabID] != nil }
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

        case .activate, .key, .ime, .focus, .hover, .customEvent:
            break
        }

        let handlers: [InputHandler] = state.withLock { state in
            guard state.tabs[tabID] != nil else { return [] }
            return state.inputHandlers
        }
        for handler in handlers {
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
            handler(self, requestID, response)
        }
    }

    public func notifyLayoutUpdated(tabID: FyreTabID) async {
        state.withLock { state in
            guard state.tabs[tabID] != nil else { return }
            state.layoutUpdateCount += 1
        }
    }

    public func setVisibility(tabID: FyreTabID, visible: Bool) async {
        state.withLock { state in
            state.tabs[tabID]?.isVisible = visible
        }
    }

    public func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async {
        state.withLock { state in
            state.tabs[tabID]?.viewport = metrics
        }
    }

    public func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async {
        state.withLock { state in
            state.tabs[tabID]?.cssEnv = env
        }
    }

    public func setPreferences(_ preferences: FyreUserPreferences) async {
        state.withLock { state in
            state.preferences = preferences
        }
    }

    public func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async {
        state.withLock { state in
            state.memoryPressureEvents.append(level)
        }
    }

    public func flushStorage() async {
        state.withLock { state in
            state.flushStorageCount += 1
        }
    }

    public func registerCapability(_ provider: any FyreCapabilityProvider) async {
        state.withLock { state in
            state.capabilities[provider.capabilityID] = provider
        }
    }

    public func unregisterCapability(id: String) async {
        state.withLock { state in
            _ = state.capabilities.removeValue(forKey: id)
        }
    }

    // MARK: - Inspection Helpers

    public func geometrySnapshot(for tabID: FyreTabID) -> GeometrySnapshot? {
        state.withLock { $0.tabs[tabID]?.geometry }
    }

    public func currentRoot(for tabID: FyreTabID) -> FyreSubtreeNode? {
        state.withLock { $0.tabs[tabID]?.tree.materialize() }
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

    // MARK: - Internal Implementation

    private func resolveRoute(for url: URL) -> String? {
        let (dynamicHandler, staticVML) = state.withLock {
            state -> (DynamicRouteHandler?, String?) in
            let fullKey = url.absoluteString
            if let handler = state.dynamicRoutes[fullKey] {
                return (handler, nil)
            }
            if let vml = state.staticRoutes[fullKey] {
                return (nil, vml)
            }

            let rawPath = url.path.isEmpty ? "/" : url.path
            if let handler = state.dynamicRoutes[rawPath] {
                return (handler, nil)
            }
            if let vml = state.staticRoutes[rawPath] {
                return (nil, vml)
            }

            if rawPath.count > 1 && rawPath.hasSuffix("/") {
                let trimmed = String(rawPath.dropLast())
                if let handler = state.dynamicRoutes[trimmed] {
                    return (handler, nil)
                }
                if let vml = state.staticRoutes[trimmed] {
                    return (nil, vml)
                }
            }

            return (nil, nil)
        }

        if let dynamicHandler {
            return dynamicHandler(url)
        }
        return staticVML
    }

    private func traverseHistory(tabID: FyreTabID, delta: Int) {
        guard delta != 0 else {
            return
        }
        let target: (index: Int, entry: HistoryEntry, expectedGeneration: UInt64)? = state.withLock { state in
            state.tabs[tabID]?.reserveTraversal(delta: delta)
        }

        guard let target else {
            return
        }

        let preservedHint: FyrePresentationHint?
        switch target.entry.presentationHint {
        case .sheet, .fullScreenCover:
            preservedHint = target.entry.presentationHint
        case .push, .replace, .popToRoot, nil:
            preservedHint = nil
        }

        commitVML(
            target.entry.vml,
            into: tabID,
            url: target.entry.url,
            presentationHint: preservedHint,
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
            let isOpen = state.withLock { $0.tabs[tabID] != nil }
            guard isOpen else {
                return nil
            }
        case .reloadCurrent, .traverse:
            break
        }

        // Parse outside the lock with 0-based relative node IDs; remap atomically inside Lock #2.
        var relativeCount: FyreNodeID = 0
        let relativeRoot: FyreSubtreeNode
        do {
            relativeRoot = try LocalVMLParser.parse(vml, startingNodeID: &relativeCount)
        } catch {
            let description = (error as? LocalVMLParseError)?.description ?? error.localizedDescription
            let shouldDrain = state.withLock { state -> Bool in
                guard state.tabs[tabID] != nil else {
                    return false
                }
                switch historyMode {
                case .push, .pushOrHint:
                    break
                case let .reloadCurrent(expectedGeneration, expectedEntryKey):
                    guard let tab = state.tabs[tabID],
                          tab.historyGeneration == expectedGeneration,
                          tab.pendingIndex == tab.currentIndex,
                          tab.currentIndex >= 0,
                          tab.currentIndex < tab.history.count,
                          tab.history[tab.currentIndex].key == expectedEntryKey else {
                        return false
                    }
                case let .traverse(_, expectedGeneration, _):
                    guard state.tabs[tabID]?.rollbackPendingTraversal(expectedGeneration: expectedGeneration) == true else {
                        return false
                    }
                }
                let d1 = Self.enqueueDelivery(.console(level: .error, message: description), in: &state)
                let d2 = Self.enqueueDelivery(
                    .navigationFailure(tabID: tabID, url: url, errorDescription: description),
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

        let (commit, shouldDrain): (RenderCommit?, Bool) = state.withLock { state in
            guard let (commit, navEvent) = state.tabs[tabID]?.commitParsedTree(
                tabID: tabID,
                relativeRoot: relativeRoot,
                nodeCount: relativeCount,
                vml: vml,
                url: url,
                extractedTitle: extractedTitle,
                presentationHint: presentationHint,
                historyMode: historyMode
            ) else {
                return (nil, false)
            }
            let d1 = Self.enqueueDelivery(.commit(commit), in: &state)
            let d2 = Self.enqueueDelivery(.navigation(navEvent), in: &state)
            return (commit, d1 || d2)
        }

        if shouldDrain {
            drainDeliveriesLoop()
        }
        return commit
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

    private static func advanceNextNodeID(_ nextNodeID: inout FyreNodeID, past maxID: FyreNodeID) {
        if maxID == UInt64.max {
            if nextNodeID == 0 || nextNodeID == UInt64.max {
                nextNodeID = 1
            }
        } else {
            let candidate = maxID &+ 1
            if candidate > nextNodeID {
                nextNodeID = candidate
            }
        }
        if nextNodeID == 0 {
            nextNodeID = 1
        }
    }

    private static func maxNodeID(in ops: [RenderOp]) -> FyreNodeID? {
        var maxID: FyreNodeID?
        var stack: [FyreSubtreeNode] = []
        for op in ops {
            switch op {
            case let .resetDocument(root):
                stack.append(root)
            case let .insertSubtree(_, _, node):
                stack.append(node)
            default:
                continue
            }
            while let node = stack.popLast() {
                if let current = maxID {
                    if node.id > current {
                        maxID = node.id
                    }
                } else {
                    maxID = node.id
                }
                for child in node.children {
                    stack.append(child)
                }
            }
        }
        return maxID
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
        state.pendingDeliveries.append(event)
        if !state.isDelivering {
            state.isDelivering = true
            return true
        }
        return false
    }

    private func drainDeliveriesLoop() {
        while true {
            let next: (DeliveryEvent, (any FyreHostDelegate)?)? = state.withLock { state in
                guard state.pendingDeliveryHead < state.pendingDeliveries.count else {
                    state.pendingDeliveries.removeAll(keepingCapacity: false)
                    state.pendingDeliveryHead = 0
                    state.isDelivering = false
                    return nil
                }
                let event = state.pendingDeliveries[state.pendingDeliveryHead]
                state.pendingDeliveryHead += 1
                if state.pendingDeliveryHead == state.pendingDeliveries.count {
                    state.pendingDeliveries.removeAll(keepingCapacity: state.pendingDeliveries.count <= 256)
                    state.pendingDeliveryHead = 0
                } else if state.pendingDeliveryHead >= 64 && state.pendingDeliveryHead * 2 >= state.pendingDeliveries.count {
                    state.pendingDeliveries.removeFirst(state.pendingDeliveryHead)
                    state.pendingDeliveryHead = 0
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
            case let .navigationFailure(tabID, url, errorDescription):
                currentDelegate.hostDidFailNavigation(tabID: tabID, url: url, errorDescription: errorDescription)
            }
        }
    }
}
