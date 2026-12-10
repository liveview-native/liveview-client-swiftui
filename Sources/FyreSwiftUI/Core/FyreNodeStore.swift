import Foundation
import Observation
import os
import FyreBridge

/// Owns the authoritative, reactive ``FyreNode`` tree for a single tab session
/// and applies atomic ``RenderCommit`` batches from the engine.
@Observable
@MainActor
public final class FyreNodeStore {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "NodeStore")

    /// Result of applying a ``RenderCommit`` batch.
    public enum ApplyResult: Sendable, Equatable {
        /// All operations in the commit were applied successfully.
        case applied
        /// Commit sequence was non-contiguous and did not begin with `.resetDocument`.
        case sequenceGap(expected: UInt64, received: UInt64)
    }

    /// The current document root node, if loaded.
    public private(set) var root: FyreNode?

    /// The sequence number of the last successfully applied commit.
    public private(set) var lastSequence: UInt64 = 0

    /// The currently focused node identifier, if any.
    public private(set) var focusedNodeID: FyreNodeID?

    /// Optional geometry snapshot kept in sync on document reset and subtree removal.
    @ObservationIgnored
    public weak var geometry: GeometrySnapshot?

    /// Total number of live nodes indexed in this store.
    public var nodeCount: Int {
        nodesByID.count
    }

    @ObservationIgnored
    private var nodesByID: [FyreNodeID: FyreNode] = [:]

    public init(geometry: GeometrySnapshot? = nil) {
        self.geometry = geometry
    }

    /// Looks up a live ``FyreNode`` in O(1) time by its engine-assigned identifier.
    public func node(for id: FyreNodeID) -> FyreNode? {
        nodesByID[id]
    }

    /// Applies all operations in `commit` atomically on the main actor.
    ///
    /// Enforces monotonic sequence continuity (`commit.sequence == lastSequence + 1`),
    /// unless the first operation in `commit.ops` is `.resetDocument`, which resets
    /// the document and adopts `commit.sequence`. On a sequence gap, no state is
    /// mutated and `.sequenceGap(expected:received:)` is returned.
    @discardableResult
    public func apply(_ commit: RenderCommit) -> ApplyResult {
        let startsWithReset: Bool
        if case .resetDocument = commit.ops.first {
            startsWithReset = true
        } else {
            startsWithReset = false
        }

        let expectedSequence = lastSequence &+ 1
        if !startsWithReset && commit.sequence != expectedSequence {
            Self.logger.warning(
                "RenderCommit sequence gap: expected \(expectedSequence), received \(commit.sequence)"
            )
            return .sequenceGap(expected: expectedSequence, received: commit.sequence)
        }

        for op in commit.ops {
            applyOp(op)
        }

        lastSequence = commit.sequence
        return .applied
    }

    /// Clears all nodes, focus state, sequence tracking, and associated geometry.
    public func reset() {
        nodesByID.removeAll()
        geometry?.reset()
        root = nil
        focusedNodeID = nil
        lastSequence = 0
    }

    // MARK: - Individual Operation Application

    private func applyOp(_ op: RenderOp) {
        switch op {
        case .resetDocument(let rootSubtree):
            nodesByID.removeAll(keepingCapacity: true)
            geometry?.reset()
            focusedNodeID = nil

            let newRoot = FyreNode(subtree: rootSubtree)
            registerSubtree(newRoot)
            root = newRoot

        case .insertSubtree(let parentID, let previousSiblingID, let subtree):
            guard let parent = nodesByID[parentID] else {
                Self.logger.warning("insertSubtree ignored: missing parent \(parentID)")
                return
            }

            // If a node with this ID already exists, detach and evict its stale subtree first
            // to guarantee there are no duplicate children or leaked descendant IDs.
            if let existing = nodesByID[subtree.id] {
                detachAndEvictSubtree(existing)
            }

            let newNode = FyreNode(subtree: subtree, parent: parent)
            registerSubtree(newNode)

            if let previousSiblingID {
                if let siblingIndex = parent.children.firstIndex(where: { $0.id == previousSiblingID }) {
                    parent.children.insert(newNode, at: siblingIndex + 1)
                } else {
                    Self.logger.warning(
                        "insertSubtree: previousSiblingID \(previousSiblingID) not found under parent \(parentID); appending"
                    )
                    parent.children.append(newNode)
                }
            } else {
                // `previousSiblingID == nil` inserts at index 0 (prepend).
                parent.children.insert(newNode, at: 0)
            }
            newNode.parent = parent

        case .removeNode(let nodeID):
            guard let node = nodesByID[nodeID] else {
                return
            }
            detachAndEvictSubtree(node)

        case .setAttribute(let nodeID, let name, let value):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setAttribute ignored: missing node \(nodeID)")
                return
            }
            node.attributes[name] = value

        case .removeAttribute(let nodeID, let name):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("removeAttribute ignored: missing node \(nodeID)")
                return
            }
            node.attributes.removeValue(forKey: name)

        case .setText(let nodeID, let value):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setText ignored: missing node \(nodeID)")
                return
            }
            node.textValue = value

        case .setControlState(let nodeID, let state):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setControlState ignored: missing node \(nodeID)")
                return
            }
            node.controlState = state

        case .setFocus(let nodeID):
            focusedNodeID = nodeID

        case .setInteractionStates(let nodeID, let states):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setInteractionStates ignored: missing node \(nodeID)")
                return
            }
            node.interactionStates = states
        }
    }

    private func registerSubtree(_ node: FyreNode) {
        nodesByID[node.id] = node
        for child in node.children {
            child.parent = node
            registerSubtree(child)
        }
    }

    private func detachAndEvictSubtree(_ node: FyreNode) {
        if let parent = node.parent {
            parent.children.removeAll { $0.id == node.id }
            node.parent = nil
        } else if root?.id == node.id {
            root = nil
        }

        var removedIDs: [FyreNodeID] = []
        collectAndRemoveSubtree(node, removedIDs: &removedIDs)

        if !removedIDs.isEmpty {
            geometry?.removeNodes(removedIDs)
            if let focused = focusedNodeID, removedIDs.contains(focused) {
                focusedNodeID = nil
            }
        }
    }

    private func collectAndRemoveSubtree(_ node: FyreNode, removedIDs: inout [FyreNodeID]) {
        removedIDs.append(node.id)
        nodesByID.removeValue(forKey: node.id)
        for child in node.children {
            collectAndRemoveSubtree(child, removedIDs: &removedIDs)
        }
    }
}
