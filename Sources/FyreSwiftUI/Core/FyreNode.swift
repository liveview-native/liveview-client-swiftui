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
    public var attributes: [String: String]
    public var controlState: FyreControlState
    public var interactionStates: FyreInteractionStates
    public var children: [FyreNode]
    public weak var parent: FyreNode?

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
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.children = children
        self.parent = parent

        for child in self.children {
            child.parent = self
        }
    }

    /// Creates a `FyreNode` recursively from an engine ``FyreSubtreeNode``,
    /// wiring all `parent` back-links across the subtree.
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
        self.children = subtree.children.map { FyreNode(subtree: $0, parent: self) }
    }

    // MARK: - Exact Case-Sensitive Attribute Helpers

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

    /// Concatenated textual content of this node and its descendants.
    public var textContent: String {
        if kind == .text {
            return textValue
        }
        return children.map(\.textContent).joined()
    }

    // MARK: - Child & Template Helpers

    /// Returns child nodes that do not declare a `template` attribute.
    public func nonTemplateChildren() -> [FyreNode] {
        children.filter { $0.attributes["template"] == nil }
    }

    /// Returns child nodes matching `template`, optionally including untemplated
    /// children when `default` is `true`.
    public func childNodes(in template: String, default: Bool = false) -> [FyreNode] {
        children.filter {
            $0.attributes["template"] == template || (`default` && $0.attributes["template"] == nil)
        }
    }

    /// Returns `true` if any direct child matches `template` (or has no `template`
    /// attribute when `default` is `true`).
    public func hasTemplate(_ template: String, default: Bool = false) -> Bool {
        children.contains {
            $0.attributes["template"] == template || (`default` && $0.attributes["template"] == nil)
        }
    }

    /// Stable SwiftUI `ForEach` identity that preserves structural view identity
    /// (such as `<NavigationStack>` or elements with an explicit `id="..."` attribute)
    /// across `resetDocument` navigations so SwiftUI animates stack pushes instead of
    /// tearing down and recreating the `NavigationStack`.
    public var stableRenderID: String {
        if kind == .element, let explicitID = attributes["id"], !explicitID.isEmpty {
            return "el:\(tagName):\(explicitID)"
        }
        if kind == .element, tagName == "NavigationStack" {
            return "el:NavigationStack"
        }
        return "node:\(id)"
    }

    /// Renders all non-template child nodes via ``NodeView``.
    @ViewBuilder
    public func childrenViews() -> some View {
        ForEach(nonTemplateChildren(), id: \.stableRenderID) { child in
            NodeView(node: child)
        }
    }

    /// Renders child nodes belonging to `template` (and optionally untemplated
    /// children when `default` is `true`) via ``NodeView``.
    @ViewBuilder
    public func childrenViews(in template: String, default: Bool = false) -> some View {
        ForEach(childNodes(in: template, default: `default`), id: \.stableRenderID) { child in
            NodeView(node: child)
        }
    }

    // MARK: - Snapshotting

    /// Captures an immutable, `Sendable` snapshot of this node and its entire
    /// descendant tree (used for frozen navigation back-stack rendering).
    public func frozenSnapshot() -> FyreNodeSnapshot {
        FyreNodeSnapshot(
            id: id,
            kind: kind,
            tagName: tagName,
            textValue: textValue,
            attributes: attributes,
            controlState: controlState,
            interactionStates: interactionStates,
            children: children.map { $0.frozenSnapshot() }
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

    /// Reconstructs a detached ``FyreNode`` tree with all `parent` back-links intact.
    @MainActor
    public func toFyreNode() -> FyreNode {
        buildNode(parent: nil)
    }

    @MainActor
    private func buildNode(parent: FyreNode?) -> FyreNode {
        let node = FyreNode(
            id: id,
            kind: kind,
            tagName: tagName,
            textValue: textValue,
            attributes: attributes,
            controlState: controlState,
            interactionStates: interactionStates,
            children: [],
            parent: parent
        )
        node.children = children.map { $0.buildNode(parent: node) }
        return node
    }
}
