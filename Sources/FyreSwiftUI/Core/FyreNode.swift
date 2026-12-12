import Foundation
import Observation
import SwiftUI
import Synchronization
import FyreBridge

/// Lightweight, allocation-free SwiftUI `ForEach` identity for a ``FyreNode``.
public enum FyreRenderID: Hashable, Sendable {
    case node(FyreNodeID, duplicateOrdinal: Int = 0)
    case element(tagName: String, explicitID: String, duplicateOrdinal: Int = 0)
    case navigationStack(duplicateOrdinal: Int = 0)

    func withDuplicateOrdinal(_ ordinal: Int) -> FyreRenderID {
        switch self {
        case .node(let nodeID, _):
            return .node(nodeID, duplicateOrdinal: ordinal)
        case .element(let tagName, let explicitID, _):
            return .element(tagName: tagName, explicitID: explicitID, duplicateOrdinal: ordinal)
        case .navigationStack:
            return .navigationStack(duplicateOrdinal: ordinal)
        }
    }

    /// Canonical string representation of this render identifier (used for diagnostics and legacy callers).
    public var stringRepresentation: String {
        switch self {
        case .node(let nodeID, let ordinal):
            return ordinal == 0 ? "node:\(nodeID)" : "node:\(nodeID)#dup:\(ordinal)"
        case .element(let tagName, let explicitID, let ordinal):
            return ordinal == 0 ? "el:\(tagName):\(explicitID)" : "el:\(tagName):\(explicitID)#dup:\(ordinal)"
        case .navigationStack(let ordinal):
            return ordinal == 0 ? "el:NavigationStack" : "el:NavigationStack#dup:\(ordinal)"
        }
    }
}

/// A reactive node in the live rendered Fyre DOM tree.
///
/// Each `FyreNode` mirrors a node pushed from the engine via ``RenderCommit``
/// operations. Because it is `@Observable` and `@MainActor`-isolated, SwiftUI
/// views reading its attributes, text, control state, or children update with
/// fine-grained invalidation.
@Observable
@MainActor
public final class FyreNode: Identifiable {
    private static var nextInstanceID: UInt64 = 0
    private static var nextChildIdentityVersion: UInt64 = 0
    private static var nextServerControlSyncRevision: UInt64 = 0

    private static func allocateInstanceID() -> UInt64 {
        nextInstanceID &+= 1
        if nextInstanceID == 0 {
            nextInstanceID = 1
        }
        return nextInstanceID
    }

    private static func allocateChildIdentityVersion() -> UInt64 {
        nextChildIdentityVersion &+= 1
        if nextChildIdentityVersion == 0 {
            nextChildIdentityVersion = 1
        }
        return nextChildIdentityVersion
    }

    static func allocateServerControlSyncRevision() -> UInt64 {
        nextServerControlSyncRevision &+= 1
        if nextServerControlSyncRevision == 0 {
            nextServerControlSyncRevision = 1
        }
        return nextServerControlSyncRevision
    }

    public let id: FyreNodeID

    /// Monotonic per-instance identity assigned at initialization so views can distinguish
    /// freshly allocated nodes after same-ID `.resetDocument` / resync commits.
    public let instanceID: UInt64

    public let kind: FyreNodeKind
    public let tagName: String
    public var textValue: String
    public var attributes: [String: String] {
        didSet {
            let nextTemplate = attributes["template"]
            if templateName != nextTemplate {
                templateName = nextTemplate
                childIdentityVersion = Self.allocateChildIdentityVersion()
            }
            let nextID = attributes["id"]
            if explicitID != nextID {
                explicitID = nextID
                childIdentityVersion = Self.allocateChildIdentityVersion()
            }
            let nextStyle = attributes["style"]
            if style != nextStyle {
                style = nextStyle
            }
            let nextDisabled = attributes["disabled"].map { $0 != "false" } ?? false
            if isDisabledAttribute != nextDisabled {
                isDisabledAttribute = nextDisabled
            }
            let nextAccessibilitySpec = FyreAccessibilitySpec.parse(from: attributes)
            if accessibilitySpec != nextAccessibilitySpec {
                accessibilitySpec = nextAccessibilitySpec
            }
        }
    }

    /// Separately tracked `template` attribute so parent containers reading child
    /// template membership do not invalidate when unrelated child attributes change.
    public private(set) var templateName: String?

    /// Separately tracked explicit `id` attribute so `stableRenderID` and scroll
    /// anchoring do not subscribe to unrelated attribute mutations.
    public private(set) var explicitID: String?

    /// Separately tracked `style` attribute containing SwiftUI modifier syntax, if present,
    /// so style observers do not invalidate when unrelated attributes change.
    public private(set) var style: String?

    /// Pre-split, `var()`/`attr()`-resolved VSS modifier statements emitted by the engine
    /// (VSS 1.0 §12.1), or `nil` when styles were not pre-resolved by the engine.
    public internal(set) var resolvedStyleStatements: [String]?

    /// Whether this node has any effective style statements or inline `style="..."` syntax.
    public var hasEffectiveStyle: Bool {
        if let statements = resolvedStyleStatements {
            return !statements.isEmpty
        }
        return style.map { !$0.isEmpty } ?? false
    }

    /// Human-readable representation of this node's effective style (pre-resolved VSS
    /// statements joined by `"; "`, or the raw `style` attribute when pre-resolved statements are `nil`).
    public var effectiveStyleDescription: String {
        if let statements = resolvedStyleStatements {
            return statements.joined(separator: "; ")
        }
        return style ?? ""
    }

    /// Separately tracked boolean evaluation of the `disabled` attribute.
    public private(set) var isDisabledAttribute: Bool

    /// Separately tracked DOM/ARIA accessibility semantics so nodes without ARIA changes
    /// do not re-invalidate on unrelated attribute mutations.
    public private(set) var accessibilitySpec: FyreAccessibilitySpec

    public var controlState: FyreControlState
    public var interactionStates: FyreInteractionStates

    /// Monotonically incremented on each local ``FyreTabSession/editControl(_:state:)``
    /// call targeting this node.
    public var outboundEditRevision: UInt64 = 0

    /// Monotonically incremented ONLY when ``FyreNodeStore`` applies a server-originated
    /// `.setControlState`, control-relevant `.setAttribute`/`.removeAttribute`, or `.resetDocument`.
    public var serverControlSyncRevision: UInt64 = 0

    /// Raw child storage owned directly so iterative eviction and `deinit` can dismantle
    /// deep subtrees without firing `@Observable` storms or overflowing the call stack.
    @ObservationIgnored
    nonisolated(unsafe) var rawChildren: [FyreNode]

    @ObservationIgnored
    fileprivate var childrenMutationVersion: UInt64 = 0

    @ObservationIgnored
    var childIdentityVersion: UInt64 = 0

    @ObservationIgnored
    nonisolated(unsafe) private var cachedNonTemplateDisambiguated: [DisambiguatedChildNode] = []

    @ObservationIgnored
    private var cachedNonTemplateChildrenVersion: UInt64 = 0

    @ObservationIgnored
    private var cachedNonTemplateMaxChildIdentityVersion: UInt64 = 0

    @ObservationIgnored
    private var hasNonTemplateDisambiguatedCache: Bool = false

    public var children: [FyreNode] {
        get {
            access(keyPath: \.children)
            return rawChildren
        }
        set {
            withMutation(keyPath: \.children) {
                rawChildren = newValue
                childrenMutationVersion &+= 1
            }
        }
        _modify {
            _$observationRegistrar.willSet(self, keyPath: \.children)
            defer {
                childrenMutationVersion &+= 1
                _$observationRegistrar.didSet(self, keyPath: \.children)
            }
            yield &rawChildren
        }
    }

    @ObservationIgnored
    nonisolated(unsafe) public weak var parent: FyreNode?

    /// Token identifying the most recent live `NodeGeometryTrackingModifier` instance
    /// that reported geometry for this node, preventing stale `.onDisappear` callbacks
    /// from dismissing views (e.g. closing sheets or navigation transitions) from
    /// clobbering a newer live view's geometry state.
    @ObservationIgnored
    var activeGeometryOwnerID: UInt64 = 0

    /// Pre-order DFS paint position within the live document tree (maintained by ``FyreNodeStore``).
    @ObservationIgnored
    var treePaintOrder: Int = 0

    /// Cached last geometry frame reported for this node (used when paint order shifts).
    @ObservationIgnored
    var lastReportedFrame: FyreRect?

    /// Whether this node's last reported geometry marked it as rendered.
    @ObservationIgnored
    var lastReportedIsRendered: Bool = false

    /// Last inherited + explicit `zIndex` base order reported for this node.
    @ObservationIgnored
    var lastReportedZOrderBase: Int = 0

    /// Last rendered text string reported for this node, if any.
    @ObservationIgnored
    var lastReportedRenderedText: String?

    /// Creates a `FyreNode` directly from explicit property values.
    public init(
        id: FyreNodeID,
        kind: FyreNodeKind,
        tagName: String = "",
        textValue: String = "",
        attributes: [String: String] = [:],
        controlState: FyreControlState = .none,
        interactionStates: FyreInteractionStates = [],
        resolvedStyleStatements: [String]? = nil,
        children: [FyreNode] = [],
        parent: FyreNode? = nil
    ) {
        self.id = id
        self.instanceID = Self.allocateInstanceID()
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.templateName = attributes["template"]
        self.explicitID = attributes["id"]
        self.style = attributes["style"]
        self.resolvedStyleStatements = resolvedStyleStatements
        self.isDisabledAttribute = attributes["disabled"].map { $0 != "false" } ?? false
        self.accessibilitySpec = FyreAccessibilitySpec.parse(from: attributes)
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.rawChildren = children
        self.parent = parent

        for child in self.rawChildren {
            child.parent = self
        }
    }

    deinit {
        cachedNonTemplateDisambiguated.removeAll(keepingCapacity: false)
        guard !rawChildren.isEmpty else { return }
        var stack: [FyreNode] = []
        stack.append(contentsOf: rawChildren)
        rawChildren.removeAll(keepingCapacity: false)

        while var current = stack.popLast() {
            if isKnownUniquelyReferenced(&current) {
                current.parent = nil
                current.cachedNonTemplateDisambiguated.removeAll(keepingCapacity: false)
                if !current.rawChildren.isEmpty {
                    stack.append(contentsOf: current.rawChildren)
                    current.rawChildren.removeAll(keepingCapacity: false)
                }
            }
        }
    }

    /// Creates a `FyreNode` iteratively from an engine ``FyreSubtreeNode``,
    /// wiring all `parent` back-links across the subtree without call-stack recursion.
    public convenience init(subtree: FyreSubtreeNode, parent: FyreNode? = nil) {
        self.init(
            id: subtree.id,
            kind: subtree.kind,
            tagName: subtree.tagName,
            textValue: subtree.textValue,
            attributes: subtree.attributes,
            controlState: subtree.controlState,
            interactionStates: subtree.interactionStates,
            resolvedStyleStatements: subtree.resolvedStyleStatements,
            children: [],
            parent: parent
        )

        let rootSubtreeChildren = subtree.children
        if !rootSubtreeChildren.isEmpty {
            var stack: [(node: FyreNode, subtreeChildren: [FyreSubtreeNode])] = [
                (self, rootSubtreeChildren),
            ]
            while let (currentNode, subtreeChildren) = stack.popLast() {
                var builtChildren: [FyreNode] = []
                builtChildren.reserveCapacity(subtreeChildren.count)
                for childSubtree in subtreeChildren {
                    let childNode = FyreNode(
                        id: childSubtree.id,
                        kind: childSubtree.kind,
                        tagName: childSubtree.tagName,
                        textValue: childSubtree.textValue,
                        attributes: childSubtree.attributes,
                        controlState: childSubtree.controlState,
                        interactionStates: childSubtree.interactionStates,
                        resolvedStyleStatements: childSubtree.resolvedStyleStatements,
                        children: [],
                        parent: currentNode
                    )
                    builtChildren.append(childNode)
                    let grandChildren = childSubtree.children
                    if !grandChildren.isEmpty {
                        stack.append((childNode, grandChildren))
                    }
                }
                currentNode.rawChildren = builtChildren
                currentNode.childrenMutationVersion &+= 1
            }
        }
    }

    func bumpServerControlSyncRevision() {
        serverControlSyncRevision = Self.allocateServerControlSyncRevision()
    }

    /// Collects readable announcement text for `aria-live` regions (explicit `aria-label`,
    /// or flattened non-comment descendant text nodes skipping `aria-hidden="true"` subtrees).
    var liveRegionAnnouncementText: String {
        if let label = accessibilitySpec.label {
            return label
        }
        var parts: [String] = []
        var stack: [FyreNode] = [self]
        while let current = stack.popLast() {
            switch current.kind {
            case .text:
                let trimmed = current.textValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    parts.append(trimmed)
                }
            case .element, .document, .documentFragment:
                if current !== self, current.accessibilitySpec.hidden == true {
                    continue
                }
                if let label = current.accessibilitySpec.label, current !== self {
                    parts.append(label)
                    continue
                }
                for child in current.children.reversed() {
                    stack.append(child)
                }
            case .comment, .template, .documentType:
                break
            }
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Exact Case-Sensitive Attribute Helpers

    /// Sets `name` to `value` if changed, returning `true` when a mutation occurred.
    @discardableResult
    public func setAttribute(_ name: String, value: String) -> Bool {
        guard attributes[name] != value else { return false }
        attributes[name] = value
        return true
    }

    /// Removes `name` if present, returning `true` when a mutation occurred.
    @discardableResult
    public func removeAttribute(_ name: String) -> Bool {
        guard attributes[name] != nil else { return false }
        attributes.removeValue(forKey: name)
        return true
    }

    /// Whether this node is disabled via engine interaction state or the `disabled` attribute.
    public var isDisabled: Bool {
        interactionStates.contains(.disabled) || isDisabledAttribute
    }

    /// Returns the exact case-sensitive attribute value for `name`.
    public func attributeValue(for name: String) -> String? {
        attributes[name]
    }

    /// Parses the exact case-sensitive attribute value for `name` using `strategy`.
    public func attributeValue<V, S: ParseStrategy>(
        for name: String,
        strategy: S
    ) -> V? where S.ParseInput == String, S.ParseOutput == V {
        attributes[name].flatMap { try? strategy.parse($0) }
    }

    /// Evaluates an HTML-style boolean attribute (case-sensitive).
    ///
    /// Absent attributes evaluate to `false`. Present attributes evaluate to
    /// `true` unless their value is explicitly `"false"`.
    public func boolAttribute(_ name: String) -> Bool {
        attributes[name].map { $0 != "false" } ?? false
    }

    /// Concatenated textual content of this node and its descendants (iterative, stack-safe).
    public var textContent: String {
        if kind == .text {
            return textValue
        }
        guard !children.isEmpty else {
            return ""
        }
        var result = ""
        var stack: [FyreNode] = []
        stack.reserveCapacity(children.count)
        for child in children.reversed() {
            stack.append(child)
        }
        while let current = stack.popLast() {
            if current.kind == .text {
                result.append(current.textValue)
            } else if !current.children.isEmpty {
                for child in current.children.reversed() {
                    stack.append(child)
                }
            }
        }
        return result
    }

    // MARK: - Child & Template Helpers

    /// Returns child nodes that do not declare a `template` attribute.
    public func nonTemplateChildren() -> [FyreNode] {
        children.filter { $0.templateName == nil }
    }

    /// Returns non-template child nodes that produce visible render output,
    /// excluding `.comment`, `.template`, and whitespace-only `.text` nodes.
    public func renderableNonTemplateChildren() -> [FyreNode] {
        children.filter { child in
            guard child.templateName == nil else { return false }
            switch child.kind {
            case .comment, .template:
                return false
            case .text:
                return !child.textValue.allSatisfy { $0.isWhitespace || $0.isNewline }
            case .document, .element, .documentType, .documentFragment:
                return true
            }
        }
    }

    /// Returns child nodes matching `template`, optionally including untemplated
    /// children when `default` is `true`.
    public func childNodes(in template: String, default: Bool = false) -> [FyreNode] {
        children.filter {
            $0.templateName == template || (`default` && $0.templateName == nil)
        }
    }

    /// Returns `true` if any direct child matches `template` (or has no `template`
    /// attribute when `default` is `true`).
    public func hasTemplate(_ template: String, default: Bool = false) -> Bool {
        children.contains {
            $0.templateName == template || (`default` && $0.templateName == nil)
        }
    }

    /// Lightweight, allocation-free render identity preserving structural SwiftUI view
    /// identity (such as `<NavigationStack>` or elements with an explicit `id="..."`).
    public var baseRenderID: FyreRenderID {
        if kind == .element, let explicitID, !explicitID.isEmpty {
            return .element(tagName: tagName, explicitID: explicitID, duplicateOrdinal: 0)
        }
        if kind == .element, tagName == "NavigationStack" {
            return .navigationStack(duplicateOrdinal: 0)
        }
        return .node(id, duplicateOrdinal: 0)
    }

    /// Stable SwiftUI `ForEach` identity that preserves structural view identity
    /// (such as `<NavigationStack>` or elements with an explicit `id="..."` attribute)
    /// across `resetDocument` navigations so SwiftUI animates stack pushes instead of
    /// tearing down and recreating the `NavigationStack`.
    public var stableRenderID: String {
        baseRenderID.stringRepresentation
    }

    /// A sibling node paired with a guaranteed-unique ``FyreRenderID`` for `ForEach`.
    public struct DisambiguatedChildNode: Identifiable {
        public let node: FyreNode
        public let id: FyreRenderID

        /// Canonical string rendering of ``id`` (preserved for diagnostics and legacy callers).
        public var renderID: String {
            id.stringRepresentation
        }
    }

    /// Disambiguates sibling nodes using per-key duplicate occurrence counts rather than
    /// sibling indices so inserting or removing unrelated siblings preserves identity.
    public static func disambiguatedChildren(_ nodes: [FyreNode]) -> [DisambiguatedChildNode] {
        guard !nodes.isEmpty else { return [] }
        if nodes.count == 1 {
            let only = nodes[0]
            return [DisambiguatedChildNode(node: only, id: only.baseRenderID)]
        }

        var seenCounts: [FyreRenderID: Int] = [:]
        seenCounts.reserveCapacity(nodes.count)
        var result: [DisambiguatedChildNode] = []
        result.reserveCapacity(nodes.count)

        for child in nodes {
            let baseID = child.baseRenderID
            let ordinal = seenCounts[baseID, default: 0]
            seenCounts[baseID] = ordinal + 1
            let resolved = ordinal == 0 ? baseID : baseID.withDuplicateOrdinal(ordinal)
            result.append(DisambiguatedChildNode(node: child, id: resolved))
        }
        return result
    }

    /// Returns disambiguated non-template children, caching the result across render
    /// passes whenever `children` and child `template`/`id` attributes are unchanged.
    public func disambiguatedNonTemplateChildren() -> [DisambiguatedChildNode] {
        let currentChildren = self.children
        var maxChildIdentityVersion: UInt64 = 0
        for child in currentChildren {
            // Subscribe `@Observable` tracking solely to `templateName` and `explicitID`
            // without touching unrelated child attributes.
            _ = child.templateName
            _ = child.explicitID
            if child.childIdentityVersion > maxChildIdentityVersion {
                maxChildIdentityVersion = child.childIdentityVersion
            }
        }

        if hasNonTemplateDisambiguatedCache,
           cachedNonTemplateChildrenVersion == childrenMutationVersion,
           cachedNonTemplateMaxChildIdentityVersion == maxChildIdentityVersion
        {
            return cachedNonTemplateDisambiguated
        }

        var nonTemplate: [FyreNode] = []
        nonTemplate.reserveCapacity(currentChildren.count)
        for child in currentChildren where child.templateName == nil {
            nonTemplate.append(child)
        }
        let computed = Self.disambiguatedChildren(nonTemplate)
        cachedNonTemplateDisambiguated = computed
        cachedNonTemplateChildrenVersion = childrenMutationVersion
        cachedNonTemplateMaxChildIdentityVersion = maxChildIdentityVersion
        hasNonTemplateDisambiguatedCache = true
        return computed
    }

    /// Renders all non-template child nodes via ``NodeView`` with disambiguated sibling IDs.
    @ViewBuilder
    public func childrenViews() -> some View {
        ForEach(disambiguatedNonTemplateChildren()) { item in
            NodeView(node: item.node)
        }
    }

    /// Renders child nodes belonging to `template` (and optionally untemplated
    /// children when `default` is `true`) via ``NodeView`` with disambiguated sibling IDs.
    @ViewBuilder
    public func childrenViews(in template: String, default: Bool = false) -> some View {
        ForEach(Self.disambiguatedChildren(childNodes(in: template, default: `default`))) { item in
            NodeView(node: item.node)
        }
    }

    // MARK: - Iterative Teardown & Snapshotting

    /// Detaches raw children and clears internal caches without emitting `@Observable`
    /// notifications on already-evicted nodes.
    func drainRawChildrenForEviction() -> [FyreNode] {
        parent = nil
        cachedNonTemplateDisambiguated.removeAll(keepingCapacity: false)
        hasNonTemplateDisambiguatedCache = false
        guard !rawChildren.isEmpty else { return [] }
        var drained: [FyreNode] = []
        swap(&drained, &rawChildren)
        return drained
    }

    /// Iteratively clears raw `children` and `parent` links across this subtree so ARC
    /// deallocation of deeply nested trees never overflows the call stack or triggers
    /// O(N) `@Observable` notification storms on evicted subtrees.
    func unlinkSubtreeIteratively() {
        var stack: [FyreNode] = [self]
        while let current = stack.popLast() {
            let detached = current.drainRawChildrenForEviction()
            if !detached.isEmpty {
                stack.append(contentsOf: detached)
            }
        }
    }

    /// Captures an immutable, `Sendable` snapshot of this node and its entire
    /// descendant tree iteratively (used for frozen navigation back-stack rendering).
    public func frozenSnapshot() -> FyreNodeSnapshot {
        struct Frame {
            let node: FyreNode
            var childIndex: Int
            var builtChildren: [FyreNodeSnapshot]
        }

        var rootFrame = Frame(node: self, childIndex: 0, builtChildren: [])
        rootFrame.builtChildren.reserveCapacity(children.count)
        var stack: [Frame] = [rootFrame]

        while var frame = stack.popLast() {
            let nodeChildren = frame.node.children
            if frame.childIndex < nodeChildren.count {
                let nextChild = nodeChildren[frame.childIndex]
                frame.childIndex += 1
                stack.append(frame)

                var childFrame = Frame(node: nextChild, childIndex: 0, builtChildren: [])
                childFrame.builtChildren.reserveCapacity(nextChild.children.count)
                stack.append(childFrame)
            } else {
                let snapshot = FyreNodeSnapshot(
                    id: frame.node.id,
                    kind: frame.node.kind,
                    tagName: frame.node.tagName,
                    textValue: frame.node.textValue,
                    attributes: frame.node.attributes,
                    controlState: frame.node.controlState,
                    interactionStates: frame.node.interactionStates,
                    resolvedStyleStatements: frame.node.resolvedStyleStatements,
                    children: frame.builtChildren
                )
                if stack.isEmpty {
                    return snapshot
                }
                stack[stack.count - 1].builtChildren.append(snapshot)
            }
        }

        return FyreNodeSnapshot(
            id: id,
            kind: kind,
            tagName: tagName,
            textValue: textValue,
            attributes: attributes,
            controlState: controlState,
            interactionStates: interactionStates,
            resolvedStyleStatements: resolvedStyleStatements,
            children: []
        )
    }
}

/// An immutable, value-typed snapshot of a ``FyreNode`` subtree.
///
/// Children are stored inside an iterative-teardown reference box so dropping
/// deeply nested snapshots (depth 2,000+) never triggers recursive ARC stack overflows.
/// Each snapshot receives a unique monotonic ``captureID`` for O(1) materialization caching.
public struct FyreNodeSnapshot: Identifiable, Sendable, Equatable {
    private static let captureIDLock = Mutex<UInt64>(0)

    private static func allocateCaptureID() -> UInt64 {
        captureIDLock.withLock { value in
            value &+= 1
            if value == 0 {
                value = 1
            }
            return value
        }
    }

    private final class ChildrenBox: @unchecked Sendable {
        var children: [FyreNodeSnapshot]

        init(_ children: [FyreNodeSnapshot]) {
            self.children = children
        }

        deinit {
            guard !children.isEmpty else { return }
            var stack: [ChildrenBox] = []
            var current = children
            children.removeAll(keepingCapacity: false)
            for child in current {
                if let box = child.childrenBox {
                    stack.append(box)
                }
            }
            current.removeAll(keepingCapacity: false)

            while var box = stack.popLast() {
                if isKnownUniquelyReferenced(&box) {
                    var nested = box.children
                    box.children.removeAll(keepingCapacity: false)
                    for child in nested {
                        if let childBox = child.childrenBox {
                            stack.append(childBox)
                        }
                    }
                    nested.removeAll(keepingCapacity: false)
                }
            }
        }
    }

    public let id: FyreNodeID

    /// Monotonic snapshot capture identifier enabling O(1) identity checks in
    /// `FrozenSnapshotMaterializer` (excluded from structural ``==`` comparisons).
    public let captureID: UInt64

    public let kind: FyreNodeKind
    public let tagName: String
    public let textValue: String
    public let attributes: [String: String]
    public let controlState: FyreControlState
    public let interactionStates: FyreInteractionStates
    public let resolvedStyleStatements: [String]?
    private let childrenBox: ChildrenBox?

    public var children: [FyreNodeSnapshot] {
        childrenBox?.children ?? []
    }

    public init(
        id: FyreNodeID,
        kind: FyreNodeKind,
        tagName: String = "",
        textValue: String = "",
        attributes: [String: String] = [:],
        controlState: FyreControlState = .none,
        interactionStates: FyreInteractionStates = [],
        resolvedStyleStatements: [String]? = nil,
        children: [FyreNodeSnapshot] = []
    ) {
        self.id = id
        self.captureID = Self.allocateCaptureID()
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.resolvedStyleStatements = resolvedStyleStatements
        self.childrenBox = children.isEmpty ? nil : ChildrenBox(children)
    }

    /// Iterative structural equality comparison (excluding ``captureID``) with an O(1)
    /// fast path when comparing copies of the same captured snapshot.
    public static func == (lhs: FyreNodeSnapshot, rhs: FyreNodeSnapshot) -> Bool {
        if lhs.captureID == rhs.captureID {
            return true
        }
        var stack: [(FyreNodeSnapshot, FyreNodeSnapshot)] = [(lhs, rhs)]
        while let (a, b) = stack.popLast() {
            if a.captureID == b.captureID {
                continue
            }
            let aChildren = a.childrenBox?.children ?? []
            let bChildren = b.childrenBox?.children ?? []
            guard a.id == b.id,
                  a.kind == b.kind,
                  a.tagName == b.tagName,
                  a.textValue == b.textValue,
                  a.attributes == b.attributes,
                  a.controlState == b.controlState,
                  a.interactionStates == b.interactionStates,
                  a.resolvedStyleStatements == b.resolvedStyleStatements,
                  aChildren.count == bChildren.count
            else {
                return false
            }
            if !aChildren.isEmpty {
                for index in aChildren.indices.reversed() {
                    stack.append((aChildren[index], bChildren[index]))
                }
            }
        }
        return true
    }

    /// Reconstructs a detached ``FyreNode`` tree iteratively with all `parent` back-links intact.
    @MainActor
    public func toFyreNode() -> FyreNode {
        let root = FyreNode(
            id: id,
            kind: kind,
            tagName: tagName,
            textValue: textValue,
            attributes: attributes,
            controlState: controlState,
            interactionStates: interactionStates,
            resolvedStyleStatements: resolvedStyleStatements,
            children: [],
            parent: nil
        )

        let rootChildren = self.children
        if !rootChildren.isEmpty {
            var stack: [(node: FyreNode, snapshotChildren: [FyreNodeSnapshot])] = [
                (root, rootChildren),
            ]
            while let (currentNode, snapshotChildren) = stack.popLast() {
                var builtChildren: [FyreNode] = []
                builtChildren.reserveCapacity(snapshotChildren.count)
                for childSnapshot in snapshotChildren {
                    let childNode = FyreNode(
                        id: childSnapshot.id,
                        kind: childSnapshot.kind,
                        tagName: childSnapshot.tagName,
                        textValue: childSnapshot.textValue,
                        attributes: childSnapshot.attributes,
                        controlState: childSnapshot.controlState,
                        interactionStates: childSnapshot.interactionStates,
                        resolvedStyleStatements: childSnapshot.resolvedStyleStatements,
                        children: [],
                        parent: currentNode
                    )
                    builtChildren.append(childNode)
                    let grandChildren = childSnapshot.children
                    if !grandChildren.isEmpty {
                        stack.append((childNode, grandChildren))
                    }
                }
                currentNode.rawChildren = builtChildren
                currentNode.childrenMutationVersion &+= 1
            }
        }

        return root
    }
}
