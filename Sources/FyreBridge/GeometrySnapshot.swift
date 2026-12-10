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
    private struct NodeEntry: Sendable {
        var frame: FyreRect
        var isRendered: Bool
        var zOrder: Int
        var updateOrder: UInt64
    }

    private struct State: Sendable {
        var nodes: [FyreNodeID: NodeEntry] = [:]
        var renderedTexts: [FyreNodeID: String] = [:]
        var scrolls: [FyreNodeID: FyreScrollMetrics] = [:]
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var nextUpdateOrder: UInt64 = 1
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
            width: frame.width < 0 ? 0 : frame.width,
            height: frame.height < 0 ? 0 : frame.height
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
            let order = state.nextUpdateOrder
            state.nextUpdateOrder = order == UInt64.max ? 1 : order &+ 1
            state.nodes[nodeID] = NodeEntry(
                frame: sanitized,
                isRendered: isRendered,
                zOrder: zOrder,
                updateOrder: order
            )
            if let renderedText {
                state.renderedTexts[nodeID] = renderedText
            } else {
                state.renderedTexts.removeValue(forKey: nodeID)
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
            for update in updates {
                guard let sanitized = Self.sanitizedFrame(update.frame) else {
                    continue
                }
                let order = state.nextUpdateOrder
                state.nextUpdateOrder = order == UInt64.max ? 1 : order &+ 1
                state.nodes[update.nodeID] = NodeEntry(
                    frame: sanitized,
                    isRendered: update.isRendered,
                    zOrder: update.zOrder,
                    updateOrder: order
                )
                if let renderedText = update.renderedText {
                    state.renderedTexts[update.nodeID] = renderedText
                } else {
                    state.renderedTexts.removeValue(forKey: update.nodeID)
                }
            }
        }
    }

    /// Updates scroll metrics for `nodeID`, ignoring payloads containing non-finite values.
    public func updateScroll(_ nodeID: FyreNodeID, metrics: FyreScrollMetrics) {
        guard metrics.offsetX.isFinite,
              metrics.offsetY.isFinite,
              metrics.contentWidth.isFinite,
              metrics.contentHeight.isFinite,
              metrics.viewportWidth.isFinite,
              metrics.viewportHeight.isFinite else {
            return
        }
        state.withLock { state in
            state.scrolls[nodeID] = metrics
        }
    }

    /// Removes geometry, rendered text, and scroll metrics for a single node.
    public func removeNode(_ nodeID: FyreNodeID) {
        state.withLock { state in
            state.nodes.removeValue(forKey: nodeID)
            state.renderedTexts.removeValue(forKey: nodeID)
            state.scrolls.removeValue(forKey: nodeID)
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
                    state.nodes.removeValue(forKey: id)
                    state.renderedTexts.removeValue(forKey: id)
                    state.scrolls.removeValue(forKey: id)
                }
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
                state.nodes.removeValue(forKey: id)
                state.renderedTexts.removeValue(forKey: id)
                state.scrolls.removeValue(forKey: id)
            }
        }
    }

    /// Updates the current viewport dimensions and display metrics, ignoring non-finite values.
    public func updateViewport(_ viewport: FyreViewportMetrics) {
        guard viewport.width.isFinite,
              viewport.height.isFinite,
              viewport.scaleFactor.isFinite,
              viewport.refreshRateHz.isFinite else {
            return
        }
        state.withLock { state in
            state.viewport = viewport
        }
    }

    /// Clears all tracked node geometries, rendered texts, and scroll metrics while preserving the current viewport.
    public func reset() {
        state.withLock { state in
            state.nodes.removeAll(keepingCapacity: false)
            state.renderedTexts.removeAll(keepingCapacity: false)
            state.scrolls.removeAll(keepingCapacity: false)
            state.nextUpdateOrder = 1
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
            var bestID: FyreNodeID?
            var bestZOrder: Int = Int.min
            var bestOrder: UInt64 = 0

            for (id, entry) in state.nodes {
                guard entry.isRendered,
                      entry.frame.contains(x: x, y: y) else {
                    continue
                }

                let zOrder = entry.zOrder
                if bestID == nil
                    || zOrder > bestZOrder
                    || (zOrder == bestZOrder && entry.updateOrder > bestOrder)
                {
                    bestID = id
                    bestZOrder = zOrder
                    bestOrder = entry.updateOrder
                }
            }

            return bestID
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
