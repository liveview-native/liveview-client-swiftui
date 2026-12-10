import Foundation
import Synchronization

/// Snapshot of layout, visibility, scroll, and text metrics for a single rendered node.
public struct FyreNodeGeometry: Sendable, Equatable {
    public var frame: FyreRect
    public var isRendered: Bool
    public var zOrder: Int
    public var scroll: FyreScrollMetrics?
    public var renderedText: String?

    public init(
        frame: FyreRect,
        isRendered: Bool,
        zOrder: Int = 0,
        scroll: FyreScrollMetrics? = nil,
        renderedText: String? = nil
    ) {
        self.frame = frame
        self.isRendered = isRendered
        self.zOrder = zOrder
        self.scroll = scroll
        self.renderedText = renderedText
    }
}

/// Lock-protected, actor-agnostic snapshot of rendered node geometry and viewport metrics.
///
/// Designed with `Synchronization.Mutex` and zero `@MainActor` isolation so engine threads
/// (such as a browser layout/JS thread) can read layout boxes and perform hit-testing
/// synchronously without hopping to the main actor or risking deadlock.
public final class GeometrySnapshot: Sendable {
    /// 128-bit monotonic update order `(epoch, sequence)` that provides a total strict weak
    /// ordering for tie-breaking and sorting without inverting on `UInt64.max` wraparound.
    private struct UpdateOrder: Sendable, Comparable {
        var epoch: UInt64
        var sequence: UInt64

        static let initial = UpdateOrder(epoch: 0, sequence: 1)

        static func < (lhs: UpdateOrder, rhs: UpdateOrder) -> Bool {
            lhs.epoch < rhs.epoch || (lhs.epoch == rhs.epoch && lhs.sequence < rhs.sequence)
        }

        mutating func allocateNext() -> UpdateOrder {
            let current = self
            if sequence == UInt64.max {
                sequence = 1
                epoch &+= 1
            } else {
                sequence &+= 1
            }
            return current
        }
    }

    private struct NodeEntry: Sendable {
        var frame: FyreRect
        var isRendered: Bool
        var zOrder: Int
        var updateOrder: UpdateOrder
    }

    private struct HitTarget: Sendable {
        let id: FyreNodeID
        let frame: FyreRect
        let zOrder: Int
        let updateOrder: UpdateOrder
    }

    private struct State: Sendable {
        var nodes: [FyreNodeID: NodeEntry] = [:]
        var renderedTexts: [FyreNodeID: String] = [:]
        var scrolls: [FyreNodeID: FyreScrollMetrics] = [:]
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var nextUpdateOrder: UpdateOrder = .initial
        var hitTargets: [HitTarget] = []
        var hitTargetsDirty: Bool = false

        mutating func compactStorageIfNeeded() {
            Self.compactDictionaryIfNeeded(&nodes)
            Self.compactDictionaryIfNeeded(&renderedTexts)
            Self.compactDictionaryIfNeeded(&scrolls)
            if nodes.isEmpty {
                hitTargets.removeAll(keepingCapacity: false)
                hitTargetsDirty = false
            } else if hitTargets.capacity > max(64, nodes.count * 4) {
                hitTargets.removeAll(keepingCapacity: false)
                hitTargetsDirty = true
            }
        }

        mutating func rebuildHitTargetsIfNeeded() {
            guard hitTargetsDirty else {
                return
            }
            hitTargets.removeAll(keepingCapacity: hitTargets.capacity <= max(64, nodes.count * 4))
            hitTargets.reserveCapacity(nodes.count)
            for (id, entry) in nodes {
                guard entry.isRendered, entry.frame.width > 0, entry.frame.height > 0 else {
                    continue
                }
                hitTargets.append(
                    HitTarget(
                        id: id,
                        frame: entry.frame,
                        zOrder: entry.zOrder,
                        updateOrder: entry.updateOrder
                    )
                )
            }
            if hitTargets.isEmpty {
                hitTargets.removeAll(keepingCapacity: false)
            } else {
                hitTargets.sort { lhs, rhs in
                    if lhs.zOrder != rhs.zOrder {
                        return lhs.zOrder > rhs.zOrder
                    }
                    return lhs.updateOrder > rhs.updateOrder
                }
            }
            hitTargetsDirty = false
        }

        private static func compactDictionaryIfNeeded<Value>(_ dict: inout [FyreNodeID: Value]) {
            if dict.isEmpty {
                if dict.capacity > 0 {
                    dict.removeAll(keepingCapacity: false)
                }
                return
            }
            guard dict.capacity > max(64, dict.count * 4) else {
                return
            }
            var compacted: [FyreNodeID: Value] = [:]
            compacted.reserveCapacity(dict.count)
            for (key, value) in dict {
                compacted[key] = value
            }
            dict = compacted
        }
    }

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    private static func sanitizedFrame(_ frame: FyreRect) -> FyreRect? {
        guard frame.x.isFinite, frame.y.isFinite, frame.width.isFinite, frame.height.isFinite else {
            return nil
        }
        return FyreRect(
            x: frame.x,
            y: frame.y,
            width: frame.width <= 0 ? 0 : frame.width,
            height: frame.height <= 0 ? 0 : frame.height
        )
    }

    /// Updates or inserts layout geometry for `nodeID`, preserving any existing scroll metrics.
    ///
    /// Frames with non-finite coordinates or extents (`NaN`, `±Infinity`) are rejected.
    /// Negative `width` or `height` values are clamped to `0`.
    public func updateNode(
        _ nodeID: FyreNodeID,
        frame: FyreRect,
        isRendered: Bool,
        zOrder: Int = 0,
        renderedText: String? = nil
    ) {
        guard let sanitized = Self.sanitizedFrame(frame) else {
            return
        }
        state.withLock { state in
            let wasRendered = state.nodes[nodeID]?.isRendered ?? false
            let order = state.nextUpdateOrder.allocateNext()
            state.nodes[nodeID] = NodeEntry(
                frame: sanitized,
                isRendered: isRendered,
                zOrder: zOrder,
                updateOrder: order
            )
            if isRendered || wasRendered {
                state.hitTargetsDirty = true
            }
            if let renderedText {
                state.renderedTexts[nodeID] = renderedText
            } else if state.renderedTexts.removeValue(forKey: nodeID) != nil {
                state.compactStorageIfNeeded()
            }
        }
    }

    /// Batch-updates layout geometry for multiple nodes in a single lock acquisition.
    ///
    /// Entries with non-finite frames are skipped; negative `width` or `height` values are clamped to `0`.
    public func updateNodes(
        _ updates: [(nodeID: FyreNodeID, frame: FyreRect, isRendered: Bool, zOrder: Int, renderedText: String?)]
    ) {
        guard !updates.isEmpty else {
            return
        }
        state.withLock { state in
            var removedAnyText = false
            for update in updates {
                guard let sanitized = Self.sanitizedFrame(update.frame) else {
                    continue
                }
                let wasRendered = state.nodes[update.nodeID]?.isRendered ?? false
                let order = state.nextUpdateOrder.allocateNext()
                state.nodes[update.nodeID] = NodeEntry(
                    frame: sanitized,
                    isRendered: update.isRendered,
                    zOrder: update.zOrder,
                    updateOrder: order
                )
                if update.isRendered || wasRendered {
                    state.hitTargetsDirty = true
                }
                if let renderedText = update.renderedText {
                    state.renderedTexts[update.nodeID] = renderedText
                } else if state.renderedTexts.removeValue(forKey: update.nodeID) != nil {
                    removedAnyText = true
                }
            }
            if removedAnyText {
                state.compactStorageIfNeeded()
            }
        }
    }

    /// Updates scroll metrics for `nodeID`, ignoring payloads containing non-finite values.
    ///
    /// Negative `contentWidth`, `contentHeight`, `viewportWidth`, and `viewportHeight` extents
    /// are clamped to `0`, while negative `offsetX`/`offsetY` values are preserved for overscroll bounce.
    public func updateScroll(_ nodeID: FyreNodeID, metrics: FyreScrollMetrics) {
        guard metrics.offsetX.isFinite,
              metrics.offsetY.isFinite,
              metrics.contentWidth.isFinite,
              metrics.contentHeight.isFinite,
              metrics.viewportWidth.isFinite,
              metrics.viewportHeight.isFinite else {
            return
        }
        let sanitized = FyreScrollMetrics(
            offsetX: metrics.offsetX,
            offsetY: metrics.offsetY,
            contentWidth: metrics.contentWidth <= 0 ? 0 : metrics.contentWidth,
            contentHeight: metrics.contentHeight <= 0 ? 0 : metrics.contentHeight,
            viewportWidth: metrics.viewportWidth <= 0 ? 0 : metrics.viewportWidth,
            viewportHeight: metrics.viewportHeight <= 0 ? 0 : metrics.viewportHeight
        )
        state.withLock { state in
            state.scrolls[nodeID] = sanitized
        }
    }

    /// Removes geometry, rendered text, and scroll metrics for a single node.
    public func removeNode(_ nodeID: FyreNodeID) {
        state.withLock { state in
            if let removed = state.nodes.removeValue(forKey: nodeID), removed.isRendered {
                state.hitTargetsDirty = true
            }
            state.renderedTexts.removeValue(forKey: nodeID)
            state.scrolls.removeValue(forKey: nodeID)
            state.compactStorageIfNeeded()
        }
    }

    /// Removes geometry, rendered text, and scroll metrics for a sequence of node IDs in a single lock acquisition.
    ///
    /// Non-contiguous sequences are materialized before acquiring the lock so lazy or custom sequences
    /// that inspect this snapshot during iteration cannot deadlock re-entrantly.
    public func removeNodes<S: Sequence>(_ ids: S) where S.Element == FyreNodeID {
        let handledContiguously: Bool? = ids.withContiguousStorageIfAvailable { buffer in
            guard !buffer.isEmpty else {
                return true
            }
            state.withLock { state in
                for id in buffer {
                    if let removed = state.nodes.removeValue(forKey: id), removed.isRendered {
                        state.hitTargetsDirty = true
                    }
                    state.renderedTexts.removeValue(forKey: id)
                    state.scrolls.removeValue(forKey: id)
                }
                state.compactStorageIfNeeded()
            }
            return true
        }
        if handledContiguously != nil {
            return
        }

        let materialized = Array(ids)
        guard !materialized.isEmpty else {
            return
        }
        state.withLock { state in
            for id in materialized {
                if let removed = state.nodes.removeValue(forKey: id), removed.isRendered {
                    state.hitTargetsDirty = true
                }
                state.renderedTexts.removeValue(forKey: id)
                state.scrolls.removeValue(forKey: id)
            }
            state.compactStorageIfNeeded()
        }
    }

    /// Updates the current viewport dimensions and display metrics.
    ///
    /// Rejects non-finite metrics as well as non-positive `scaleFactor` or `refreshRateHz`.
    /// Negative `width` or `height` values are clamped to `0`.
    public func updateViewport(_ viewport: FyreViewportMetrics) {
        guard viewport.width.isFinite,
              viewport.height.isFinite,
              viewport.scaleFactor.isFinite,
              viewport.refreshRateHz.isFinite,
              viewport.scaleFactor > 0,
              viewport.refreshRateHz > 0 else {
            return
        }
        let sanitized = FyreViewportMetrics(
            width: viewport.width <= 0 ? 0 : viewport.width,
            height: viewport.height <= 0 ? 0 : viewport.height,
            scaleFactor: viewport.scaleFactor,
            refreshRateHz: viewport.refreshRateHz
        )
        state.withLock { state in
            state.viewport = sanitized
        }
    }

    /// Clears all tracked node geometries, rendered texts, and scroll metrics while preserving the current viewport.
    public func reset() {
        state.withLock { state in
            state.nodes.removeAll(keepingCapacity: false)
            state.renderedTexts.removeAll(keepingCapacity: false)
            state.scrolls.removeAll(keepingCapacity: false)
            state.hitTargets.removeAll(keepingCapacity: false)
            state.hitTargetsDirty = false
            state.nextUpdateOrder = .initial
        }
    }

    /// Returns the stored layout rectangle for `nodeID`, or `nil` if not tracked.
    public func layoutBox(for nodeID: FyreNodeID) -> FyreRect? {
        state.withLock { state in
            state.nodes[nodeID]?.frame
        }
    }

    /// Returns client rectangles for `nodeID`, or an empty array when the node is unknown or not rendered.
    public func clientRects(for nodeID: FyreNodeID) -> [FyreRect] {
        state.withLock { state in
            guard let entry = state.nodes[nodeID], entry.isRendered else {
                return []
            }
            return [entry.frame]
        }
    }

    /// Returns whether `nodeID` is currently marked as rendered.
    public func isRendered(_ nodeID: FyreNodeID) -> Bool {
        state.withLock { state in
            state.nodes[nodeID]?.isRendered ?? false
        }
    }

    /// Returns the most recently reported scroll metrics for `nodeID`, if any.
    public func scrollPosition(for nodeID: FyreNodeID) -> FyreScrollMetrics? {
        state.withLock { state in
            state.scrolls[nodeID]
        }
    }

    /// Returns the most recently reported rendered text for `nodeID`, if any.
    public func renderedText(for nodeID: FyreNodeID) -> String? {
        state.withLock { state in
            state.renderedTexts[nodeID]
        }
    }

    /// Performs synchronous point hit-testing across all rendered nodes.
    ///
    /// Returns the node with the highest `zOrder` whose frame contains `(x, y)`, breaking ties
    /// in favor of the most recently updated node.
    public func hitTest(x: Double, y: Double) -> FyreNodeID? {
        guard x.isFinite, y.isFinite else {
            return nil
        }
        return state.withLock { state in
            state.rebuildHitTargetsIfNeeded()
            for target in state.hitTargets {
                if target.frame.contains(x: x, y: y) {
                    return target.id
                }
            }
            return nil
        }
    }

    /// Returns the current viewport metrics.
    public func viewport() -> FyreViewportMetrics {
        state.withLock { state in
            state.viewport
        }
    }

    /// Number of nodes currently tracked with layout geometry.
    public var trackedNodeCount: Int {
        state.withLock { state in
            state.nodes.count
        }
    }
}
