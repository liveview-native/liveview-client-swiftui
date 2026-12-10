import Foundation
import Observation
import SwiftUI
import FyreBridge

/// A reactive node in the live rendered Fyre DOM tree.
///
/// Each `FyreNode` mirrors a node pushed from the engine via ``RenderCommit``
/// operations. Because it is `@Observable` and `@MainActor`-isolated, SwiftUI
/// views reading its attributes, text, control state, or children update with
/// fine-grained invalidation.
@Observable
@MainActor
public final class FyreNode: Identifiable {
    public let id: FyreNodeID
    public let kind: FyreNodeKind
    public let tagName: String
    public var textValue: String
    public var attributes: [String: String] {
        didSet {
            let nextTemplate = attributes["template"]
            if templateName != nextTemplate {
                templateName = nextTemplate
            }
            let nextID = attributes["id"]
            if explicitID != nextID {
                explicitID = nextID
            }
            let nextDisabled = attributes["disabled"].map { $0 != "false" } ?? false
            if isDisabledAttribute != nextDisabled {
                isDisabledAttribute = nextDisabled
            }
        }
    }

    /// Separately tracked `template` attribute so parent containers reading child
    /// template membership do not invalidate when unrelated child attributes change.
    public private(set) var templateName: String?

    /// Separately tracked explicit `id` attribute so `stableRenderID` and scroll
    /// anchoring do not subscribe to unrelated attribute mutations.
    public private(set) var explicitID: String?

    /// Separately tracked boolean evaluation of the `disabled` attribute.
    public private(set) var isDisabledAttribute: Bool

    public var controlState: FyreControlState
    public var interactionStates: FyreInteractionStates
    public var children: [FyreNode]

    @ObservationIgnored
    public weak var parent: FyreNode?

    /// Token identifying the most recent live `NodeGeometryTrackingModifier` instance
    /// that reported geometry for this node, preventing stale `.onDisappear` callbacks
    /// from dismissing views (e.g. closing sheets or navigation transitions) from
    /// clobbering a newer live view's geometry state.
    @ObservationIgnored
    var activeGeometryOwnerID: UInt64 = 0

    /// Creates a `FyreNode` directly from explicit property values.
    public init(
        id: FyreNodeID,
        kind: FyreNodeKind,
        tagName: String = "",
        textValue: String = "",
        attributes: [String: String] = [:],
        controlState: FyreControlState = .none,
        interactionStates: FyreInteractionStates = [],
        children: [FyreNode] = [],
        parent: FyreNode? = nil
    ) {
        self.id = id
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.templateName = attributes["template"]
        self.explicitID = attributes["id"]
        self.isDisabledAttribute = attributes["disabled"].map { $0 != "false" } ?? false
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.children = children
        self.parent = parent

        for child in self.children {
            child.parent = self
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
            children: [],
            parent: parent
        )

        if !subtree.children.isEmpty {
            var stack: [(node: FyreNode, subtreeChildren: [FyreSubtreeNode])] = [
                (self, subtree.children),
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
                        children: [],
                        parent: currentNode
                    )
                    builtChildren.append(childNode)
                    if !childSubtree.children.isEmpty {
                        stack.append((childNode, childSubtree.children))
                    }
                }
                currentNode.children = builtChildren
            }
        }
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

    /// The `style` attribute containing SwiftUI modifier syntax, if present.
    public var style: String? {
        attributes["style"]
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

    /// Stable SwiftUI `ForEach` identity that preserves structural view identity
    /// (such as `<NavigationStack>` or elements with an explicit `id="..."` attribute)
    /// across `resetDocument` navigations so SwiftUI animates stack pushes instead of
    /// tearing down and recreating the `NavigationStack`.
    public var stableRenderID: String {
        if kind == .element, let explicitID, !explicitID.isEmpty {
            return "el:\(tagName):\(explicitID)"
        }
        if kind == .element, tagName == "NavigationStack" {
            return "el:NavigationStack"
        }
        return "node:\(id)"
    }

    struct DisambiguatedChildNode {
        let node: FyreNode
        let renderID: String
    }

    static func disambiguatedChildren(_ nodes: [FyreNode]) -> [DisambiguatedChildNode] {
        var seenRenderIDs: Set<String> = []
        seenRenderIDs.reserveCapacity(nodes.count)
        var result: [DisambiguatedChildNode] = []
        result.reserveCapacity(nodes.count)

        for (index, child) in nodes.enumerated() {
            let baseID = child.stableRenderID
            var candidate = baseID
            if !seenRenderIDs.insert(candidate).inserted {
                candidate = "\(baseID)#dup:\(child.id):\(index)"
                var salt = 1
                while !seenRenderIDs.insert(candidate).inserted {
                    candidate = "\(baseID)#dup:\(child.id):\(index):\(salt)"
                    salt += 1
                }
            }
            result.append(DisambiguatedChildNode(node: child, renderID: candidate))
        }
        return result
    }

    /// Renders all non-template child nodes via ``NodeView`` with disambiguated sibling IDs.
    @ViewBuilder
    public func childrenViews() -> some View {
        ForEach(Self.disambiguatedChildren(nonTemplateChildren()), id: \.renderID) { item in
            NodeView(node: item.node)
        }
    }

    /// Renders child nodes belonging to `template` (and optionally untemplated
    /// children when `default` is `true`) via ``NodeView`` with disambiguated sibling IDs.
    @ViewBuilder
    public func childrenViews(in template: String, default: Bool = false) -> some View {
        ForEach(Self.disambiguatedChildren(childNodes(in: template, default: `default`)), id: \.renderID) { item in
            NodeView(node: item.node)
        }
    }

    // MARK: - Iterative Teardown & Snapshotting

    /// Iteratively clears `children` and `parent` links across this subtree so ARC
    /// deallocation of deeply nested trees never overflows the call stack.
    func unlinkSubtreeIteratively() {
        var stack: [FyreNode] = [self]
        while let current = stack.popLast() {
            current.parent = nil
            if !current.children.isEmpty {
                let childrenCopy = current.children
                current.children.removeAll(keepingCapacity: false)
                stack.append(contentsOf: childrenCopy)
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
            children: []
        )
    }
}

/// An immutable, value-typed snapshot of a ``FyreNode`` subtree.
///
/// Snapshots are safe to store across navigation transitions and can be
/// materialized back into a detached ``FyreNode`` hierarchy via ``toFyreNode()``
/// so frozen swipe-back views render identically through ``NodeView``.
public struct FyreNodeSnapshot: Identifiable, Sendable, Equatable {
    public let id: FyreNodeID
    public let kind: FyreNodeKind
    public let tagName: String
    public let textValue: String
    public let attributes: [String: String]
    public let controlState: FyreControlState
    public let interactionStates: FyreInteractionStates
    public let children: [FyreNodeSnapshot]

    public init(
        id: FyreNodeID,
        kind: FyreNodeKind,
        tagName: String = "",
        textValue: String = "",
        attributes: [String: String] = [:],
        controlState: FyreControlState = .none,
        interactionStates: FyreInteractionStates = [],
        children: [FyreNodeSnapshot] = []
    ) {
        self.id = id
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.children = children
    }

    /// Iterative equality comparison that avoids call-stack recursion on deep snapshot trees.
    public static func == (lhs: FyreNodeSnapshot, rhs: FyreNodeSnapshot) -> Bool {
        var stack: [(FyreNodeSnapshot, FyreNodeSnapshot)] = [(lhs, rhs)]
        while let (a, b) = stack.popLast() {
            guard a.id == b.id,
                  a.kind == b.kind,
                  a.tagName == b.tagName,
                  a.textValue == b.textValue,
                  a.attributes == b.attributes,
                  a.controlState == b.controlState,
                  a.interactionStates == b.interactionStates,
                  a.children.count == b.children.count
            else {
                return false
            }
            if !a.children.isEmpty {
                for index in a.children.indices.reversed() {
                    stack.append((a.children[index], b.children[index]))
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
            children: [],
            parent: nil
        )

        if !children.isEmpty {
            var stack: [(node: FyreNode, snapshotChildren: [FyreNodeSnapshot])] = [
                (root, children),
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
                        children: [],
                        parent: currentNode
                    )
                    builtChildren.append(childNode)
                    if !childSnapshot.children.isEmpty {
                        stack.append((childNode, childSnapshot.children))
                    }
                }
                currentNode.children = builtChildren
            }
        }

        return root
    }
}
