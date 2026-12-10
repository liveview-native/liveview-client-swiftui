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
        /// Commit sequence was non-contiguous (or a stale `.resetDocument` replay).
        case sequenceGap(expected: UInt64, received: UInt64)
    }

    /// The current document root node, if loaded.
    public private(set) var root: FyreNode?

    /// The sequence number of the last successfully applied commit.
    public private(set) var lastSequence: UInt64 = 0

    /// The currently focused node identifier, if any.
    public private(set) var focusedNodeID: FyreNodeID?

    /// Observable total number of live nodes indexed in this store.
    public private(set) var nodeCount: Int = 0

    /// Optional geometry snapshot kept in sync on document reset and subtree removal.
    @ObservationIgnored
    public weak var geometry: GeometrySnapshot?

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
    /// unless the first operation in `commit.ops` is `.resetDocument` with a newer sequence
    /// (`lastSequence == 0 || commit.sequence > lastSequence`), which resets the document
    /// and adopts `commit.sequence`. On a sequence gap or stale reset, no state is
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
        if startsWithReset {
            if lastSequence > 0 && commit.sequence <= lastSequence {
                Self.logger.warning(
                    "Stale resetDocument RenderCommit rejected: lastSequence \(self.lastSequence), received \(commit.sequence)"
                )
                return .sequenceGap(expected: expectedSequence, received: commit.sequence)
            }
        } else if commit.sequence != expectedSequence {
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
        root?.unlinkSubtreeIteratively()
        nodesByID.removeAll(keepingCapacity: false)
        syncNodeCount()
        geometry?.reset()
        if root != nil {
            root = nil
        }
        if focusedNodeID != nil {
            focusedNodeID = nil
        }
        if lastSequence != 0 {
            lastSequence = 0
        }
    }

    /// Reclaims excess hash-table buffer capacity after large tree shrinks or memory pressure.
    public func shrinkIfNeeded() {
        guard nodesByID.capacity > max(64, nodesByID.count * 4) else { return }
        var compacted: [FyreNodeID: FyreNode] = [:]
        compacted.reserveCapacity(nodesByID.count)
        for (id, node) in nodesByID {
            compacted[id] = node
        }
        nodesByID = compacted
    }

    // MARK: - Individual Operation Application

    private enum InsertPosition {
        case prepend
        case afterSibling(FyreNodeID)
        case append
    }

    private func applyOp(_ op: RenderOp) {
        switch op {
        case .resetDocument(let rootSubtree):
            root?.unlinkSubtreeIteratively()
            nodesByID.removeAll(keepingCapacity: true)
            geometry?.reset()
            if focusedNodeID != nil {
                focusedNodeID = nil
            }

            let newRoot = FyreNode(subtree: rootSubtree)
            registerSubtree(newRoot)
            root = newRoot

        case .insertSubtree(let parentID, let previousSiblingID, let subtree):
            guard let parent = nodesByID[parentID] else {
                Self.logger.warning("insertSubtree ignored: missing parent \(parentID)")
                return
            }

            // Collect all IDs in `subtree` iteratively and reject duplicate IDs within the subtree.
            var subtreeIDs: Set<FyreNodeID> = []
            var walkStack: [FyreSubtreeNode] = [subtree]
            while let current = walkStack.popLast() {
                guard subtreeIDs.insert(current.id).inserted else {
                    Self.logger.warning(
                        "insertSubtree ignored: duplicate node ID \(current.id) inside subtree rooted at \(subtree.id)"
                    )
                    return
                }
                walkStack.append(contentsOf: current.children)
            }

            // Reject self or ancestor re-insertion by walking parent pointers upward to root.
            var ancestor: FyreNode? = parent
            while let current = ancestor {
                if subtreeIDs.contains(current.id) {
                    Self.logger.warning(
                        "insertSubtree ignored: subtree rooted at \(subtree.id) collides with parent or ancestor \(current.id)"
                    )
                    return
                }
                ancestor = current.parent
            }

            // Capture target insertion anchor before evicting any colliding live nodes.
            let insertPosition: InsertPosition
            if let previousSiblingID {
                if let siblingIndex = parent.children.firstIndex(where: { $0.id == previousSiblingID }) {
                    var survivingAnchor: FyreNodeID?
                    var index = siblingIndex
                    while index >= 0 {
                        let candidate = parent.children[index]
                        if !subtreeIDs.contains(candidate.id) {
                            survivingAnchor = candidate.id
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
                    Self.logger.warning(
                        "insertSubtree: previousSiblingID \(previousSiblingID) not found under parent \(parentID); appending"
                    )
                    insertPosition = .append
                }
            } else {
                // `previousSiblingID == nil` inserts at index 0 (prepend).
                insertPosition = .prepend
            }

            // Evict any existing live nodes colliding with ANY ID in `subtree` (root or descendants).
            for collidingID in subtreeIDs {
                if let existing = nodesByID[collidingID] {
                    detachAndEvictSubtree(existing)
                }
            }

            // Re-verify parent identity after eviction before attaching.
            guard nodesByID[parentID] === parent else {
                Self.logger.warning("insertSubtree aborted: parent \(parentID) no longer live after eviction")
                return
            }

            let newNode = FyreNode(subtree: subtree, parent: parent)
            registerSubtree(newNode)

            switch insertPosition {
            case .prepend:
                parent.children.insert(newNode, at: 0)
            case .afterSibling(let anchorID):
                if let siblingIndex = parent.children.firstIndex(where: { $0.id == anchorID }) {
                    parent.children.insert(newNode, at: siblingIndex + 1)
                } else {
                    parent.children.append(newNode)
                }
            case .append:
                parent.children.append(newNode)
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
            if node.setAttribute(name, value: value) {
                syncControlStateIfNeeded(for: node, mutatedAttribute: name, isRemoval: false)
            }

        case .removeAttribute(let nodeID, let name):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("removeAttribute ignored: missing node \(nodeID)")
                return
            }
            if node.removeAttribute(name) {
                syncControlStateIfNeeded(for: node, mutatedAttribute: name, isRemoval: true)
            }

        case .setText(let nodeID, let value):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setText ignored: missing node \(nodeID)")
                return
            }
            if node.textValue != value {
                node.textValue = value
            }

        case .setControlState(let nodeID, let state):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setControlState ignored: missing node \(nodeID)")
                return
            }
            if node.controlState != state {
                node.controlState = state
            }

        case .setFocus(let nodeID):
            if let targetID = nodeID {
                guard nodesByID[targetID] != nil else {
                    Self.logger.debug("setFocus ignored: missing node \(targetID)")
                    return
                }
                if focusedNodeID != targetID {
                    focusedNodeID = targetID
                }
            } else if focusedNodeID != nil {
                focusedNodeID = nil
            }

        case .setInteractionStates(let nodeID, let states):
            guard let node = nodesByID[nodeID] else {
                Self.logger.debug("setInteractionStates ignored: missing node \(nodeID)")
                return
            }
            if node.interactionStates != states {
                node.interactionStates = states
            }
        }
    }

    // MARK: - Control-Attribute Synchronization

    private func syncControlStateIfNeeded(
        for node: FyreNode,
        mutatedAttribute name: String,
        isRemoval: Bool
    ) {
        switch node.controlState {
        case .none:
            return

        case .text(_, let selectionStart, let selectionEnd):
            guard name == "value" || name == "text" else { return }
            let nextText: String
            if !isRemoval, let direct = node.attributeValue(for: name) {
                nextText = direct
            } else {
                nextText = node.attributeValue(for: "value") ?? node.attributeValue(for: "text") ?? ""
            }
            let clampedStart = selectionStart.flatMap { $0 <= nextText.count ? $0 : nil }
            let clampedEnd = selectionEnd.flatMap { $0 <= nextText.count ? $0 : nil }
            let updated: FyreControlState = .text(
                value: nextText,
                selectionStart: clampedStart,
                selectionEnd: clampedEnd
            )
            if node.controlState != updated {
                node.controlState = updated
            }

        case .checked:
            guard name == "isOn" || name == "checked" || name == "isExpanded" else { return }
            let nextChecked: Bool
            if !isRemoval, let raw = node.attributeValue(for: name) {
                nextChecked = raw != "false"
            } else {
                nextChecked = node.boolAttribute("isOn")
                    || node.boolAttribute("checked")
                    || node.boolAttribute("isExpanded")
            }
            let updated: FyreControlState = .checked(nextChecked)
            if node.controlState != updated {
                node.controlState = updated
            }

        case .numeric(let curValue, let curMin, let curMax, let curStep):
            switch name {
            case "value":
                let nextValue: Double
                if isRemoval {
                    nextValue = curMin ?? 0
                } else if let parsed = Self.parseFiniteDouble(node.attributeValue(for: "value")) {
                    nextValue = parsed
                } else {
                    return
                }
                let updated: FyreControlState = .numeric(
                    value: nextValue,
                    min: curMin,
                    max: curMax,
                    step: curStep
                )
                if node.controlState != updated {
                    node.controlState = updated
                }

            case "min", "lowerBound":
                let raw = (!isRemoval ? node.attributeValue(for: name) : nil)
                    ?? node.attributeValue(for: "lowerBound")
                    ?? node.attributeValue(for: "min")
                let nextMin = Self.parseFiniteDouble(raw)
                let updated: FyreControlState = .numeric(
                    value: curValue,
                    min: nextMin,
                    max: curMax,
                    step: curStep
                )
                if node.controlState != updated {
                    node.controlState = updated
                }

            case "max", "upperBound":
                let raw = (!isRemoval ? node.attributeValue(for: name) : nil)
                    ?? node.attributeValue(for: "upperBound")
                    ?? node.attributeValue(for: "max")
                let nextMax = Self.parseFiniteDouble(raw)
                let updated: FyreControlState = .numeric(
                    value: curValue,
                    min: curMin,
                    max: nextMax,
                    step: curStep
                )
                if node.controlState != updated {
                    node.controlState = updated
                }

            case "step":
                let nextStep = Self.parseFiniteDouble(node.attributeValue(for: "step"))
                let updated: FyreControlState = .numeric(
                    value: curValue,
                    min: curMin,
                    max: curMax,
                    step: nextStep
                )
                if node.controlState != updated {
                    node.controlState = updated
                }

            default:
                return
            }

        case .selection:
            guard name == "selection" || name == "value" || name == "values" else { return }
            let nextValues: [String]
            if name == "values", let rawValues = node.attributeValue(for: "values") {
                nextValues = Self.parseCommaSeparatedList(rawValues)
            } else if !isRemoval, let raw = node.attributeValue(for: name) {
                if raw.isEmpty {
                    nextValues = []
                } else if node.boolAttribute("multiple") {
                    nextValues = Self.parseCommaSeparatedList(raw)
                } else {
                    nextValues = [raw]
                }
            } else if let rawValues = node.attributeValue(for: "values") {
                nextValues = Self.parseCommaSeparatedList(rawValues)
            } else if let single = node.attributeValue(for: "selection") ?? node.attributeValue(for: "value"),
                      !single.isEmpty
            {
                nextValues = node.boolAttribute("multiple") ? Self.parseCommaSeparatedList(single) : [single]
            } else {
                nextValues = []
            }
            let updated: FyreControlState = .selection(values: nextValues)
            if node.controlState != updated {
                node.controlState = updated
            }

        case .date:
            guard name == "selection" || name == "value" || name == "date" else { return }
            let nextISO = (!isRemoval ? node.attributeValue(for: name) : nil)
                ?? node.attributeValue(for: "selection")
                ?? node.attributeValue(for: "value")
                ?? node.attributeValue(for: "date")
                ?? ""
            let updated: FyreControlState = .date(iso8601: nextISO)
            if node.controlState != updated {
                node.controlState = updated
            }

        case .multiDate:
            guard name == "selection" || name == "value" || name == "values" || name == "dates" else { return }
            let raw = (!isRemoval ? node.attributeValue(for: name) : nil)
                ?? node.attributeValue(for: "selection")
                ?? node.attributeValue(for: "values")
                ?? node.attributeValue(for: "value")
                ?? node.attributeValue(for: "dates")
                ?? ""
            let nextValues = Self.parseStringList(raw)
            let updated: FyreControlState = .multiDate(iso8601Values: nextValues)
            if node.controlState != updated {
                node.controlState = updated
            }

        case .color:
            guard name == "selection" || name == "value" || name == "color" else { return }
            let nextCSS = (!isRemoval ? node.attributeValue(for: name) : nil)
                ?? node.attributeValue(for: "selection")
                ?? node.attributeValue(for: "value")
                ?? node.attributeValue(for: "color")
                ?? ""
            let updated: FyreControlState = .color(cssValue: nextCSS)
            if node.controlState != updated {
                node.controlState = updated
            }
        }
    }

    private static func parseFiniteDouble(_ raw: String?) -> Double? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !trimmed.contains("x"),
              !trimmed.contains("X"),
              let parsed = Double(trimmed),
              parsed.isFinite
        else {
            return nil
        }
        return parsed
    }

    private static func parseCommaSeparatedList(_ raw: String) -> [String] {
        guard !raw.isEmpty else { return [] }
        return raw
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func parseStringList(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String].self, from: data)
        {
            return decoded
        }
        return parseCommaSeparatedList(trimmed)
    }

    // MARK: - Iterative Subtree Registration & Eviction

    private func registerSubtree(_ rootNode: FyreNode) {
        var stack: [FyreNode] = [rootNode]
        while let current = stack.popLast() {
            nodesByID[current.id] = current
            for child in current.children {
                child.parent = current
                stack.append(child)
            }
        }
        syncNodeCount()
    }

    private func detachAndEvictSubtree(_ node: FyreNode) {
        if let parent = node.parent {
            parent.children.removeAll { $0 === node }
            node.parent = nil
        } else if root === node {
            root = nil
        }

        var removedIDs: [FyreNodeID] = []
        collectAndRemoveSubtree(node, removedIDs: &removedIDs)

        if !removedIDs.isEmpty {
            geometry?.removeNodes(removedIDs)
            if let focused = focusedNodeID {
                let removedSet = Set(removedIDs)
                if removedSet.contains(focused) {
                    focusedNodeID = nil
                }
            }
        }
    }

    private func collectAndRemoveSubtree(_ rootNode: FyreNode, removedIDs: inout [FyreNodeID]) {
        var stack: [FyreNode] = [rootNode]
        while let current = stack.popLast() {
            removedIDs.append(current.id)
            if nodesByID[current.id] === current {
                nodesByID.removeValue(forKey: current.id)
            }
            current.parent = nil
            if !current.children.isEmpty {
                let childrenCopy = current.children
                current.children.removeAll(keepingCapacity: false)
                stack.append(contentsOf: childrenCopy)
            }
        }
        syncNodeCount()
    }

    private func syncNodeCount() {
        let currentCount = nodesByID.count
        if nodeCount != currentCount {
            nodeCount = currentCount
        }
    }
}
