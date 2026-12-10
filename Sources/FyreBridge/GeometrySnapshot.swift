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
        var geometry: FyreNodeGeometry
        var updateOrder: UInt64
    }

    private struct State: Sendable {
        var nodes: [FyreNodeID: NodeEntry] = [:]
        var scrolls: [FyreNodeID: FyreScrollMetrics] = [:]
        var viewport: FyreViewportMetrics = FyreViewportMetrics()
        var nextUpdateOrder: UInt64 = 1
    }

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    /// Updates or inserts layout geometry for `nodeID`, preserving any existing scroll metrics.
    public func updateNode(
        _ nodeID: FyreNodeID,
        frame: FyreRect,
        isRendered: Bool,
        zOrder: Int = 0,
        renderedText: String? = nil
    ) {
        state.withLock { state in
            let order = state.nextUpdateOrder
            state.nextUpdateOrder &+= 1
            let existingScroll = state.scrolls[nodeID]
            let geometry = FyreNodeGeometry(
                frame: frame,
                isRendered: isRendered,
                zOrder: zOrder,
                scroll: existingScroll,
                renderedText: renderedText
            )
            state.nodes[nodeID] = NodeEntry(geometry: geometry, updateOrder: order)
        }
    }

    /// Updates scroll metrics for `nodeID`.
    public func updateScroll(_ nodeID: FyreNodeID, metrics: FyreScrollMetrics) {
        state.withLock { state in
            state.scrolls[nodeID] = metrics
            if var entry = state.nodes[nodeID] {
                entry.geometry.scroll = metrics
                state.nodes[nodeID] = entry
            }
        }
    }

    /// Removes geometry and scroll metrics for a single node.
    public func removeNode(_ nodeID: FyreNodeID) {
        state.withLock { state in
            state.nodes.removeValue(forKey: nodeID)
            state.scrolls.removeValue(forKey: nodeID)
        }
    }

    /// Removes geometry and scroll metrics for a sequence of node IDs in a single lock acquisition.
    public func removeNodes<S: Sequence>(_ ids: S) where S.Element == FyreNodeID {
        state.withLock { state in
            for id in ids {
                state.nodes.removeValue(forKey: id)
                state.scrolls.removeValue(forKey: id)
            }
        }
    }

    /// Updates the current viewport dimensions and display metrics.
    public func updateViewport(_ viewport: FyreViewportMetrics) {
        state.withLock { state in
            state.viewport = viewport
        }
    }

    /// Clears all tracked node geometries and scroll metrics while preserving the current viewport.
    public func reset() {
        state.withLock { state in
            state.nodes.removeAll(keepingCapacity: false)
            state.scrolls.removeAll(keepingCapacity: false)
            state.nextUpdateOrder = 1
        }
    }

    /// Returns the stored layout rectangle for `nodeID`, or `nil` if not tracked.
    public func layoutBox(for nodeID: FyreNodeID) -> FyreRect? {
        state.withLock { state in
            state.nodes[nodeID]?.geometry.frame
        }
    }

    /// Returns client rectangles for `nodeID`, or an empty array when the node is unknown or not rendered.
    public func clientRects(for nodeID: FyreNodeID) -> [FyreRect] {
        state.withLock { state in
            guard let entry = state.nodes[nodeID], entry.geometry.isRendered else {
                return []
            }
            return [entry.geometry.frame]
        }
    }

    /// Returns whether `nodeID` is currently marked as rendered.
    public func isRendered(_ nodeID: FyreNodeID) -> Bool {
        state.withLock { state in
            state.nodes[nodeID]?.geometry.isRendered ?? false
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
            state.nodes[nodeID]?.geometry.renderedText
        }
    }

    /// Performs synchronous point hit-testing across all rendered nodes.
    ///
    /// Returns the node with the highest `zOrder` whose frame contains `(x, y)`, breaking ties
    /// in favor of the most recently updated node.
    public func hitTest(x: Double, y: Double) -> FyreNodeID? {
        state.withLock { state in
            var bestID: FyreNodeID?
            var bestZOrder: Int = Int.min
            var bestOrder: UInt64 = 0

            for (id, entry) in state.nodes {
                guard entry.geometry.isRendered,
                      entry.geometry.frame.contains(x: x, y: y) else {
                    continue
                }

                let zOrder = entry.geometry.zOrder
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
