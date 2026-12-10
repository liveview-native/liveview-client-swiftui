import Foundation
import Testing
@testable import FyreBridge

@Suite("GeometrySnapshot Tests")
struct GeometrySnapshotTests {
    @Test("CRUD lifecycle for node layout, visibility, clientRects, and renderedText")
    func nodeCRUDLifecycle() {
        let snapshot = GeometrySnapshot()
        #expect(snapshot.trackedNodeCount == 0)
        #expect(snapshot.layoutBox(for: 1) == nil)
        #expect(snapshot.clientRects(for: 1).isEmpty)
        #expect(snapshot.isRendered(1) == false)
        #expect(snapshot.renderedText(for: 1) == nil)

        let box = FyreRect(x: 10, y: 20, width: 120, height: 44)
        snapshot.updateNode(1, frame: box, isRendered: true, zOrder: 1, renderedText: "Submit")

        #expect(snapshot.trackedNodeCount == 1)
        #expect(snapshot.layoutBox(for: 1) == box)
        #expect(snapshot.clientRects(for: 1) == [box])
        #expect(snapshot.isRendered(1) == true)
        #expect(snapshot.renderedText(for: 1) == "Submit")

        // Updating to not rendered hides from clientRects and isRendered.
        let hiddenBox = FyreRect(x: 10, y: 20, width: 0, height: 0)
        snapshot.updateNode(1, frame: hiddenBox, isRendered: false, zOrder: 0, renderedText: nil)
        #expect(snapshot.trackedNodeCount == 1)
        #expect(snapshot.layoutBox(for: 1) == hiddenBox)
        #expect(snapshot.clientRects(for: 1).isEmpty)
        #expect(snapshot.isRendered(1) == false)
        #expect(snapshot.renderedText(for: 1) == nil)

        // Removing the node clears all metrics.
        snapshot.removeNode(1)
        #expect(snapshot.trackedNodeCount == 0)
        #expect(snapshot.layoutBox(for: 1) == nil)
        #expect(snapshot.clientRects(for: 1).isEmpty)
        #expect(snapshot.isRendered(1) == false)
    }

    @Test("FyreRect contains uses half-open bounds and excludes empty rects")
    func rectContainsBoundaries() {
        let rect = FyreRect(x: 10, y: 20, width: 100, height: 50)
        #expect(rect.contains(x: 10, y: 20) == true)
        #expect(rect.contains(x: 50, y: 40) == true)
        #expect(rect.contains(x: 109.999, y: 69.999) == true)
        #expect(rect.contains(x: 110, y: 40) == false)
        #expect(rect.contains(x: 50, y: 70) == false)
        #expect(rect.contains(x: 9.999, y: 20) == false)
        #expect(FyreRect.zero.contains(x: 0, y: 0) == false)
        #expect(FyreRect(x: 0, y: 0, width: -10, height: 10).contains(x: -5, y: 5) == false)
    }

    @Test("hitTest prioritizes highest zOrder, breaks ties by most-recently-updated, and skips unrendered nodes")
    func hitTestZOrderAndTieBreaking() {
        let snapshot = GeometrySnapshot()
        let shared = FyreRect(x: 0, y: 0, width: 200, height: 200)

        // Same zOrder: later update wins.
        snapshot.updateNode(10, frame: shared, isRendered: true, zOrder: 0)
        snapshot.updateNode(20, frame: shared, isRendered: true, zOrder: 0)
        #expect(snapshot.hitTest(x: 50, y: 50) == 20)

        // Re-updating node 10 at the same zOrder makes node 10 win the tie.
        snapshot.updateNode(10, frame: shared, isRendered: true, zOrder: 0)
        #expect(snapshot.hitTest(x: 50, y: 50) == 10)

        // Higher zOrder wins regardless of earlier update order.
        snapshot.updateNode(30, frame: FyreRect(x: 20, y: 20, width: 100, height: 100), isRendered: true, zOrder: 5)
        snapshot.updateNode(40, frame: shared, isRendered: true, zOrder: 2)
        #expect(snapshot.hitTest(x: 50, y: 50) == 30)
        // Outside node 30, node 40 (zOrder 2) wins over nodes 10 and 20 (zOrder 0).
        #expect(snapshot.hitTest(x: 150, y: 150) == 40)

        // Higher zOrder but not rendered must be ignored.
        snapshot.updateNode(50, frame: shared, isRendered: false, zOrder: 99)
        #expect(snapshot.hitTest(x: 50, y: 50) == 30)

        // Point outside all frames returns nil.
        #expect(snapshot.hitTest(x: 250, y: 250) == nil)
    }

    @Test("Scroll metrics persist across node layout updates and clear on removal or reset")
    func scrollMetricsLifecycle() {
        let snapshot = GeometrySnapshot()
        let metrics = FyreScrollMetrics(
            offsetX: 0,
            offsetY: 140,
            contentWidth: 390,
            contentHeight: 2400,
            viewportWidth: 390,
            viewportHeight: 844
        )

        // Scroll can arrive before or after updateNode.
        snapshot.updateScroll(7, metrics: metrics)
        #expect(snapshot.scrollPosition(for: 7) == metrics)
        #expect(snapshot.layoutBox(for: 7) == nil)

        snapshot.updateNode(7, frame: FyreRect(x: 0, y: 0, width: 390, height: 844), isRendered: true)
        #expect(snapshot.scrollPosition(for: 7) == metrics)

        snapshot.removeNode(7)
        #expect(snapshot.scrollPosition(for: 7) == nil)
    }

    @Test("removeNodes batch-removes nodes and reset clears all nodes while preserving viewport")
    func batchRemoveAndReset() {
        let snapshot = GeometrySnapshot()
        let vp = FyreViewportMetrics(width: 430, height: 932, scaleFactor: 3, refreshRateHz: 120)
        snapshot.updateViewport(vp)

        for id: FyreNodeID in 1...5 {
            snapshot.updateNode(id, frame: FyreRect(x: Double(id * 10), y: 0, width: 10, height: 10), isRendered: true)
            snapshot.updateScroll(id, metrics: FyreScrollMetrics(offsetY: Double(id)))
        }
        #expect(snapshot.trackedNodeCount == 5)

        snapshot.removeNodes([2, 4])
        #expect(snapshot.trackedNodeCount == 3)
        #expect(snapshot.layoutBox(for: 2) == nil)
        #expect(snapshot.scrollPosition(for: 2) == nil)
        #expect(snapshot.layoutBox(for: 4) == nil)
        #expect(snapshot.layoutBox(for: 3) != nil)

        snapshot.reset()
        #expect(snapshot.trackedNodeCount == 0)
        #expect(snapshot.layoutBox(for: 1) == nil)
        #expect(snapshot.scrollPosition(for: 1) == nil)
        #expect(snapshot.hitTest(x: 15, y: 5) == nil)
        #expect(snapshot.viewport() == vp)
    }

    @Test("Concurrent multi-threaded writer and reader stress test")
    func concurrentWriterReaderStress() async {
        let snapshot = GeometrySnapshot()
        let iterations = 1_500

        await withTaskGroup(of: Void.self) { group in
            // Concurrent layout writers
            for writerIndex in 0..<4 {
                group.addTask {
                    for step in 0..<iterations {
                        let nodeID = FyreNodeID((writerIndex * 16) + (step % 16) + 1)
                        let rect = FyreRect(
                            x: Double(step % 100),
                            y: Double(writerIndex * 20),
                            width: 50,
                            height: 50
                        )
                        snapshot.updateNode(
                            nodeID,
                            frame: rect,
                            isRendered: (step % 5) != 0,
                            zOrder: step % 4,
                            renderedText: "Node-\(nodeID)-\(step)"
                        )
                        if step % 3 == 0 {
                            snapshot.updateScroll(
                                nodeID,
                                metrics: FyreScrollMetrics(offsetY: Double(step), contentHeight: 2000, viewportHeight: 500)
                            )
                        }
                        if step % 17 == 0 {
                            snapshot.removeNode(nodeID)
                        }
                    }
                }
            }

            // Concurrent viewport updater
            group.addTask {
                for step in 0..<iterations {
                    snapshot.updateViewport(
                        FyreViewportMetrics(
                            width: 390 + Double(step % 50),
                            height: 844,
                            scaleFactor: 3,
                            refreshRateHz: 120
                        )
                    )
                }
            }

            // Concurrent synchronous readers (simulating browser thread)
            for readerIndex in 0..<4 {
                group.addTask {
                    for step in 0..<iterations {
                        let nodeID = FyreNodeID((step % 64) + 1)
                        _ = snapshot.layoutBox(for: nodeID)
                        _ = snapshot.clientRects(for: nodeID)
                        _ = snapshot.isRendered(nodeID)
                        _ = snapshot.scrollPosition(for: nodeID)
                        _ = snapshot.renderedText(for: nodeID)
                        _ = snapshot.hitTest(x: Double((step + readerIndex * 13) % 120), y: Double((readerIndex * 20) + 10))
                        let vp = snapshot.viewport()
                        #expect(vp.scaleFactor >= 1)
                        #expect(snapshot.trackedNodeCount >= 0)
                    }
                }
            }
        }

        // Verify snapshot remains consistent and writable after stress completes.
        snapshot.reset()
        #expect(snapshot.trackedNodeCount == 0)
        snapshot.updateNode(999, frame: FyreRect(x: 0, y: 0, width: 10, height: 10), isRendered: true)
        #expect(snapshot.hitTest(x: 5, y: 5) == 999)
    }

    @Test("FyreRect.contains rejects NaN, Infinity, and large-offset overflow")
    func rectContainsNonFiniteAndOverflow() {
        let valid = FyreRect(x: 10, y: 20, width: 100, height: 50)
        #expect(valid.contains(x: .nan, y: 30) == false)
        #expect(valid.contains(x: 30, y: .nan) == false)
        #expect(valid.contains(x: .infinity, y: 30) == false)
        #expect(valid.contains(x: -.infinity, y: 30) == false)
        #expect(valid.contains(x: 30, y: .infinity) == false)

        #expect(FyreRect(x: .nan, y: 0, width: 10, height: 10).contains(x: 5, y: 5) == false)
        #expect(FyreRect(x: 0, y: .infinity, width: 10, height: 10).contains(x: 5, y: 5) == false)
        #expect(FyreRect(x: 0, y: 0, width: .infinity, height: 10).contains(x: 5, y: 5) == false)
        #expect(FyreRect(x: 0, y: 0, width: 10, height: .nan).contains(x: 5, y: 5) == false)

        // Large coordinates where naive `x + width` would overflow to +infinity.
        let huge = FyreRect(x: 1e308, y: 1e308, width: 1e308, height: 1e308)
        #expect(huge.contains(x: 1.5e308, y: 1.5e308) == true)
        #expect(huge.contains(x: 0.5e308, y: 1.5e308) == false)

        let negativeHuge = FyreRect(x: -1e308, y: 0, width: 1e308, height: 10)
        #expect(negativeHuge.contains(x: 1e308, y: 5) == false)
        #expect(negativeHuge.contains(x: -0.5e308, y: 5) == true)
    }

    @Test("GeometrySnapshot rejects non-finite frames, scroll, viewport, and clamps negative dimensions")
    func nonFiniteRejectionAndNegativeClamping() {
        let snapshot = GeometrySnapshot()
        let validFrame = FyreRect(x: 10, y: 20, width: 100, height: 50)
        snapshot.updateNode(1, frame: validFrame, isRendered: true, zOrder: 1, renderedText: "OK")

        // Non-finite frames must be rejected without clobbering existing valid entries.
        let invalidFrames: [FyreRect] = [
            FyreRect(x: .nan, y: 0, width: 10, height: 10),
            FyreRect(x: 0, y: .infinity, width: 10, height: 10),
            FyreRect(x: 0, y: 0, width: -.infinity, height: 10),
            FyreRect(x: 0, y: 0, width: 10, height: .nan),
        ]
        for badFrame in invalidFrames {
            snapshot.updateNode(1, frame: badFrame, isRendered: false, zOrder: 99, renderedText: "Bad")
            snapshot.updateNode(2, frame: badFrame, isRendered: true)
        }
        #expect(snapshot.trackedNodeCount == 1)
        #expect(snapshot.layoutBox(for: 1) == validFrame)
        #expect(snapshot.isRendered(1) == true)
        #expect(snapshot.renderedText(for: 1) == "OK")
        #expect(snapshot.layoutBox(for: 2) == nil)

        // Negative width/height are clamped to 0.
        snapshot.updateNode(3, frame: FyreRect(x: 5, y: 6, width: -20, height: -30), isRendered: true)
        #expect(snapshot.layoutBox(for: 3) == FyreRect(x: 5, y: 6, width: 0, height: 0))
        #expect(snapshot.hitTest(x: 5, y: 6) == nil)

        // Non-finite hitTest coordinates return nil cleanly.
        #expect(snapshot.hitTest(x: .nan, y: 30) == nil)
        #expect(snapshot.hitTest(x: 30, y: .infinity) == nil)

        // Scroll metrics reject non-finite fields while preserving valid (including negative bounce offset).
        let validScroll = FyreScrollMetrics(
            offsetX: -12,
            offsetY: -24,
            contentWidth: 400,
            contentHeight: 1200,
            viewportWidth: 400,
            viewportHeight: 800
        )
        snapshot.updateScroll(1, metrics: validScroll)
        #expect(snapshot.scrollPosition(for: 1) == validScroll)

        snapshot.updateScroll(1, metrics: FyreScrollMetrics(offsetX: .nan))
        snapshot.updateScroll(1, metrics: FyreScrollMetrics(offsetY: .infinity))
        snapshot.updateScroll(1, metrics: FyreScrollMetrics(contentWidth: -.infinity))
        snapshot.updateScroll(1, metrics: FyreScrollMetrics(contentHeight: .nan))
        snapshot.updateScroll(1, metrics: FyreScrollMetrics(viewportWidth: .infinity))
        snapshot.updateScroll(1, metrics: FyreScrollMetrics(viewportHeight: .nan))
        #expect(snapshot.scrollPosition(for: 1) == validScroll)

        // Viewport rejects non-finite fields while preserving valid viewport.
        let validVP = FyreViewportMetrics(width: 390, height: 844, scaleFactor: 3, refreshRateHz: 120)
        snapshot.updateViewport(validVP)
        snapshot.updateViewport(FyreViewportMetrics(width: .nan, height: 844, scaleFactor: 3, refreshRateHz: 120))
        snapshot.updateViewport(FyreViewportMetrics(width: 390, height: .infinity, scaleFactor: 3, refreshRateHz: 120))
        snapshot.updateViewport(FyreViewportMetrics(width: 390, height: 844, scaleFactor: -.infinity, refreshRateHz: 120))
        snapshot.updateViewport(FyreViewportMetrics(width: 390, height: 844, scaleFactor: 3, refreshRateHz: .nan))
        #expect(snapshot.viewport() == validVP)
    }

    @Test("Batch updateNodes applies entries atomically, clamps negatives, and skips non-finite frames")
    func batchUpdateNodes() {
        let snapshot = GeometrySnapshot()
        snapshot.updateNode(1, frame: FyreRect(x: 0, y: 0, width: 10, height: 10), isRendered: true, renderedText: "Old")

        snapshot.updateNodes([
            (nodeID: 1, frame: FyreRect(x: 0, y: 0, width: 100, height: 100), isRendered: true, zOrder: 1, renderedText: nil),
            (nodeID: 2, frame: FyreRect(x: 0, y: 0, width: 100, height: 100), isRendered: true, zOrder: 1, renderedText: "Top"),
            (nodeID: 3, frame: FyreRect(x: 10, y: 10, width: -5, height: 20), isRendered: true, zOrder: 5, renderedText: "Clamped"),
            (nodeID: 4, frame: FyreRect(x: .nan, y: 0, width: 50, height: 50), isRendered: true, zOrder: 10, renderedText: "Skipped"),
        ])

        #expect(snapshot.trackedNodeCount == 3)
        #expect(snapshot.renderedText(for: 1) == nil)
        #expect(snapshot.renderedText(for: 2) == "Top")
        #expect(snapshot.layoutBox(for: 3) == FyreRect(x: 10, y: 10, width: 0, height: 20))
        #expect(snapshot.layoutBox(for: 4) == nil)
        // Node 2 was updated after Node 1 at same zOrder -> Node 2 wins tie-break.
        #expect(snapshot.hitTest(x: 50, y: 50) == 2)
    }

    @Test("removeNodes materializes lazy re-entrant sequences outside lock without deadlocking")
    func removeNodesLazyReentrantSequence() {
        let snapshot = GeometrySnapshot()
        for id: FyreNodeID in 1...10 {
            snapshot.updateNode(
                id,
                frame: FyreRect(x: Double(id * 10), y: 0, width: 10, height: 10),
                isRendered: id % 2 == 1,
                renderedText: "Node \(id)"
            )
            snapshot.updateScroll(id, metrics: FyreScrollMetrics(offsetY: Double(id)))
        }

        // Lazy sequence that synchronously calls back into `snapshot.isRendered(_:)` during iteration.
        let lazyRenderedIDs = (FyreNodeID(1)...FyreNodeID(10)).lazy.filter { id in
            snapshot.isRendered(id) && snapshot.layoutBox(for: id) != nil
        }
        snapshot.removeNodes(lazyRenderedIDs)

        #expect(snapshot.trackedNodeCount == 5)
        for id: FyreNodeID in 1...10 {
            if id % 2 == 1 {
                #expect(snapshot.layoutBox(for: id) == nil)
                #expect(snapshot.renderedText(for: id) == nil)
                #expect(snapshot.scrollPosition(for: id) == nil)
            } else {
                #expect(snapshot.layoutBox(for: id) != nil)
                #expect(snapshot.renderedText(for: id) == "Node \(id)")
                #expect(snapshot.scrollPosition(for: id) != nil)
            }
        }
    }
}
