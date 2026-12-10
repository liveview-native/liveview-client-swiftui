import Foundation
import Observation
import Synchronization
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

private final class NavigationObservationSpy: Sendable {
    private struct State: Sendable {
        var fired: Bool = false
        var popCounts: [Int] = []
    }

    private let state = Mutex(State())

    var fired: Bool { state.withLock { $0.fired } }
    var popCounts: [Int] { state.withLock { $0.popCounts } }

    func markFired() {
        state.withLock { $0.fired = true }
    }

    func recordPop(_ count: Int) {
        state.withLock { $0.popCounts.append(count) }
    }
}

@Suite("NavigationCoordinator Tests")
@MainActor
struct NavigationCoordinatorTests {
    // MARK: - Helpers

    private func makeURL(_ path: String) throws -> URL {
        try #require(URL(string: "https://fyre.local\(path)"))
    }

    private func makeRootNode(id: FyreNodeID, label: String) -> FyreNode {
        FyreNode(
            id: id,
            kind: .document,
            children: [
                FyreNode(
                    id: id + 1,
                    kind: .element,
                    tagName: "Text",
                    children: [
                        FyreNode(id: id + 2, kind: .text, textValue: label),
                    ]
                ),
            ]
        )
    }

    private func makeEvent(
        kind: FyreNavigationKind,
        path: String,
        title: String? = nil,
        entryIndex: Int,
        entryKey: String,
        hint: FyrePresentationHint? = nil
    ) throws -> FyreNavigationEvent {
        FyreNavigationEvent(
            tabID: 1,
            kind: kind,
            url: try makeURL(path),
            title: title,
            entryIndex: entryIndex,
            entryKey: entryKey,
            presentationHint: hint
        )
    }

    // MARK: - Initial Load & Push

    @Test("Initial .committed navigation sets rootEntry with empty path")
    func initialCommittedSetsRootWithEmptyPath() throws {
        let coordinator = NavigationCoordinator()
        #expect(coordinator.rootEntry == nil)
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.currentEntryIndex == 0)
        #expect(coordinator.snapshotCount == 0)

        let event = try makeEvent(kind: .committed, path: "/home", title: "Home", entryIndex: 0, entryKey: "k0")
        coordinator.handleNavigationEvent(event, currentRoot: makeRootNode(id: 1, label: "Home"))

        let root = try #require(coordinator.rootEntry)
        #expect(root.id == "k0")
        #expect(root.entryIndex == 0)
        #expect(root.url == event.url)
        #expect(root.title == "Home")
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.currentEntryIndex == 0)
        #expect(coordinator.snapshotCount == 0)
    }

    @Test(".sameDocumentPush grows path and captures outgoing FyreNodeSnapshot keyed by previous entryKey")
    func sameDocumentPushGrowsPathAndCapturesOutgoingSnapshot() throws {
        let coordinator = NavigationCoordinator()
        let homeRoot = makeRootNode(id: 1, label: "Home DOM")

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/home", title: "Home", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/detail", title: "Detail", entryIndex: 1, entryKey: "k1"),
            currentRoot: homeRoot
        )

        #expect(coordinator.rootEntry?.id == "k0")
        #expect(coordinator.path.map(\.id) == ["k1"])
        #expect(coordinator.currentEntryIndex == 1)
        #expect(coordinator.snapshotCount == 1)

        let captured = try #require(coordinator.snapshot(for: "k0"))
        #expect(captured.toFyreNode().textContent == "Home DOM")
    }

    @Test(".committed push grows path across multiple screens and captures snapshots for each outgoing entry")
    func committedPushGrowsPathAndCapturesSnapshotsAcrossMultipleScreens() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/s0", title: "S0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/s1", title: "S1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 10, label: "Screen 0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/s2", title: "S2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 20, label: "Screen 1")
        )

        #expect(coordinator.rootEntry?.id == "k0")
        #expect(coordinator.path.map(\.id) == ["k1", "k2"])
        #expect(coordinator.currentEntryIndex == 2)
        #expect(coordinator.snapshotCount == 2)
        #expect(try #require(coordinator.snapshot(for: "k0")).toFyreNode().textContent == "Screen 0")
        #expect(try #require(coordinator.snapshot(for: "k1")).toFyreNode().textContent == "Screen 1")
        #expect(coordinator.snapshot(for: "k2") == nil)
    }

    // MARK: - Replace

    @Test(".sameDocumentReplace replaces rootEntry without growing path when path is empty")
    func sameDocumentReplaceReplacesRootWithoutGrowingPath() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/login", title: "Login", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentReplace, path: "/dashboard", title: "Dashboard", entryIndex: 0, entryKey: "k0-replaced"),
            currentRoot: makeRootNode(id: 1, label: "Login DOM")
        )

        #expect(coordinator.path.isEmpty)
        #expect(coordinator.rootEntry?.id == "k0-replaced")
        #expect(coordinator.rootEntry?.title == "Dashboard")
        #expect(coordinator.currentEntryIndex == 0)
    }

    @Test(".sameDocumentReplace replaces top path entry without growing path")
    func sameDocumentReplaceReplacesTopOfPathWithoutGrowingPath() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/root", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/step-1", title: "Step 1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "Root")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentReplace, path: "/step-1b", title: "Step 1B", entryIndex: 1, entryKey: "k1b"),
            currentRoot: makeRootNode(id: 10, label: "Step 1")
        )

        #expect(coordinator.rootEntry?.id == "k0")
        #expect(coordinator.path.count == 1)
        #expect(coordinator.path.last?.id == "k1b")
        #expect(coordinator.path.last?.title == "Step 1B")
    }

    // MARK: - Backward & Forward Traversal

    @Test(".sameDocumentTraverse backward by 1 (history.go(-1)) pops top entry and preserves snapshots")
    func sameDocumentTraverseBackwardOneStepPopsAndRetainsSnapshots() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "Page 0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 10, label: "Page 1")
        )

        // history.go(-1): index 2 -> 1
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/1", title: "Page 1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 20, label: "Page 2")
        )

        #expect(coordinator.path.map(\.id) == ["k1"])
        #expect(coordinator.currentEntryIndex == 1)
        #expect(try #require(coordinator.snapshot(for: "k0")).toFyreNode().textContent == "Page 0")
        #expect(try #require(coordinator.snapshot(for: "k1")).toFyreNode().textContent == "Page 1")
        #expect(try #require(coordinator.snapshot(for: "k2")).toFyreNode().textContent == "Page 2")
    }

    @Test(".sameDocumentTraverse backward by 2 (history.go(-2)) pops exact number of entries and dismisses modals")
    func sameDocumentTraverseBackwardMultipleStepsPopsExactCount() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/3", entryIndex: 3, entryKey: "k3", hint: .sheet),
            currentRoot: makeRootNode(id: 20, label: "P2")
        )
        #expect(coordinator.path.map(\.id) == ["k1", "k2"])
        #expect(coordinator.activeSheet?.id == "k3")

        // history.go(-2) from index 3 -> index 1: dismisses sheet at index 3 AND pops k2 at index 2.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 30, label: "Sheet")
        )
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.path.map(\.id) == ["k1"])
        #expect(coordinator.currentEntryIndex == 1)

        // Push k2b then history.go(-2) all the way to root (index 0).
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2b", entryIndex: 2, entryKey: "k2b"),
            currentRoot: makeRootNode(id: 40, label: "P1")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: makeRootNode(id: 50, label: "P2b")
        )
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.rootEntry?.id == "k0")
        #expect(coordinator.currentEntryIndex == 0)
    }

    @Test(".sameDocumentTraverse forward (history.go(+1)) pushes entry back onto path cleanly")
    func sameDocumentTraverseForwardPushesEntryBackCleanly() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", title: "One", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/0", title: "Zero", entryIndex: 0, entryKey: "k0"),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.currentEntryIndex == 0)

        // Forward traverse back to index 1.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/1", title: "One", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 20, label: "P0 revisited")
        )
        #expect(coordinator.path.map(\.id) == ["k1"])
        #expect(coordinator.currentEntryIndex == 1)
    }

    @Test(".sameDocumentTraverse at same index updates metadata in place without duplicating entries")
    func sameDocumentTraverseSameIndexUpdatesMetadataInPlace() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", title: "Old Title", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/1", title: "New Title", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )

        #expect(coordinator.path.count == 1)
        #expect(coordinator.path.first?.title == "New Title")
        #expect(coordinator.currentEntryIndex == 1)
    }

    // MARK: - Presentation Hints

    @Test("Presentation hint .sheet sets activeSheet without modifying path and clears on regular push")
    func presentationHintSheetSetsActiveSheetAndCapturesSnapshot() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/home", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/compose", title: "Compose", entryIndex: 1, entryKey: "k1", hint: .sheet),
            currentRoot: makeRootNode(id: 1, label: "Home")
        )

        #expect(coordinator.path.isEmpty)
        #expect(coordinator.activeSheet?.id == "k1")
        #expect(coordinator.activeSheet?.title == "Compose")
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.snapshot(for: "k0") != nil)

        // A regular push clears activeSheet and appends to path.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/sent", entryIndex: 2, entryKey: "k2", hint: .push),
            currentRoot: makeRootNode(id: 10, label: "Compose")
        )
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.path.map(\.id) == ["k2"])
        #expect(coordinator.snapshot(for: "k1") != nil)
    }

    @Test("Presentation hint .fullScreenCover sets activeFullScreenCover and captures outgoing snapshot")
    func presentationHintFullScreenCoverSetsActiveCoverAndCapturesSnapshot() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/home", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/sheet", entryIndex: 1, entryKey: "k1", hint: .sheet),
            currentRoot: makeRootNode(id: 1, label: "Home")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/camera", title: "Camera", entryIndex: 2, entryKey: "k2", hint: .fullScreenCover),
            currentRoot: makeRootNode(id: 10, label: "Sheet")
        )

        #expect(coordinator.activeSheet?.id == "k1")
        #expect(coordinator.activeFullScreenCover?.id == "k2")
        #expect(coordinator.activeFullScreenCover?.title == "Camera")
        #expect(coordinator.snapshot(for: "k1") != nil)
    }

    @Test("Presentation hint .popToRoot clears path, activeSheet, and activeFullScreenCover")
    func presentationHintPopToRootClearsPathAndAllModals() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2", hint: .sheet),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/3", entryIndex: 3, entryKey: "k3", hint: .fullScreenCover),
            currentRoot: makeRootNode(id: 20, label: "Sheet")
        )

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/home", title: "Fresh Root", entryIndex: 0, entryKey: "k-root", hint: .popToRoot),
            currentRoot: makeRootNode(id: 30, label: "Cover")
        )

        #expect(coordinator.path.isEmpty)
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.rootEntry?.id == "k-root")
        #expect(coordinator.rootEntry?.title == "Fresh Root")
        #expect(coordinator.currentEntryIndex == 0)
    }

    // MARK: - User Swipe-Back & Modal Dismissal

    @Test("handleUserPop invokes goBackHandler with exact popCount and ignores non-shrinking updates")
    func handleUserPopInvokesGoBackHandlerWithExactPopCount() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/3", entryIndex: 3, entryKey: "k3"),
            currentRoot: nil
        )

        var recordedPopCounts: [Int] = []

        // Non-shrinking count is ignored.
        coordinator.handleUserPop(newPathCount: 3) { recordedPopCounts.append($0) }
        coordinator.handleUserPop(newPathCount: 5) { recordedPopCounts.append($0) }
        #expect(recordedPopCounts.isEmpty)

        // Single swipe-back: 3 -> 2
        coordinator.handleUserPop(newPathCount: 2) { recordedPopCounts.append($0) }
        #expect(recordedPopCounts == [1])
        #expect(coordinator.path.map(\.id) == ["k1", "k2"])
        #expect(coordinator.currentEntryIndex == 2)

        // Multi-level pop directly to root: 2 -> 0
        coordinator.handleUserPop(newPathCount: 0) { recordedPopCounts.append($0) }
        #expect(recordedPopCounts == [1, 2])
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.currentEntryIndex == 0)
    }

    @Test("handleUserPop suppresses duplicate goBack callbacks during engine-driven navigation")
    func handleUserPopSuppressedDuringEngineDrivenNavigation() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: nil
        )
        #expect(coordinator.path.count == 1)

        let spy = NavigationObservationSpy()

        // Observe coordinator.path; onChange fires synchronously inside handleNavigationEvent
        // while isApplyingEngineNavigation == true.
        withObservationTracking {
            _ = coordinator.path
        } onChange: {
            spy.markFired()
            MainActor.assumeIsolated {
                coordinator.handleUserPop(newPathCount: 0) { popCount in
                    spy.recordPop(popCount)
                }
            }
        }

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: nil
        )

        #expect(spy.fired == true)
        #expect(spy.popCounts.isEmpty)
        #expect(coordinator.path.map(\.id) == ["k1", "k2"])

        // Once engine-driven navigation completes, interactive user pops work again.
        var userPopCount = 0
        coordinator.handleUserPop(newPathCount: 1) { userPopCount = $0 }
        #expect(userPopCount == 1)
        #expect(coordinator.path.map(\.id) == ["k1"])
    }

    @Test("handleSheetDismissed clears activeSheet, restores entryIndex, and dispatches goBack")
    func handleSheetDismissedClearsSheetAndDispatchesGoBack() throws {
        let coordinator = NavigationCoordinator()

        var goBackCount = 0
        // No-op when no sheet is active.
        coordinator.handleSheetDismissed { goBackCount += 1 }
        #expect(goBackCount == 0)

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/sheet", entryIndex: 2, entryKey: "k2", hint: .sheet),
            currentRoot: nil
        )
        #expect(coordinator.activeSheet?.id == "k2")
        #expect(coordinator.currentEntryIndex == 2)

        coordinator.handleSheetDismissed { goBackCount += 1 }
        #expect(goBackCount == 1)
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.currentEntryIndex == 1)
    }

    @Test("handleFullScreenCoverDismissed clears cover, restores underlying index, and dispatches goBack")
    func handleFullScreenCoverDismissedClearsCoverAndDispatchesGoBack() throws {
        let coordinator = NavigationCoordinator()

        var goBackCount = 0
        // No-op when no cover is active.
        coordinator.handleFullScreenCoverDismissed { goBackCount += 1 }
        #expect(goBackCount == 0)

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/sheet", entryIndex: 1, entryKey: "k1", hint: .sheet),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/cover", entryIndex: 2, entryKey: "k2", hint: .fullScreenCover),
            currentRoot: nil
        )

        coordinator.handleFullScreenCoverDismissed { goBackCount += 1 }
        #expect(goBackCount == 1)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.activeSheet?.id == "k1")
        #expect(coordinator.currentEntryIndex == 1)
    }

    // MARK: - LRU Snapshot Cache & Reset

    @Test("Snapshot cache respects maxSnapshots cap and trims oldest entries on cap decrease")
    func lruSnapshotEvictionRespectsMaxSnapshotsCapAndRecency() throws {
        let coordinator = NavigationCoordinator(maxSnapshots: 3)

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        // Push k1, k2, k3, k4 -> snapshots captured for k0, k1, k2, k3; k0 must be evicted (cap = 3).
        for step in 1...4 {
            coordinator.handleNavigationEvent(
                try makeEvent(kind: .sameDocumentPush, path: "/\(step)", entryIndex: step, entryKey: "k\(step)"),
                currentRoot: makeRootNode(id: FyreNodeID(step * 10), label: "Outgoing \(step - 1)")
            )
        }

        #expect(coordinator.snapshotCount == 3)
        #expect(coordinator.snapshot(for: "k0") == nil)
        #expect(coordinator.snapshot(for: "k1") != nil)
        #expect(coordinator.snapshot(for: "k2") != nil)
        #expect(coordinator.snapshot(for: "k3") != nil)

        // Lowering maxSnapshots immediately trims oldest snapshots (k1, k2) keeping only k3.
        coordinator.maxSnapshots = 1
        #expect(coordinator.snapshotCount == 1)
        #expect(coordinator.snapshot(for: "k1") == nil)
        #expect(coordinator.snapshot(for: "k2") == nil)
        #expect(coordinator.snapshot(for: "k3") != nil)
    }

    @Test("evictAllSnapshots clears snapshot cache and reset() clears all navigation state")
    func evictAllSnapshotsAndResetClearState() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "Root")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2", hint: .sheet),
            currentRoot: makeRootNode(id: 10, label: "Detail")
        )
        #expect(coordinator.snapshotCount == 2)

        coordinator.evictAllSnapshots()
        #expect(coordinator.snapshotCount == 0)
        #expect(coordinator.path.count == 1)
        #expect(coordinator.activeSheet?.id == "k2")

        coordinator.reset()
        #expect(coordinator.rootEntry == nil)
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.currentEntryIndex == 0)
        #expect(coordinator.snapshotCount == 0)
    }

    // MARK: - Multi-Step User Pop, Swipe-Back Snapshots, Modals & LRU Regressions

    @Test("Multi-step interactive user pop suppresses intermediate goBack bounce-backs without flickering path")
    func multiStepUserPopSuppressesIntermediateBounceBacks() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/3", entryIndex: 3, entryKey: "k3"),
            currentRoot: makeRootNode(id: 20, label: "P2")
        )
        #expect(coordinator.path.map(\.id) == ["k1", "k2", "k3"])

        // User pops 3 levels directly back to root via SwiftUI path binding.
        var popCountReported = 0
        coordinator.onUserPop = { popCountReported = $0 }
        coordinator.path = []
        #expect(popCountReported == 3)
        #expect(coordinator.currentEntryIndex == 0)

        // Engine responds to 3 sequential goBack() calls: index 2, index 1, index 0.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 30, label: "P3")
        )
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.snapshot(for: "k3")?.toFyreNode().textContent == "P3")

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 40, label: "P2-back")
        )
        #expect(coordinator.path.isEmpty)

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: makeRootNode(id: 50, label: "P1-back")
        )
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.rootEntry?.id == "k0")
        #expect(coordinator.activeCommittedEntryKey == "k0")
        #expect(coordinator.currentEntryIndex == 0)
    }

    @Test("Interactive swipe-back captures outgoing snapshot under popped entry key rather than target root key")
    func interactiveSwipeBackCapturesSnapshotUnderPoppedKey() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "Home")
        )
        #expect(coordinator.path.map(\.id) == ["k1"])

        // Interactive swipe-back empties path before engine responds.
        coordinator.path = []
        #expect(coordinator.path.isEmpty)

        // Engine responds with root k0 while outgoing DOM is still Detail (k1).
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: makeRootNode(id: 10, label: "Detail Outgoing")
        )
        #expect(coordinator.snapshot(for: "k1")?.toFyreNode().textContent == "Detail Outgoing")
        #expect(coordinator.snapshot(for: "k0")?.toFyreNode().textContent == "Home")
    }

    @Test("Transitioning from fullScreenCover to sheet clears cover; forward traverse clears both modals")
    func modalTransitionsAndForwardTraversalClearStaleModals() throws {
        let coordinator = NavigationCoordinator()

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/cover", entryIndex: 1, entryKey: "k1", hint: .fullScreenCover),
            currentRoot: nil
        )
        #expect(coordinator.activeFullScreenCover?.id == "k1")

        // Transitioning to .sheet clears activeFullScreenCover.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/sheet", entryIndex: 2, entryKey: "k2", hint: .sheet),
            currentRoot: nil
        )
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.activeSheet?.id == "k2")

        // Stack a cover over sheet, then forward-traverse to regular .push -> clears both modals.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/cover2", entryIndex: 3, entryKey: "k3", hint: .fullScreenCover),
            currentRoot: nil
        )
        #expect(coordinator.activeSheet?.id == "k2")
        #expect(coordinator.activeFullScreenCover?.id == "k3")

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentTraverse, path: "/next", entryIndex: 4, entryKey: "k4", hint: .push),
            currentRoot: nil
        )
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.path.map(\.id) == ["k4"])
    }

    @Test("Sheet dismissal while nested fullScreenCover is active dismisses nested cover and restores root index")
    func sheetDismissalRestoresCoverIndexFirst() throws {
        let coordinator = NavigationCoordinator()
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/sheet", entryIndex: 1, entryKey: "k1", hint: .sheet),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/cover", entryIndex: 2, entryKey: "k2", hint: .fullScreenCover),
            currentRoot: nil
        )

        var dismissed = false
        coordinator.handleSheetDismissed { dismissed = true }
        #expect(dismissed == true)
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.currentEntryIndex == 0)

        // Also verify SwiftUI binding dismissal (`activeSheet = nil`) dismisses nested cover
        // and reports both history steps (cover index 2 -> root index 0) via `onUserPop`.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/sheet-2", entryIndex: 1, entryKey: "k1b", hint: .sheet),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/cover-2", entryIndex: 2, entryKey: "k2b", hint: .fullScreenCover),
            currentRoot: nil
        )

        var poppedSteps = 0
        coordinator.onUserPop = { poppedSteps = $0 }
        coordinator.activeSheet = nil
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.activeFullScreenCover == nil)
        #expect(coordinator.currentEntryIndex == 0)
        #expect(poppedSteps == 2)
    }

    @Test("Empty entryKey synthesizes unique fallback IDs and path deduplicates entries with monotonic entryIndex")
    func emptyEntryKeySynthesisAndPathDeduplication() throws {
        let coordinator = NavigationCoordinator()
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: ""),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/1", entryIndex: 1, entryKey: ""),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/2", entryIndex: 2, entryKey: ""),
            currentRoot: nil
        )

        let rootID = try #require(coordinator.rootEntry?.id)
        #expect(!rootID.isEmpty)
        #expect(coordinator.path.count == 2)
        #expect(Set([rootID] + coordinator.path.map(\.id)).count == 3)

        // Pushing a duplicate ID already in path deduplicates instead of appending a second copy.
        let firstPathID = coordinator.path[0].id
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1-updated", title: "Updated", entryIndex: 1, entryKey: firstPathID),
            currentRoot: nil
        )
        #expect(coordinator.path.count == 1)
        #expect(coordinator.path[0].id == firstPathID)
        #expect(coordinator.path[0].title == "Updated")
    }

    @Test("snapshot(for:) is strictly read-only, observable snapshotCount updates, and replace/popToRoot skip/evict snapshots")
    func lruRecencyRefreshObservableCountAndPopToRootEviction() throws {
        let coordinator = NavigationCoordinator(maxSnapshots: 2)
        let spy = NavigationObservationSpy()
        withObservationTracking {
            _ = coordinator.snapshotCount
        } onChange: {
            spy.markFired()
        }

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/0", entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/1", entryIndex: 1, entryKey: "k1"),
            currentRoot: makeRootNode(id: 1, label: "P0")
        )
        #expect(spy.fired == true)
        #expect(coordinator.snapshotCount == 1)

        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/2", entryIndex: 2, entryKey: "k2"),
            currentRoot: makeRootNode(id: 10, label: "P1")
        )
        #expect(coordinator.snapshotCount == 2)

        // Reading snapshot(for:) from SwiftUI View.body must be strictly read-only:
        // it must NOT mutate snapshotOrder or trigger observation invalidation.
        let readSpy = NavigationObservationSpy()
        withObservationTracking {
            _ = coordinator.snapshotCount
            _ = coordinator.snapshot(for: "k0")
        } onChange: {
            readSpy.markFired()
        }
        #expect(coordinator.snapshot(for: "k0") != nil)
        #expect(readSpy.fired == false)

        // Push k3 -> because snapshot(for: "k0") did NOT mutate insertion order,
        // oldest snapshot (k0) is evicted while newer k1 and k2 remain retained.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentPush, path: "/3", entryIndex: 3, entryKey: "k3"),
            currentRoot: makeRootNode(id: 20, label: "P2")
        )
        #expect(coordinator.snapshotCount == 2)
        #expect(coordinator.snapshot(for: "k0") == nil)
        #expect(coordinator.snapshot(for: "k1") != nil)
        #expect(coordinator.snapshot(for: "k2") != nil)

        // .sameDocumentReplace must NOT snapshot outgoing k3.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .sameDocumentReplace, path: "/3b", entryIndex: 3, entryKey: "k3b"),
            currentRoot: makeRootNode(id: 30, label: "P3")
        )
        #expect(coordinator.snapshot(for: "k3") == nil)

        // .popToRoot skips snapshotting k3b and evicts unreachable snapshots.
        coordinator.handleNavigationEvent(
            try makeEvent(kind: .committed, path: "/root-new", entryIndex: 0, entryKey: "k-root", hint: .popToRoot),
            currentRoot: makeRootNode(id: 40, label: "P3b")
        )
        #expect(coordinator.snapshotCount == 0)
    }
}
