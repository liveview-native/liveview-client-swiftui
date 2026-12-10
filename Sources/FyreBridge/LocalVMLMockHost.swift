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

/// Strict case-sensitive XML parser that converts VML markup into a ``FyreSubtreeNode`` document tree.
public enum LocalVMLParser {
    /// Parses a VML XML string into a `.document` root ``FyreSubtreeNode``.
    ///
    /// Preserves exact casing for all tag names and attribute keys, and infers initial
    /// ``FyreControlState`` for built-in SwiftUI/VML form controls.
    public static func parse(_ vml: String, startingNodeID: inout FyreNodeID) throws -> FyreSubtreeNode {
        if vml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LocalVMLParseError.emptyInput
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

    fileprivate static func inferControlState(tagName: String, attributes: [String: String]) -> FyreControlState {
        switch tagName {
        case "TextField", "SecureField", "TextEditor":
            let value = attributes["value"] ?? attributes["text"] ?? ""
            let selectionStart = attributes["selectionStart"].flatMap(Int.init)
            let selectionEnd = attributes["selectionEnd"].flatMap(Int.init)
            return .text(value: value, selectionStart: selectionStart, selectionEnd: selectionEnd)

        case "Toggle":
            let isChecked = attributes["isOn"]?.lowercased() == "true"
                || attributes["checked"]?.lowercased() == "true"
            return .checked(isChecked)

        case "Slider", "Stepper":
            let value = attributes["value"].flatMap(Double.init) ?? 0
            let minValue = (attributes["min"] ?? attributes["lowerBound"]).flatMap(Double.init)
            let maxValue = (attributes["max"] ?? attributes["upperBound"]).flatMap(Double.init)
            let stepValue = attributes["step"].flatMap(Double.init)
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
        var hasElementChild: Bool = false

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

        private func flushPendingText(isClosingElement: Bool) {
            guard let current = stack.last, !current.pendingText.isEmpty else {
                return
            }
            let text = current.pendingText
            current.pendingText = ""

            let isWhitespaceOnly = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if isWhitespaceOnly {
                let containsNewline = text.contains("\n") || text.contains("\r")
                if !isClosingElement || current.hasElementChild || containsNewline {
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
            flushPendingText(isClosingElement: false)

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
            if let parent = stack.last {
                parent.hasElementChild = true
            }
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
            current.pendingText.append(text)
        }

        func parser(_ parser: XMLParser, foundComment comment: String) {
            flushPendingText(isClosingElement: false)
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
            flushPendingText(isClosingElement: true)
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

    private struct HistoryEntry: Sendable {
        var url: URL
        var vml: String
        var key: String
        var title: String?
        var presentationHint: FyrePresentationHint?
    }

    private struct TabState: Sendable {
        var geometry: GeometrySnapshot
        var nextSequence: UInt64 = 1
        var nextNodeID: FyreNodeID = 1
        var history: [HistoryEntry] = []
        var currentIndex: Int = -1
        var currentRoot: FyreSubtreeNode?
        var isVisible: Bool = true
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var cssEnv: FyreCSSEnv = FyreCSSEnv()
    }

    private struct State: Sendable {
        weak var delegate: (any FyreHostDelegate)?
        var isStarted: Bool = false
        var nextTabID: FyreTabID = 1
        var tabs: [FyreTabID: TabState] = [:]
        var staticRoutes: [String: String] = [:]
        var dynamicRoutes: [String: DynamicRouteHandler] = [:]
        var inputHandlers: [InputHandler] = []
        var capabilities: [String: any FyreCapabilityProvider] = [:]
        var preferences: FyreUserPreferences = FyreUserPreferences()
        var dialogResponses: [UInt64: FyreDialogResponse] = [:]
        var memoryPressureEvents: [FyreMemoryPressureLevel] = []
        var flushStorageCount: Int = 0
        var layoutUpdateCount: Int = 0
    }

    private static let fallbackURL: URL = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    // MARK: - Route & Input Registration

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

    // MARK: - Live Mutations & Direct VML Loading

    /// Emits a ``RenderCommit`` containing `ops` for `tabID` and updates the cached document tree.
    @discardableResult
    public func emitOps(tabID: FyreTabID, ops: [RenderOp]) -> RenderCommit {
        let (commit, currentDelegate) = state.withLock { state -> (RenderCommit, (any FyreHostDelegate)?) in
            let seq: UInt64
            if var tab = state.tabs[tabID] {
                seq = tab.nextSequence
                tab.nextSequence &+= 1
                tab.currentRoot = Self.apply(ops: ops, to: tab.currentRoot)
                state.tabs[tabID] = tab
            } else {
                seq = 1
            }
            return (RenderCommit(tabID: tabID, sequence: seq, ops: ops), state.delegate)
        }
        currentDelegate?.hostDidEmitCommit(commit)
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
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidRequestDialog(request)
    }

    public func emitConsole(level: FyreConsoleLevel, message: String) {
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidEmitConsole(level: level, message: message)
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

    public func start() async throws {
        state.withLock { state in
            state.isStarted = true
        }
    }

    public func shutdown() async {
        state.withLock { state in
            state.isStarted = false
            state.tabs.removeAll()
        }
    }

    public func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let tabID = state.withLock { state -> FyreTabID in
            let id = state.nextTabID
            state.nextTabID &+= 1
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
        let (vml, currentDelegate) = resolveRoute(for: url)
        guard let vml else {
            currentDelegate?.hostDidFailNavigation(
                tabID: tabID,
                url: url,
                errorDescription: "No VML route registered for \(url.absoluteString)"
            )
            return
        }
        commitVML(vml, into: tabID, url: url, presentationHint: nil, historyMode: .push)
    }

    public func reload(tabID: FyreTabID) async {
        let entry = state.withLock { state -> HistoryEntry? in
            guard let tab = state.tabs[tabID],
                  tab.currentIndex >= 0,
                  tab.currentIndex < tab.history.count else {
                return nil
            }
            return tab.history[tab.currentIndex]
        }
        guard let entry else {
            return
        }

        let (routeVML, _) = resolveRoute(for: entry.url)
        let vmlToLoad = routeVML ?? entry.vml
        commitVML(
            vmlToLoad,
            into: tabID,
            url: entry.url,
            presentationHint: entry.presentationHint,
            historyMode: .reloadCurrent
        )
    }

    public func goBack(tabID: FyreTabID) async {
        traverseHistory(tabID: tabID, delta: -1)
    }

    public func goForward(tabID: FyreTabID) async {
        traverseHistory(tabID: tabID, delta: 1)
    }

    public func requestResync(tabID: FyreTabID) async {
        let (commit, currentDelegate) = state.withLock { state -> (RenderCommit?, (any FyreHostDelegate)?) in
            guard var tab = state.tabs[tabID], let root = tab.currentRoot else {
                return (nil, state.delegate)
            }
            let seq = tab.nextSequence
            tab.nextSequence &+= 1
            state.tabs[tabID] = tab
            let commit = RenderCommit(tabID: tabID, sequence: seq, ops: [.resetDocument(root: root)])
            return (commit, state.delegate)
        }
        if let commit {
            currentDelegate?.hostDidEmitCommit(commit)
        }
    }

    public func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {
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

        let handlers = state.withLock { $0.inputHandlers }
        for handler in handlers {
            handler(self, tabID, event)
        }
    }

    public func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async {
        state.withLock { state in
            state.dialogResponses[requestID] = response
        }
    }

    public func notifyLayoutUpdated(tabID: FyreTabID) async {
        state.withLock { state in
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
        state.withLock { $0.tabs[tabID]?.currentRoot }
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

    // MARK: - Internal Implementation

    private enum HistoryMode {
        case push
        case pushOrHint
        case reloadCurrent
        case traverse(targetIndex: Int)
    }

    private func resolveRoute(for url: URL) -> (String?, (any FyreHostDelegate)?) {
        let (dynamicHandler, staticVML, currentDelegate) = state.withLock {
            state -> (DynamicRouteHandler?, String?, (any FyreHostDelegate)?) in
            let fullKey = url.absoluteString
            if let handler = state.dynamicRoutes[fullKey] {
                return (handler, nil, state.delegate)
            }
            if let vml = state.staticRoutes[fullKey] {
                return (nil, vml, state.delegate)
            }

            let rawPath = url.path.isEmpty ? "/" : url.path
            if let handler = state.dynamicRoutes[rawPath] {
                return (handler, nil, state.delegate)
            }
            if let vml = state.staticRoutes[rawPath] {
                return (nil, vml, state.delegate)
            }

            if rawPath.count > 1 && rawPath.hasSuffix("/") {
                let trimmed = String(rawPath.dropLast())
                if let handler = state.dynamicRoutes[trimmed] {
                    return (handler, nil, state.delegate)
                }
                if let vml = state.staticRoutes[trimmed] {
                    return (nil, vml, state.delegate)
                }
            }

            return (nil, nil, state.delegate)
        }

        if let dynamicHandler {
            return (dynamicHandler(url), currentDelegate)
        }
        return (staticVML, currentDelegate)
    }

    private func traverseHistory(tabID: FyreTabID, delta: Int) {
        let target: (index: Int, entry: HistoryEntry)? = state.withLock { state in
            guard let tab = state.tabs[tabID], tab.currentIndex >= 0 else {
                return nil
            }
            let nextIndex = tab.currentIndex + delta
            guard nextIndex >= 0, nextIndex < tab.history.count else {
                return nil
            }
            return (nextIndex, tab.history[nextIndex])
        }

        guard let target else {
            return
        }

        commitVML(
            target.entry.vml,
            into: tabID,
            url: target.entry.url,
            presentationHint: nil,
            historyMode: .traverse(targetIndex: target.index)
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
        let startingID: FyreNodeID = state.withLock { state in
            state.tabs[tabID]?.nextNodeID ?? 1
        }

        var nextID = startingID
        let root: FyreSubtreeNode
        do {
            root = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        } catch {
            let description = (error as? LocalVMLParseError)?.description ?? error.localizedDescription
            let currentDelegate = state.withLock { $0.delegate }
            currentDelegate?.hostDidEmitConsole(level: .error, message: description)
            currentDelegate?.hostDidFailNavigation(tabID: tabID, url: url, errorDescription: description)
            return nil
        }

        let extractedTitle = Self.extractTitle(from: root)

        let result = state.withLock {
            state -> (RenderCommit, FyreNavigationEvent, (any FyreHostDelegate)?)? in
            guard var tab = state.tabs[tabID] else {
                return nil
            }

            tab.nextNodeID = max(tab.nextNodeID, nextID)
            tab.currentRoot = root
            let seq = tab.nextSequence
            tab.nextSequence &+= 1

            let entryIndex: Int
            let entryKey: String
            let navTitle: String?

            switch historyMode {
            case .push:
                if tab.currentIndex + 1 < tab.history.count {
                    tab.history.removeSubrange((tab.currentIndex + 1)...)
                }
                let key = UUID().uuidString
                let entry = HistoryEntry(
                    url: url,
                    vml: vml,
                    key: key,
                    title: extractedTitle,
                    presentationHint: presentationHint
                )
                tab.history.append(entry)
                tab.currentIndex = tab.history.count - 1
                entryIndex = tab.currentIndex
                entryKey = key
                navTitle = extractedTitle

            case .pushOrHint:
                switch presentationHint {
                case .replace where tab.currentIndex >= 0 && tab.currentIndex < tab.history.count:
                    let key = UUID().uuidString
                    tab.history[tab.currentIndex] = HistoryEntry(
                        url: url,
                        vml: vml,
                        key: key,
                        title: extractedTitle,
                        presentationHint: presentationHint
                    )
                    entryIndex = tab.currentIndex
                    entryKey = key
                    navTitle = extractedTitle

                case .popToRoot:
                    let key = UUID().uuidString
                    tab.history = [
                        HistoryEntry(
                            url: url,
                            vml: vml,
                            key: key,
                            title: extractedTitle,
                            presentationHint: presentationHint
                        )
                    ]
                    tab.currentIndex = 0
                    entryIndex = 0
                    entryKey = key
                    navTitle = extractedTitle

                default:
                    if tab.currentIndex + 1 < tab.history.count {
                        tab.history.removeSubrange((tab.currentIndex + 1)...)
                    }
                    let key = UUID().uuidString
                    tab.history.append(
                        HistoryEntry(
                            url: url,
                            vml: vml,
                            key: key,
                            title: extractedTitle,
                            presentationHint: presentationHint
                        )
                    )
                    tab.currentIndex = tab.history.count - 1
                    entryIndex = tab.currentIndex
                    entryKey = key
                    navTitle = extractedTitle
                }

            case .reloadCurrent:
                if tab.currentIndex >= 0, tab.currentIndex < tab.history.count {
                    tab.history[tab.currentIndex].vml = vml
                    tab.history[tab.currentIndex].title = extractedTitle
                    entryIndex = tab.currentIndex
                    entryKey = tab.history[tab.currentIndex].key
                    navTitle = extractedTitle
                } else {
                    let key = UUID().uuidString
                    tab.history = [
                        HistoryEntry(
                            url: url,
                            vml: vml,
                            key: key,
                            title: extractedTitle,
                            presentationHint: presentationHint
                        )
                    ]
                    tab.currentIndex = 0
                    entryIndex = 0
                    entryKey = key
                    navTitle = extractedTitle
                }

            case let .traverse(targetIndex):
                if targetIndex >= 0, targetIndex < tab.history.count {
                    tab.currentIndex = targetIndex
                    entryIndex = targetIndex
                    entryKey = tab.history[targetIndex].key
                    navTitle = tab.history[targetIndex].title ?? extractedTitle
                } else {
                    return nil
                }
            }

            state.tabs[tabID] = tab
            let commit = RenderCommit(tabID: tabID, sequence: seq, ops: [.resetDocument(root: root)])
            let navEvent = FyreNavigationEvent(
                tabID: tabID,
                kind: .committed,
                url: url,
                title: navTitle,
                entryIndex: entryIndex,
                entryKey: entryKey,
                presentationHint: presentationHint
            )
            return (commit, navEvent, state.delegate)
        }

        guard let (commit, navEvent, currentDelegate) = result else {
            return nil
        }

        currentDelegate?.hostDidEmitCommit(commit)
        currentDelegate?.hostDidEmitNavigation(navEvent)
        return commit
    }

    private static func extractTitle(from node: FyreSubtreeNode) -> String? {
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
        for child in node.children {
            if let found = extractTitle(from: child) {
                return found
            }
        }
        return nil
    }

    // MARK: - Subtree Mutation Mirror (for requestResync)

    private static func apply(ops: [RenderOp], to initialRoot: FyreSubtreeNode?) -> FyreSubtreeNode? {
        var root = initialRoot
        for op in ops {
            switch op {
            case let .resetDocument(newRoot):
                root = newRoot

            case let .insertSubtree(parentID, previousSiblingID, newNode):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == parentID else { return node }
                    var children = node.children
                    if let prevID = previousSiblingID,
                       let idx = children.firstIndex(where: { $0.id == prevID })
                    {
                        children.insert(newNode, at: idx + 1)
                    } else if previousSiblingID == nil {
                        children.insert(newNode, at: 0)
                    } else {
                        children.append(newNode)
                    }
                    return copyNode(node, children: children)
                }

            case let .removeNode(nodeID):
                guard let current = root else { continue }
                if current.id == nodeID {
                    root = nil
                } else {
                    root = removeNode(nodeID, from: current)
                }

            case let .setAttribute(nodeID, name, value):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == nodeID else { return node }
                    var attrs = node.attributes
                    attrs[name] = value
                    return copyNode(node, attributes: attrs)
                }

            case let .removeAttribute(nodeID, name):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == nodeID else { return node }
                    var attrs = node.attributes
                    attrs.removeValue(forKey: name)
                    return copyNode(node, attributes: attrs)
                }

            case let .setText(nodeID, text):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == nodeID else { return node }
                    return copyNode(node, textValue: text)
                }

            case let .setControlState(nodeID, state):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == nodeID else { return node }
                    var states = node.interactionStates
                    if case let .checked(isChecked) = state {
                        if isChecked {
                            states.insert(.checked)
                        } else {
                            states.remove(.checked)
                        }
                    }
                    return copyNode(node, controlState: state, interactionStates: states)
                }

            case let .setFocus(targetID):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    var states = node.interactionStates
                    if node.id == targetID {
                        states.insert(.focus)
                    } else {
                        states.remove(.focus)
                    }
                    guard states != node.interactionStates else { return node }
                    return copyNode(node, interactionStates: states)
                }

            case let .setInteractionStates(nodeID, states):
                guard let current = root else { continue }
                root = mapNode(current) { node in
                    guard node.id == nodeID else { return node }
                    return copyNode(node, interactionStates: states)
                }
            }
        }
        return root
    }

    private static func mapNode(
        _ node: FyreSubtreeNode,
        transform: (FyreSubtreeNode) -> FyreSubtreeNode
    ) -> FyreSubtreeNode {
        let updatedChildren = node.children.map { mapNode($0, transform: transform) }
        let rebuilt = updatedChildren == node.children ? node : copyNode(node, children: updatedChildren)
        return transform(rebuilt)
    }

    private static func removeNode(_ targetID: FyreNodeID, from node: FyreSubtreeNode) -> FyreSubtreeNode {
        var newChildren: [FyreSubtreeNode] = []
        newChildren.reserveCapacity(node.children.count)
        for child in node.children {
            if child.id == targetID {
                continue
            }
            newChildren.append(removeNode(targetID, from: child))
        }
        return copyNode(node, children: newChildren)
    }

    private static func copyNode(
        _ node: FyreSubtreeNode,
        textValue: String? = nil,
        attributes: [String: String]? = nil,
        controlState: FyreControlState? = nil,
        interactionStates: FyreInteractionStates? = nil,
        children: [FyreSubtreeNode]? = nil
    ) -> FyreSubtreeNode {
        FyreSubtreeNode(
            id: node.id,
            kind: node.kind,
            tagName: node.tagName,
            textValue: textValue ?? node.textValue,
            attributes: attributes ?? node.attributes,
            controlState: controlState ?? node.controlState,
            interactionStates: interactionStates ?? node.interactionStates,
            children: children ?? node.children
        )
    }
}
