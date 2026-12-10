import Foundation
import Observation
import SwiftUI
import Synchronization
#if os(macOS)
import AppKit
#endif
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Local Test Doubles & Helpers

private final class AuditObservationFlag: Sendable {
    private let flag = Mutex(false)
    var value: Bool { flag.withLock { $0 } }
    func mark() { flag.withLock { $0 = true } }
}

private enum SimulatedOpenFailureError: Error, LocalizedError {
    case transientFailure

    var errorDescription: String? {
        "Simulated transient createTab failure"
    }
}

/// Controllable mock host supporting suspension gates on `start()`, `createTab()`, and `shutdown()`,
/// plus recording exact `goHistory(tabID:delta:)` deltas and optional dialog emission during `createTab()`.
private final class AuditGatedHost: FyreEngineHost, Sendable {
    private struct GateState: Sendable {
        var holdStart = false
        var startGate: CheckedContinuation<Void, Never>?
        var startEntered: CheckedContinuation<Void, Never>?
        var startEnteredFlag = false

        var holdShutdown = false
        var shutdownGate: CheckedContinuation<Void, Never>?
        var shutdownEntered: CheckedContinuation<Void, Never>?
        var shutdownEnteredFlag = false
        var shutdownCalls = 0

        var holdCreateTab = false
        var createTabGate: CheckedContinuation<Void, Never>?
        var createTabEntered: CheckedContinuation<Void, Never>?
        var createTabEnteredFlag = false
        var createTabAttempts = 0
        var failNextCreateTabCount = 0
        var emitDialogIDDuringCreateTab: UInt64?

        var recordedHistoryDeltas: [(FyreTabID, Int)] = []
        var closedTabIDs: [FyreTabID] = []
    }

    let inner = ProgrammaticMockHost()
    private let gate = Mutex(GateState())

    var delegate: (any FyreHostDelegate)? {
        get { inner.delegate }
        set { inner.delegate = newValue }
    }

    var openTabs: [FyreTabID] { inner.openTabs }
    var closedTabIDs: [FyreTabID] { gate.withLock { $0.closedTabIDs } }
    var shutdownCallCount: Int { gate.withLock { $0.shutdownCalls } }
    var createTabAttempts: Int { gate.withLock { $0.createTabAttempts } }
    var recordedHistoryDeltas: [(FyreTabID, Int)] { gate.withLock { $0.recordedHistoryDeltas } }
    var recordedDialogResponses: [ProgrammaticMockHost.RecordedDialogResponse] { inner.recordedDialogResponses }

    func blockStart() {
        gate.withLock {
            $0.holdStart = true
            $0.startEnteredFlag = false
        }
    }

    func waitUntilStartEntered() async {
        if gate.withLock({ $0.startEnteredFlag }) { return }
        await withCheckedContinuation { cont in
            let immediate = gate.withLock { s -> Bool in
                if s.startEnteredFlag { return true }
                s.startEntered = cont
                return false
            }
            if immediate { cont.resume() }
        }
    }

    func releaseStart() {
        let cont = gate.withLock { s -> CheckedContinuation<Void, Never>? in
            s.holdStart = false
            let c = s.startGate
            s.startGate = nil
            return c
        }
        cont?.resume()
    }

    func blockShutdown() {
        gate.withLock {
            $0.holdShutdown = true
            $0.shutdownEnteredFlag = false
        }
    }

    func waitUntilShutdownEntered() async {
        if gate.withLock({ $0.shutdownEnteredFlag }) { return }
        await withCheckedContinuation { cont in
            let immediate = gate.withLock { s -> Bool in
                if s.shutdownEnteredFlag { return true }
                s.shutdownEntered = cont
                return false
            }
            if immediate { cont.resume() }
        }
    }

    func releaseShutdown() {
        let cont = gate.withLock { s -> CheckedContinuation<Void, Never>? in
            s.holdShutdown = false
            let c = s.shutdownGate
            s.shutdownGate = nil
            return c
        }
        cont?.resume()
    }

    func blockCreateTab() {
        gate.withLock {
            $0.holdCreateTab = true
            $0.createTabEnteredFlag = false
        }
    }

    func waitUntilCreateTabEntered() async {
        if gate.withLock({ $0.createTabEnteredFlag }) { return }
        await withCheckedContinuation { cont in
            let immediate = gate.withLock { s -> Bool in
                if s.createTabEnteredFlag { return true }
                s.createTabEntered = cont
                return false
            }
            if immediate { cont.resume() }
        }
    }

    func releaseCreateTab() {
        let cont = gate.withLock { s -> CheckedContinuation<Void, Never>? in
            s.holdCreateTab = false
            let c = s.createTabGate
            s.createTabGate = nil
            return c
        }
        cont?.resume()
    }

    func failNextCreateTabs(_ count: Int) {
        gate.withLock { $0.failNextCreateTabCount = count }
    }

    func emitDialogDuringNextCreateTab(requestID: UInt64) {
        gate.withLock { $0.emitDialogIDDuringCreateTab = requestID }
    }

    func start() async throws {
        let shouldHold = gate.withLock { $0.holdStart }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                    if !s.holdStart { return (nil, true) }
                    s.startGate = cont
                    s.startEnteredFlag = true
                    let e = s.startEntered
                    s.startEntered = nil
                    return (e, false)
                }
                if releaseNow { cont.resume() } else { entered?.resume() }
            }
        }
        try await inner.start()
    }

    func shutdown() async {
        let shouldHold = gate.withLock { s -> Bool in
            s.shutdownCalls += 1
            return s.holdShutdown
        }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                    if !s.holdShutdown { return (nil, true) }
                    s.shutdownGate = cont
                    s.shutdownEnteredFlag = true
                    let e = s.shutdownEntered
                    s.shutdownEntered = nil
                    return (e, false)
                }
                if releaseNow { cont.resume() } else { entered?.resume() }
            }
        }
        await inner.shutdown()
    }

    func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let (shouldFail, shouldHold, dialogID) = gate.withLock { s -> (Bool, Bool, UInt64?) in
            s.createTabAttempts += 1
            if s.failNextCreateTabCount > 0 {
                s.failNextCreateTabCount -= 1
                return (true, false, nil)
            }
            let d = s.emitDialogIDDuringCreateTab
            s.emitDialogIDDuringCreateTab = nil
            return (false, s.holdCreateTab, d)
        }
        if shouldFail {
            throw SimulatedOpenFailureError.transientFailure
        }

        let tabID = try await inner.createTab(initialURL: initialURL, geometry: geometry)
        if let dialogID {
            inner.emitDialog(FyreDialogRequest(id: dialogID, tabID: tabID, kind: .alert(message: "Buffered during open")))
        }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                    if !s.holdCreateTab { return (nil, true) }
                    s.createTabGate = cont
                    s.createTabEnteredFlag = true
                    let e = s.createTabEntered
                    s.createTabEntered = nil
                    return (e, false)
                }
                if releaseNow { cont.resume() } else { entered?.resume() }
            }
        }
        return tabID
    }

    func closeTab(_ tabID: FyreTabID) async {
        gate.withLock { $0.closedTabIDs.append(tabID) }
        await inner.closeTab(tabID)
    }

    func navigate(tabID: FyreTabID, url: URL) async { await inner.navigate(tabID: tabID, url: url) }
    func reload(tabID: FyreTabID) async { await inner.reload(tabID: tabID) }
    func goBack(tabID: FyreTabID) async { await inner.goBack(tabID: tabID) }
    func goForward(tabID: FyreTabID) async { await inner.goForward(tabID: tabID) }
    func goHistory(tabID: FyreTabID, delta: Int) async {
        gate.withLock { $0.recordedHistoryDeltas.append((tabID, delta)) }
        await inner.goHistory(tabID: tabID, delta: delta)
    }
    func requestResync(tabID: FyreTabID) async { await inner.requestResync(tabID: tabID) }
    func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async { await inner.dispatchInput(tabID: tabID, event: event) }
    func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async { await inner.respondToDialog(requestID: requestID, response: response) }
    func notifyLayoutUpdated(tabID: FyreTabID) async { await inner.notifyLayoutUpdated(tabID: tabID) }
    func setVisibility(tabID: FyreTabID, visible: Bool) async { await inner.setVisibility(tabID: tabID, visible: visible) }
    func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async { await inner.setViewport(tabID: tabID, metrics: metrics) }
    func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async { await inner.setCSSEnv(tabID: tabID, env: env) }
    func setPreferences(_ preferences: FyreUserPreferences) async { await inner.setPreferences(preferences) }
    func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async { await inner.notifyMemoryPressure(level) }
    func flushStorage() async { await inner.flushStorage() }
    func registerCapability(_ provider: any FyreCapabilityProvider) async { await inner.registerCapability(provider) }
    func unregisterCapability(id: String) async { await inner.unregisterCapability(id: id) }
}

/// Wrapper around `LocalVMLMockHost` that records `goHistory` deltas and optionally holds or fails `createTab` for specific URLs.
private final class RecordingLocalVMLHostWrapper: FyreEngineHost, Sendable {
    private struct GateState: Sendable {
        var recordedHistoryDeltas: [Int] = []
        var holdURLPath: String?
        var holdGate: CheckedContinuation<Void, Never>?
        var holdEntered: CheckedContinuation<Void, Never>?
        var holdEnteredFlag = false
        var failFirstCreateTabCount = 0
        var createTabAttempts = 0
        var openTabIDs: [FyreTabID] = []
        var closedTabIDs: [FyreTabID] = []
        var visibilityByTab: [FyreTabID: Bool] = [:]
    }

    let inner = LocalVMLMockHost()
    private let gate = Mutex(GateState())

    var delegate: (any FyreHostDelegate)? {
        get { inner.delegate }
        set { inner.delegate = newValue }
    }

    var recordedHistoryDeltas: [Int] { gate.withLock { $0.recordedHistoryDeltas } }
    var createTabAttempts: Int { gate.withLock { $0.createTabAttempts } }
    var openTabs: [FyreTabID] { gate.withLock { $0.openTabIDs } }
    var closedTabIDs: [FyreTabID] { gate.withLock { $0.closedTabIDs } }
    var isCreateTabBlocked: Bool { gate.withLock { $0.holdEnteredFlag } }
    func visibility(for tabID: FyreTabID) -> Bool? { gate.withLock { $0.visibilityByTab[tabID] } }

    func blockCreateTab(forPath path: String) {
        gate.withLock {
            $0.holdURLPath = path
            $0.holdEnteredFlag = false
        }
    }

    func waitUntilCreateTabBlocked() async {
        if gate.withLock({ $0.holdEnteredFlag }) { return }
        await withCheckedContinuation { cont in
            let immediate = gate.withLock { s -> Bool in
                if s.holdEnteredFlag { return true }
                s.holdEntered = cont
                return false
            }
            if immediate { cont.resume() }
        }
    }

    func releaseBlockedCreateTab() {
        let cont = gate.withLock { s -> CheckedContinuation<Void, Never>? in
            s.holdURLPath = nil
            let c = s.holdGate
            s.holdGate = nil
            return c
        }
        cont?.resume()
    }

    func failFirstCreateTabs(_ count: Int) {
        gate.withLock { $0.failFirstCreateTabCount = count }
    }

    func start() async throws { try await inner.start() }
    func shutdown() async {
        gate.withLock {
            $0.openTabIDs.removeAll()
            $0.visibilityByTab.removeAll()
        }
        await inner.shutdown()
    }

    func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let (shouldFail, shouldHold) = gate.withLock { s -> (Bool, Bool) in
            s.createTabAttempts += 1
            if s.failFirstCreateTabCount > 0 {
                s.failFirstCreateTabCount -= 1
                return (true, false)
            }
            let hold = (s.holdURLPath != nil && initialURL?.path == s.holdURLPath)
            return (false, hold)
        }
        if shouldFail {
            throw SimulatedOpenFailureError.transientFailure
        }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                    if s.holdURLPath == nil { return (nil, true) }
                    s.holdGate = cont
                    s.holdEnteredFlag = true
                    let e = s.holdEntered
                    s.holdEntered = nil
                    return (e, false)
                }
                if releaseNow { cont.resume() } else { entered?.resume() }
            }
        }
        let tabID = try await inner.createTab(initialURL: initialURL, geometry: geometry)
        gate.withLock { $0.openTabIDs.append(tabID) }
        return tabID
    }

    func closeTab(_ tabID: FyreTabID) async {
        gate.withLock {
            $0.openTabIDs.removeAll { $0 == tabID }
            $0.closedTabIDs.append(tabID)
            $0.visibilityByTab.removeValue(forKey: tabID)
        }
        await inner.closeTab(tabID)
    }

    func navigate(tabID: FyreTabID, url: URL) async { await inner.navigate(tabID: tabID, url: url) }
    func reload(tabID: FyreTabID) async { await inner.reload(tabID: tabID) }
    func goBack(tabID: FyreTabID) async { await inner.goBack(tabID: tabID) }
    func goForward(tabID: FyreTabID) async { await inner.goForward(tabID: tabID) }
    func goHistory(tabID: FyreTabID, delta: Int) async {
        gate.withLock { $0.recordedHistoryDeltas.append(delta) }
        await inner.goHistory(tabID: tabID, delta: delta)
    }
    func requestResync(tabID: FyreTabID) async { await inner.requestResync(tabID: tabID) }
    func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async { await inner.dispatchInput(tabID: tabID, event: event) }
    func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async { await inner.respondToDialog(requestID: requestID, response: response) }
    func notifyLayoutUpdated(tabID: FyreTabID) async { await inner.notifyLayoutUpdated(tabID: tabID) }
    func setVisibility(tabID: FyreTabID, visible: Bool) async {
        gate.withLock { $0.visibilityByTab[tabID] = visible }
        await inner.setVisibility(tabID: tabID, visible: visible)
    }
    func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async { await inner.setViewport(tabID: tabID, metrics: metrics) }
    func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async { await inner.setCSSEnv(tabID: tabID, env: env) }
    func setPreferences(_ preferences: FyreUserPreferences) async { await inner.setPreferences(preferences) }
    func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async { await inner.notifyMemoryPressure(level) }
    func flushStorage() async { await inner.flushStorage() }
    func registerCapability(_ provider: any FyreCapabilityProvider) async { await inner.registerCapability(provider) }
    func unregisterCapability(id: String) async { await inner.unregisterCapability(id: id) }
}

@Observable
@MainActor
private final class AuditFyreViewHarnessState {
    var isMounted: Bool = true
    var url: URL?
    var retryButtonFrame: CGRect?

    init(url: URL? = nil) {
        self.url = url
    }
}

private struct AuditFyreViewHarness: View {
    let state: AuditFyreViewHarnessState
    let engine: FyreEngine

    var body: some View {
        if state.isMounted {
            FyreView(url: state.url, engine: engine)
                .onPreferenceChange(FyreStartupRetryFramePreferenceKey.self) { frame in
                    state.retryButtonFrame = frame
                }
        } else {
            SwiftUI.EmptyView()
        }
    }
}

@MainActor
private func waitUntil(
    maxAttempts: Int = 300,
    condition: @MainActor () -> Bool
) async -> Bool {
    if condition() {
        return true
    }
    for attempt in 0..<maxAttempts {
        await Task.yield()
        if condition() {
            return true
        }
        if attempt >= 20 {
            try? await Task.sleep(nanoseconds: 2_000_000)
            if condition() {
                return true
            }
        }
    }
    return condition()
}

#if os(macOS)
@MainActor
private func spinMacOSRunLoopOnce(_ seconds: TimeInterval = 0.015) {
    RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
}

@MainActor
private func pumpMacOSRunLoop(_ ticks: Int = 20) async {
    for _ in 0..<ticks {
        spinMacOSRunLoopOnce(0.015)
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
private func clickViewPoint(in window: NSWindow, globalFrame: CGRect) -> Bool {
    guard globalFrame.width > 0, globalFrame.height > 0 else { return false }
    let winH = window.contentView?.bounds.height ?? window.contentLayoutRect.height
    let titlebarH = window.frame.height - window.contentLayoutRect.height
    let clickPt = NSPoint(
        x: globalFrame.midX,
        y: winH - globalFrame.midY + titlebarH
    )
    guard let down = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: clickPt,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1.0
    ),
    let up = NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: clickPt,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime + 0.01,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 2,
        clickCount: 1,
        pressure: 0.0
    ) else {
        return false
    }
    window.sendEvent(down)
    window.sendEvent(up)
    return true
}
#endif

// MARK: - V2 Audit Core, Navigation, Session & View-Lifecycle Regression Suite

@Suite("Audit V2 Core, Navigation, Session & Bridge Regressions")
@MainActor
struct AuditV2CoreAndBridgeRegressionTests {

    // MARK: - P0-6: Deep Snapshot/Node Teardown & Indexed NavigationStack Lookup

    @Test("2,000-deep FyreNodeSnapshot and detached FyreNode tear down iteratively without stack overflow (P0-6)")
    func deepSnapshotAndDetachedNodeIterativeTeardown() {
        let depth = 2_000
        weak var weakLeaf: FyreNode?

        func buildAndDropDeepStructures() -> FyreNodeSnapshot {
            let leaf = FyreNode(id: FyreNodeID(depth + 1), kind: .text, textValue: "Bottom")
            weakLeaf = leaf
            var current: FyreNode = leaf
            for level in stride(from: depth, through: 1, by: -1) {
                current = FyreNode(
                    id: FyreNodeID(level),
                    kind: level == 1 ? .document : .element,
                    tagName: level == 1 ? "" : "VStack",
                    children: [current]
                )
            }
            // Capture two deep snapshots and verify equality; drop `current` directly
            // WITHOUT calling unlinkSubtreeIteratively() to exercise FyreNode.deinit.
            let snapA = current.frozenSnapshot()
            let snapB = current.frozenSnapshot()
            #expect(snapA == snapB)
            #expect(snapA.captureID != snapB.captureID)
            return snapA
        }

        do {
            let deepSnapshot = buildAndDropDeepStructures()
            // Dropping `deepSnapshot` directly exercises FyreNodeSnapshot.ChildrenBox.deinit.
            #expect(deepSnapshot.id == 1)
        }

        #expect(weakLeaf == nil)
    }

    @Test("FyreNodeStore.navigationStackNode(id:) resolves whitespace-trimmed IDs, anonymous fallback, and document order (P0-6)")
    func navigationStackIndexedLookupWithTrimmedIDs() throws {
        let store = FyreNodeStore()
        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    children: [
                        FyreSubtreeNode(id: 10, kind: .element, tagName: "NavigationStack", attributes: ["id": "  primary-nav  "]),
                        FyreSubtreeNode(id: 20, kind: .element, tagName: "NavigationStack"),
                        FyreSubtreeNode(id: 30, kind: .element, tagName: "NavigationStack", attributes: ["id": "secondary-nav"]),
                    ]
                )
            ]
        )
        #expect(store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: root)])) == .applied)
        #expect(store.navigationStackNodes.map(\.id) == [10, 20, 30])

        #expect(store.navigationStackNode(id: "primary-nav")?.id == 10)
        #expect(store.navigationStackNode(id: "  primary-nav\n")?.id == 10)
        #expect(store.navigationStackNode(id: "secondary-nav")?.id == 30)
        // Unknown ID falls back ONLY to anonymous stack (20), never to a differently named stack.
        #expect(store.navigationStackNode(id: "missing-nav")?.id == 20)
        // Nil / whitespace-only ID returns first stack in document order.
        #expect(store.navigationStackNode(id: nil)?.id == 10)
        #expect(store.navigationStackNode(id: "   ")?.id == 10)

        // Removing anonymous stack (20) causes unknown ID lookup to return nil rather than hijacking named stacks.
        #expect(store.apply(RenderCommit(tabID: 1, sequence: 2, ops: [.removeNode(nodeID: 20)])) == .applied)
        #expect(store.navigationStackNodes.map(\.id) == [10, 30])
        #expect(store.navigationStackNode(id: "missing-nav") == nil)

        // Inserting a new stack before node 10 preserves document pre-order in navigationStackNodes.
        let prependedStack = FyreSubtreeNode(id: 5, kind: .element, tagName: "NavigationStack", attributes: ["id": "first-nav"])
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: nil, node: prependedStack)]
                )
            ) == .applied
        )
        #expect(store.navigationStackNodes.map(\.id) == [5, 10, 30])
        #expect(store.navigationStackNode(id: nil)?.id == 5)
    }

    // MARK: - P0-7: Pop Across Skipped History Index

    @Test("Popping NavigationStack across skipped history index (Root(0) -> Sheet(1) -> Push Detail(2) -> Pop) sends delta -2 and restores live root (P0-7)")
    func popAcrossSkippedHistoryIndexSendsExactDeltaAndRestoresLiveRoot() async throws {
        // 1. Direct NavigationCoordinator verification.
        let coordinator = NavigationCoordinator()
        let url0 = try #require(URL(string: "https://fyre.local/root"))
        let url1 = try #require(URL(string: "https://fyre.local/sheet"))
        let url2 = try #require(URL(string: "https://fyre.local/detail"))

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: url0, entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: url1, entryIndex: 1, entryKey: "k1", presentationHint: .sheet),
            currentRoot: FyreNode(id: 1, kind: .document)
        )
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: url2, entryIndex: 2, entryKey: "k2", presentationHint: .push),
            currentRoot: FyreNode(id: 2, kind: .document)
        )
        #expect(coordinator.activeSheet == nil)
        #expect(coordinator.path.map(\.id) == ["k2"])
        #expect(coordinator.currentEntryIndex == 2)

        var recordedPopSteps: [Int] = []
        coordinator.onUserPop = { recordedPopSteps.append($0) }
        coordinator.path = []
        #expect(recordedPopSteps == [2])
        #expect(coordinator.currentEntryIndex == 0)

        // Also verify handleUserPop(newPathCount: 0) dispatches historySteps == 2.
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: url1, entryIndex: 1, entryKey: "k1b", presentationHint: .sheet),
            currentRoot: nil
        )
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: url2, entryIndex: 2, entryKey: "k2b", presentationHint: .push),
            currentRoot: nil
        )
        var handleUserPopSteps = 0
        coordinator.handleUserPop(newPathCount: 0) { handleUserPopSteps = $0 }
        #expect(handleUserPopSteps == 2)
        #expect(coordinator.currentEntryIndex == 0)

        // 2. End-to-end FyreEngine + RecordingLocalVMLHostWrapper verification.
        let wrapper = RecordingLocalVMLHostWrapper()
        wrapper.inner.registerRoute("/root", vml: "<NavigationStack><VStack><Text>Live Root Screen</Text></VStack></NavigationStack>")
        let engine = FyreEngine(host: wrapper, registry: .standard())
        let session = try await engine.openTab(url: url0)
        #expect(await waitUntil { session.navigation.rootEntry != nil } == true)
        let rootKey = try #require(session.navigation.rootEntry?.id)

        _ = wrapper.inner.loadVML(
            "<NavigationStack><VStack><Text>Sheet Screen</Text></VStack></NavigationStack>",
            into: session.id,
            url: url1,
            presentationHint: .sheet
        )
        #expect(await waitUntil { session.navigation.activeSheet != nil } == true)

        _ = wrapper.inner.loadVML(
            "<NavigationStack><VStack><Text>Detail Screen</Text></VStack></NavigationStack>",
            into: session.id,
            url: url2,
            presentationHint: .push
        )
        #expect(await waitUntil { session.navigation.path.count == 1 && session.navigation.activeSheet == nil } == true)

        // User pops Detail back to Root via SwiftUI path binding -> must send delta -2, NOT -1!
        session.navigation.path = []
        let returnedToLiveRoot = await waitUntil {
            wrapper.recordedHistoryDeltas == [-2]
                && session.navigation.activeCommittedEntryKey == rootKey
                && session.navigation.path.isEmpty
                && session.navigation.activeSheet == nil
                && session.store.root?.textContent.contains("Live Root Screen") == true
        }
        #expect(returnedToLiveRoot == true)
        #expect(wrapper.recordedHistoryDeltas == [-2])

        await engine.shutdown()
    }

    // MARK: - P0-8: FyreView .onDisappear Preserves Session; Permanent Teardown Closes Tab

    #if os(macOS)
    @Test("FyreView(url:engine:) transient .onDisappear preserves ownedSession and sets visibility false; permanent teardown closes tab (P0-8)")
    func fyreViewOnDisappearPreservesOwnedSessionAndPermanentTeardownClosesTab() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let wrapper = RecordingLocalVMLHostWrapper()
            wrapper.inner.registerRoute("/page", vml: "<VStack><Text>Stateful Page</Text></VStack>")
            let engine = FyreEngine(host: wrapper, registry: .standard())
            let pageURL = try #require(URL(string: "https://fyre.local/page"))

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let harnessState = AuditFyreViewHarnessState(url: pageURL)
            let hosting = NSHostingView(
                rootView: AuditFyreViewHarness(state: harnessState, engine: engine)
                    .frame(width: 420, height: 320)
            )
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 420, height: 320),
                styleMask: [.titled, .resizable],
                backing: .buffered,
                defer: false
            )
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }

            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            hosting.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(20)

            let opened = await waitUntil { wrapper.openTabs.count == 1 }
            #expect(opened == true)
            let tabID = try #require(wrapper.openTabs.first)
            let originalSession = try #require(engine.session(for: tabID))
            #expect(await waitUntil { originalSession.store.root?.textContent.contains("Stateful Page") == true } == true)

            // Mark visible explicitly so we can prove `.onDisappear` actively sends `setVisibility(false)`.
            await wrapper.setVisibility(tabID: tabID, visible: true)
            #expect(wrapper.visibility(for: tabID) == true)

            // 1. Transient disappearance: detach hosting view from window while keeping hosting alive.
            window.contentView = NSView()
            await pumpMacOSRunLoop(20)

            let becameInvisible = await waitUntil { wrapper.visibility(for: tabID) == false }
            #expect(becameInvisible == true)
            // Session and host tab MUST remain alive (NOT destroyed on transient .onDisappear).
            #expect(wrapper.openTabs == [tabID])
            #expect(engine.session(for: tabID) === originalSession)
            #expect(wrapper.createTabAttempts == 1)

            // 2. Re-attach hosting view -> same tab & session remain intact with zero reopen.
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(15)
            #expect(wrapper.openTabs == [tabID])
            #expect(engine.session(for: tabID) === originalSession)
            #expect(wrapper.createTabAttempts == 1)

            // 3. Permanent view-identity teardown closes the owned tab via OwnedSessionBox.deinit.
            harnessState.isMounted = false
            await pumpMacOSRunLoop(20)
            let closedOnTeardown = await waitUntil {
                wrapper.openTabs.isEmpty && engine.session(for: tabID) == nil
            }
            #expect(closedOnTeardown == true)

            await engine.shutdown()
        }
    }
    #endif

    // MARK: - P0-9: FyreEngine.shutdown() Synchronization & Serialization

    @Test("FyreEngine.shutdown() sets isStarted false immediately, awaits in-flight start, and serializes concurrent openTab (P0-9)")
    func engineShutdownSetsIsStartedFalseImmediatelyAndSerializesRaces() async throws {
        // Scenario A: shutdown() suspends in host.shutdown(); concurrent openTab() waits and creates a LIVE tab.
        let hostA = AuditGatedHost()
        let engineA = FyreEngine(host: hostA, registry: .standard())
        let session1 = try await engineA.openTab()
        #expect(engineA.isStarted == true)

        hostA.blockShutdown()
        let shutdownTaskA = Task { await engineA.shutdown() }
        await hostA.waitUntilShutdownEntered()

        // isStarted must already be false while host.shutdown() is suspended!
        #expect(engineA.isStarted == false)
        #expect(engineA.session(for: session1.id) == nil)

        // Start a concurrent openTab() while shutdown is still suspended.
        let openAttemptsBefore = hostA.createTabAttempts
        let openTask = Task { try await engineA.openTab() }
        await Task.yield()
        await Task.yield()
        #expect(hostA.createTabAttempts == openAttemptsBefore)

        hostA.releaseShutdown()
        await shutdownTaskA.value
        let session2 = try await openTask.value

        #expect(engineA.isStarted == true)
        #expect(engineA.session(for: session2.id) === session2)
        #expect(hostA.openTabs == [session2.id])
        await engineA.shutdown()

        // Scenario B: shutdown() during in-flight start() awaits cancelled startTask before calling host.shutdown().
        let hostB = AuditGatedHost()
        hostB.blockStart()
        let engineB = FyreEngine(host: hostB, registry: .standard())

        let startTask = Task { try await engineB.start() }
        await hostB.waitUntilStartEntered()

        let shutdownTaskB = Task { await engineB.shutdown() }
        await Task.yield()
        await Task.yield()
        // host.shutdown() must NOT run until cancelled startTask unwinds!
        #expect(hostB.shutdownCallCount == 0)

        hostB.releaseStart()
        var startCancelled = false
        do {
            try await startTask.value
        } catch is CancellationError {
            startCancelled = true
        }
        await shutdownTaskB.value

        #expect(startCancelled == true)
        #expect(hostB.shutdownCallCount == 1)
        #expect(engineB.isStarted == false)
    }

    // MARK: - P0-10: FyreTabSession.goHistory Clamping

    @Test("FyreTabSession.goHistory clamps Int.min/Int.max to ±1,024 steps and ignores 0 (P0-10)")
    func sessionGoHistoryClampsExtremeDeltas() async throws {
        let host = AuditGatedHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        session.goHistory(delta: 0)
        session.goHistory(delta: Int.min)
        session.goHistory(delta: Int.max)
        session.goHistory(delta: -5)

        let delivered = await waitUntil { host.recordedHistoryDeltas.count == 3 }
        #expect(delivered == true)
        #expect(host.recordedHistoryDeltas.map(\.1) == [-1_024, 1_024, -5])

        await engine.shutdown()
    }

    // MARK: - P0-15: Refcounted Destination Mounting

    @Test("Refcounted registerMountedDestination / unregisterMountedDestination / isDestinationMounted tracks overlapping transitions (P0-15)")
    func refcountedMountedDestinationOwnership() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        #expect(session.hasMountedDestination == false)
        #expect(session.isDestinationMounted("dest-a") == false)

        let observed = AuditObservationFlag()
        withObservationTracking {
            _ = session.isDestinationMounted("dest-a")
        } onChange: {
            observed.mark()
        }

        // Overlapping double-mount of the same destination ID.
        session.registerMountedDestination("dest-a")
        #expect(observed.value == true)
        session.registerMountedDestination("dest-a")
        #expect(session.isDestinationMounted("dest-a") == true)
        #expect(session.hasMountedDestination == true)

        // First unmount decrements refcount from 2 -> 1; destination remains mounted!
        session.unregisterMountedDestination("dest-a")
        #expect(session.isDestinationMounted("dest-a") == true)
        #expect(session.hasMountedDestination == true)

        // Mount second destination and complete unmount of first destination.
        session.registerMountedDestination("dest-b")
        session.unregisterMountedDestination("dest-a")
        #expect(session.isDestinationMounted("dest-a") == false)
        #expect(session.isDestinationMounted("dest-b") == true)
        #expect(session.hasMountedDestination == true)

        // Unmount last destination -> returns modal ownership to root host.
        session.unregisterMountedDestination("dest-b")
        #expect(session.isDestinationMounted("dest-b") == false)
        #expect(session.hasMountedDestination == false)

        // Extra unregister is a safe no-op.
        session.unregisterMountedDestination("dest-b")
        #expect(session.hasMountedDestination == false)

        await engine.shutdown()
    }

    // MARK: - P1-7: FyreView Dynamic URL Switch, Mid-Open Cancellation & Retry Recovery

    #if os(macOS)
    @Test("FyreView(url:engine:) handles mid-open URL switch, post-open URL switch, and Retry recovery without permanent spinner (P1-7)")
    func fyreViewDynamicURLSwitchMidOpenCancellationAndRetryRecovery() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            // Part 1: Mid-open URL switch (urlA blocked -> switch to urlB -> urlA cancels & closes, urlB loads)
            // plus post-open URL switch (urlB -> urlC navigates in place on same tab).
            let wrapper1 = RecordingLocalVMLHostWrapper()
            wrapper1.inner.registerRoute("/page-a", vml: "<VStack><Text>Page A</Text></VStack>")
            wrapper1.inner.registerRoute("/page-b", vml: "<VStack><Text>Page B</Text></VStack>")
            wrapper1.inner.registerRoute("/page-c", vml: "<VStack><Text>Page C</Text></VStack>")
            wrapper1.blockCreateTab(forPath: "/page-a")

            let engine1 = FyreEngine(host: wrapper1, registry: .standard())
            let urlA = try #require(URL(string: "https://fyre.local/page-a"))
            let urlB = try #require(URL(string: "https://fyre.local/page-b"))
            let urlC = try #require(URL(string: "https://fyre.local/page-c"))

            let state1 = AuditFyreViewHarnessState(url: urlA)
            let hosting1 = NSHostingView(
                rootView: AuditFyreViewHarness(state: state1, engine: engine1)
                    .frame(width: 420, height: 320)
            )
            let window1 = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 420, height: 320),
                styleMask: [.titled, .resizable],
                backing: .buffered,
                defer: false
            )
            defer {
                wrapper1.releaseBlockedCreateTab()
                window1.contentView = nil
                window1.orderOut(nil)
            }
            window1.contentView = hosting1
            window1.makeKeyAndOrderFront(nil)
            hosting1.layoutSubtreeIfNeeded()

            let blockedTask = Task { await wrapper1.waitUntilCreateTabBlocked() }
            var pumpTicks = 0
            while !wrapper1.isCreateTabBlocked && pumpTicks < 80 {
                await pumpMacOSRunLoop(1)
                pumpTicks += 1
            }
            #expect(wrapper1.isCreateTabBlocked == true)
            await blockedTask.value

            // Switch URL while urlA's openTab is still suspended.
            state1.url = urlB
            await pumpMacOSRunLoop(10)
            wrapper1.releaseBlockedCreateTab()
            await pumpMacOSRunLoop(25)

            let switchedToB = await waitUntil {
                guard wrapper1.openTabs.count == 1,
                      let liveTabID = wrapper1.openTabs.first,
                      let session = engine1.session(for: liveTabID)
                else {
                    return false
                }
                return wrapper1.inner.currentURL(for: liveTabID) == urlB
                    && session.store.root?.textContent.contains("Page B") == true
            }
            #expect(switchedToB == true)
            let tabB = try #require(wrapper1.openTabs.first)

            // Post-open URL switch navigates in place without opening a second tab.
            state1.url = urlC
            await pumpMacOSRunLoop(20)
            let navigatedToC = await waitUntil {
                wrapper1.openTabs == [tabB]
                    && wrapper1.inner.currentURL(for: tabB) == urlC
                    && engine1.session(for: tabB)?.store.root?.textContent.contains("Page C") == true
            }
            #expect(navigatedToC == true)

            state1.isMounted = false
            await pumpMacOSRunLoop(10)
            await engine1.shutdown()

            // Part 2: Initial createTab failure -> Retry button recovers without permanent spinner.
            let wrapper2 = RecordingLocalVMLHostWrapper()
            wrapper2.inner.registerRoute("/retry-page", vml: "<VStack><Text>Recovered After Retry</Text></VStack>")
            wrapper2.failFirstCreateTabs(1)

            let engine2 = FyreEngine(host: wrapper2, registry: .standard())
            let retryURL = try #require(URL(string: "https://fyre.local/retry-page"))
            let state2 = AuditFyreViewHarnessState(url: retryURL)
            let hosting2 = NSHostingView(
                rootView: AuditFyreViewHarness(state: state2, engine: engine2)
                    .frame(width: 420, height: 320)
            )
            let window2 = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 420, height: 320),
                styleMask: [.titled, .resizable],
                backing: .buffered,
                defer: false
            )
            defer {
                window2.contentView = nil
                window2.orderOut(nil)
            }
            window2.contentView = hosting2
            window2.makeKeyAndOrderFront(nil)
            window2.display()
            hosting2.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(20)

            let failedInitial = await waitUntil {
                wrapper2.createTabAttempts == 1
                    && wrapper2.openTabs.isEmpty
                    && (state2.retryButtonFrame?.width ?? 0) > 0
            }
            #expect(failedInitial == true)
            let retryFrame = try #require(state2.retryButtonFrame)
            let pressedRetry = clickViewPoint(in: window2, globalFrame: retryFrame)
            #expect(pressedRetry == true)
            await pumpMacOSRunLoop(25)

            let recoveredAfterRetry = await waitUntil {
                guard wrapper2.openTabs.count == 1,
                      let liveTab = wrapper2.openTabs.first,
                      let session = engine2.session(for: liveTab)
                else {
                    return false
                }
                return session.store.root?.textContent.contains("Recovered After Retry") == true
            }
            #expect(recoveredAfterRetry == true)

            state2.isMounted = false
            await pumpMacOSRunLoop(10)
            await engine2.shutdown()
        }
    }
    #endif

    // MARK: - P1-9 & P1-10: Same-ID Resync Geometry, No Offscreen Resurrection, zOrder HitTest & RenderedText

    #if os(macOS)
    @Test("Same-ID resetDocument re-reports geometry via instanceID, disappeared node does not resurrect, zIndex controls hitTest, and <Text> reports renderedText (P1-9, P1-10)")
    func sameIDResetGeometryResyncNoResurrectionZOrderAndRenderedText() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host, registry: .standard())
            let session = try await engine.openTab()

            func makeSameIDDoc(textA: String, textB: String) -> FyreSubtreeNode {
                FyreSubtreeNode(
                    id: 1,
                    kind: .document,
                    children: [
                        FyreSubtreeNode(
                            id: 2,
                            kind: .element,
                            tagName: "VStack",
                            attributes: ["spacing": "12"],
                            children: [
                                FyreSubtreeNode(
                                    id: 10,
                                    kind: .element,
                                    tagName: "Text",
                                    attributes: ["id": "label-a"],
                                    children: [FyreSubtreeNode(id: 11, kind: .text, textValue: textA)]
                                ),
                                FyreSubtreeNode(
                                    id: 20,
                                    kind: .element,
                                    tagName: "ZStack",
                                    children: [
                                        FyreSubtreeNode(
                                            id: 30,
                                            kind: .element,
                                            tagName: "VStack",
                                            attributes: ["style": "frame(width: 120, height: 120).background(.red).zIndex(10)"]
                                        ),
                                        FyreSubtreeNode(
                                            id: 40,
                                            kind: .element,
                                            tagName: "VStack",
                                            attributes: ["style": "frame(width: 120, height: 120).background(.blue).zIndex(1)"]
                                        ),
                                    ]
                                ),
                                FyreSubtreeNode(
                                    id: 50,
                                    kind: .element,
                                    tagName: "Text",
                                    attributes: ["id": "label-b"],
                                    children: [FyreSubtreeNode(id: 51, kind: .text, textValue: textB)]
                                ),
                            ]
                        )
                    ]
                )
            }

            host.emitOps(tabID: session.id, ops: [.resetDocument(root: makeSameIDDoc(textA: "Alpha", textB: "Beta"))])
            #expect(await waitUntil { session.store.node(for: 10) != nil } == true)
            let initialInstanceID = try #require(session.store.node(for: 10)?.instanceID)

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let hosting = NSHostingView(
                rootView: FyreView(session: session)
                    .frame(width: 420, height: 340)
            )
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 420, height: 340),
                styleMask: [.titled, .resizable],
                backing: .buffered,
                defer: false
            )
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            hosting.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(25)

            // 1. Verify initial geometry, <Text> renderedText, and zIndex-aware hitTest.
            let initialReady = await waitUntil {
                session.geometry.isRendered(10)
                    && session.geometry.renderedText(for: 10) == "Alpha"
                    && session.geometry.renderedText(for: 50) == "Beta"
                    && session.geometry.layoutBox(for: 30) != nil
                    && session.geometry.layoutBox(for: 40) != nil
            }
            #expect(initialReady == true)

            let topRect = try #require(session.geometry.layoutBox(for: 30))
            let hitCenterX = topRect.x + topRect.width / 2.0
            let hitCenterY = topRect.y + topRect.height / 2.0
            // Node 30 (zIndex 10) must win hitTest over overlapping later sibling Node 40 (zIndex 1).
            #expect(session.geometry.hitTest(x: hitCenterX, y: hitCenterY) == 30)

            // 2. Emit a SAME-ID .resetDocument (resync) -> geometry resets then MUST re-report via new instanceID!
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: makeSameIDDoc(textA: "Alpha Resynced", textB: "Beta Resynced"))])
            await pumpMacOSRunLoop(25)

            let newInstanceID = try #require(session.store.node(for: 10)?.instanceID)
            #expect(newInstanceID != initialInstanceID)

            let resyncedGeometry = await waitUntil {
                session.geometry.isRendered(10)
                    && session.geometry.layoutBox(for: 10) != nil
                    && session.geometry.renderedText(for: 10) == "Alpha Resynced"
                    && session.geometry.renderedText(for: 50) == "Beta Resynced"
            }
            #expect(resyncedGeometry == true)

            // 3. Disappeared node must NOT resurrect as isRendered: true on subsequent geometry changes.
            window.contentView = NSView()
            await pumpMacOSRunLoop(20)
            let disappeared = await waitUntil { session.geometry.isRendered(10) == false }
            #expect(disappeared == true)

            hosting.frame = NSRect(x: 0, y: 0, width: 520, height: 420)
            hosting.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(15)
            #expect(session.geometry.isRendered(10) == false)

            await engine.shutdown()
        }
    }
    #endif

    // MARK: - P1-11 & P1-12: Attribute Control Sync, updateBinding, Sequence 0 & UInt64.max Wraparound

    @Test("setAttribute syncs controlState even when string matches pre-edit value; updateBinding syncs controlState; store sanitizes bounds (P1-11)")
    func setAttributeMatchingPreEditValueAndUpdateBindingSyncControlState() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let doc = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 10,
                    kind: .element,
                    tagName: "Toggle",
                    attributes: ["isOn": "true"],
                    controlState: .checked(true)
                ),
                FyreSubtreeNode(
                    id: 11,
                    kind: .element,
                    tagName: "Slider",
                    attributes: ["value": "50", "min": "0", "max": "100", "step": "5"],
                    controlState: .numeric(value: 50, min: 0, max: 100, step: 5)
                ),
                FyreSubtreeNode(
                    id: 12,
                    kind: .element,
                    tagName: "TextField",
                    attributes: ["value": "hello"],
                    controlState: .text(value: "hello", selectionStart: 0, selectionEnd: 5)
                ),
            ]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
        #expect(await waitUntil { session.store.node(for: 10) != nil } == true)

        let toggle = try #require(session.store.node(for: 10))
        // User optimistically toggles off locally while attribute["isOn"] is still "true".
        session.editControl(10, state: .checked(false))
        #expect(toggle.controlState == .checked(false))
        #expect(toggle.attributeValue(for: "isOn") == "true")

        let syncRevBefore = toggle.serverControlSyncRevision
        // Server rejects rollback by sending setAttribute("isOn", "true") — identical to pre-edit attribute string!
        host.emitOps(tabID: session.id, ops: [.setAttribute(nodeID: 10, name: "isOn", value: "true")])
        #expect(await waitUntil { toggle.controlState == .checked(true) } == true)
        #expect(toggle.serverControlSyncRevision != syncRevBefore)

        // updateBinding routes through FyreNodeStore and keeps controlState synchronized.
        session.updateBinding(10, attributeName: "isOn", value: "false", eventName: "change")
        #expect(toggle.attributeValue(for: "isOn") == "false")
        #expect(toggle.controlState == .checked(false))

        // Invalid numeric step/bounds and invalid text selection bounds are sanitized by FyreNodeStore.
        host.emitOps(tabID: session.id, ops: [
            .setControlState(nodeID: 11, state: .numeric(value: 25, min: 100, max: 10, step: -2)),
            .setControlState(nodeID: 12, state: .text(value: "abc", selectionStart: 10, selectionEnd: 2)),
        ])
        #expect(await waitUntil {
            session.store.node(for: 11)?.controlState == .numeric(value: 25, min: 10, max: 100, step: nil)
                && session.store.node(for: 12)?.controlState == .text(value: "abc", selectionStart: nil, selectionEnd: nil)
        } == true)

        await engine.shutdown()
    }

    @Test("FyreNodeStore.apply rejects sequence 0, handles UInt64.max -> 1 wraparound, and rejects duplicate-ID resetDocument (P1-12, P3-5)")
    func storeRejectsSequenceZeroHandlesWraparoundAndRejectsDuplicateIDReset() throws {
        let store = FyreNodeStore()
        let root1 = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [FyreSubtreeNode(id: 2, kind: .text, textValue: "V1")]
        )

        // 1. sequence == 0 is rejected unconditionally.
        #expect(
            store.apply(RenderCommit(tabID: 1, sequence: 0, ops: [.resetDocument(root: root1)]))
                == .sequenceGap(expected: 1, received: 0)
        )
        #expect(store.root == nil)
        #expect(store.lastSequence == 0)

        // 2. Apply at UInt64.max, reject 0, accept contiguous wrap to 1.
        #expect(
            store.apply(RenderCommit(tabID: 1, sequence: UInt64.max, ops: [.resetDocument(root: root1)]))
                == .applied
        )
        #expect(store.lastSequence == UInt64.max)

        #expect(
            store.apply(RenderCommit(tabID: 1, sequence: 0, ops: [.setText(nodeID: 2, text: "BadZero")]))
                == .sequenceGap(expected: 1, received: 0)
        )
        #expect(
            store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.setText(nodeID: 2, text: "Wrapped")]))
                == .applied
        )
        #expect(store.lastSequence == 1)
        #expect(store.node(for: 2)?.textValue == "Wrapped")

        // 3. Wrap-aware resetDocument: UInt64.max - 1 -> 2 is fresh; stale UInt64.max after 2 is rejected.
        let root2 = FyreSubtreeNode(id: 10, kind: .document, children: [FyreSubtreeNode(id: 11, kind: .text, textValue: "MaxMinus1")])
        #expect(store.apply(RenderCommit(tabID: 1, sequence: UInt64.max - 1, ops: [.resetDocument(root: root2)])) == .sequenceGap(expected: 2, received: UInt64.max - 1))

        let freshStore = FyreNodeStore()
        #expect(freshStore.apply(RenderCommit(tabID: 1, sequence: UInt64.max - 1, ops: [.resetDocument(root: root2)])) == .applied)
        let root3 = FyreSubtreeNode(id: 20, kind: .document, children: [FyreSubtreeNode(id: 21, kind: .text, textValue: "PostWrap")])
        #expect(freshStore.apply(RenderCommit(tabID: 1, sequence: 2, ops: [.resetDocument(root: root3)])) == .applied)
        #expect(freshStore.lastSequence == 2)
        #expect(freshStore.node(for: 21)?.textValue == "PostWrap")

        // Stale reset behind wrap boundary (UInt64.max when lastSequence == 2) must be rejected.
        #expect(
            freshStore.apply(RenderCommit(tabID: 1, sequence: UInt64.max, ops: [.resetDocument(root: root1)]))
                == .sequenceGap(expected: 3, received: UInt64.max)
        )
        #expect(freshStore.root?.id == 20)

        // 4. resetDocument with duplicate node IDs is rejected without clobbering live tree (P3-5).
        let duplicateDoc = FyreSubtreeNode(
            id: 50,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 51, kind: .element, tagName: "Text"),
                FyreSubtreeNode(id: 51, kind: .element, tagName: "Text"),
            ]
        )
        #expect(freshStore.apply(RenderCommit(tabID: 1, sequence: 3, ops: [.resetDocument(root: duplicateDoc)])) == .applied)
        #expect(freshStore.root?.id == 20)
        #expect(freshStore.node(for: 50) == nil)
    }

    // MARK: - P1-13 & P1-14: Dropped Dialog Dismissal & Request-ID-Keyed Dialog Promotion

    @Test("Dropped .dialog events on unknown tab, cancelled openTab, and shutdown all receive .dismissed (P1-13)")
    func droppedDialogEventsReceiveDismissedResponses() async throws {
        // 1. Unknown / closed tab dialog event routed by FyreEngine gets .dismissed.
        let host1 = ProgrammaticMockHost()
        let engine1 = FyreEngine(host: host1, registry: .standard())
        try await engine1.start()
        let tempTab = try await host1.createTab(initialURL: nil, geometry: GeometrySnapshot())
        host1.emitDialog(FyreDialogRequest(id: 401, tabID: tempTab, kind: .alert(message: "Orphan")))

        let orphanDismissed = await waitUntil {
            host1.recordedDialogResponses.contains(.init(requestID: 401, response: .dismissed))
        }
        #expect(orphanDismissed == true)
        await engine1.shutdown()

        // 2. Cancelled openTab with buffered dialog responds .dismissed and closes tab.
        let host2 = AuditGatedHost()
        let engine2 = FyreEngine(host: host2, registry: .standard())
        try await engine2.start()

        host2.blockCreateTab()
        host2.emitDialogDuringNextCreateTab(requestID: 501)
        let openTask = Task { try await engine2.openTab() }
        await host2.waitUntilCreateTabEntered()
        // Allow delegateBridge to drain `.dialog(501)` into `pendingEventsByTab` before cancelling.
        await Task.yield()
        await Task.yield()

        openTask.cancel()
        host2.releaseCreateTab()
        var caughtCancel = false
        do {
            _ = try await openTask.value
        } catch is CancellationError {
            caughtCancel = true
        }
        #expect(caughtCancel == true)
        let cancelCleaned = await waitUntil {
            host2.openTabs.isEmpty
                && host2.recordedDialogResponses.contains(.init(requestID: 501, response: .dismissed))
        }
        #expect(cancelCleaned == true)
        await engine2.shutdown()

        // 3. engine.shutdown() dismisses active and queued dialogs.
        let host3 = ProgrammaticMockHost()
        let engine3 = FyreEngine(host: host3, registry: .standard())
        let session3 = try await engine3.openTab()
        host3.emitDialog(FyreDialogRequest(id: 601, tabID: session3.id, kind: .alert(message: "A")))
        host3.emitDialog(FyreDialogRequest(id: 602, tabID: session3.id, kind: .confirm(message: "B")))
        #expect(await waitUntil { session3.activeDialog?.id == 601 && session3.pendingDialogCount == 1 } == true)

        await engine3.shutdown()
        #expect(host3.recordedDialogResponses.contains(.init(requestID: 601, response: .dismissed)))
        #expect(host3.recordedDialogResponses.contains(.init(requestID: 602, response: .dismissed)))
    }

    @Test("respondToDialog(requestID:response:) ignores stale D1 dismissal after D2 promotes and pendingDialogCount is @Observable (P1-14, P3-5)")
    func requestIDKeyedDialogResponsePreventsStaleDismissalOfPromotedDialog() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()
        session.dialogPromotionDelay = .milliseconds(20)

        let pendingCountChanged = AuditObservationFlag()
        withObservationTracking {
            _ = session.pendingDialogCount
        } onChange: {
            pendingCountChanged.mark()
        }

        let d1 = FyreDialogRequest(id: 201, tabID: session.id, kind: .alert(message: "Dialog 1"))
        let d2 = FyreDialogRequest(id: 202, tabID: session.id, kind: .prompt(message: "Dialog 2", defaultText: "Init"))
        host.emitDialog(d1)
        host.emitDialog(d2)

        #expect(await waitUntil { session.activeDialog == d1 && session.pendingDialogCount == 1 } == true)
        #expect(pendingCountChanged.value == true)

        // Respond to D1 by ID and wait for D2 to promote.
        session.respondToDialog(requestID: 201, response: .accepted(text: nil))
        #expect(session.activeDialog == nil)
        #expect(await waitUntil { session.activeDialog == d2 && session.pendingDialogCount == 0 } == true)

        // Late SwiftUI dismissal binding for D1 must be ignored and must NOT dismiss promoted D2.
        session.respondToDialog(requestID: 201, response: .dismissed)
        #expect(session.activeDialog == d2)

        // Respond to D2 cleanly.
        session.respondToDialog(requestID: 202, response: .accepted(text: "Confirmed"))
        #expect(session.activeDialog == nil)

        #expect(await waitUntil { host.recordedDialogResponses.count == 2 } == true)
        #expect(host.recordedDialogResponses == [
            .init(requestID: 201, response: .accepted(text: nil)),
            .init(requestID: 202, response: .accepted(text: "Confirmed")),
        ])

        await engine.shutdown()
    }

    // MARK: - P1-15: StackEntry Identity, Empty entryKey Reuse, Backward Modal & pendingOutgoingSnapshot

    @Test("StackEntry identity ignores mutable url/title, empty entryKey reuses existing ID, and backward .committed to sheet trims path (P1-15)")
    func stackEntryIdentityEmptyKeyReuseAndBackwardSheetTrim() throws {
        let urlA = try #require(URL(string: "https://fyre.local/a"))
        let urlB = try #require(URL(string: "https://fyre.local/b"))
        let urlC = try #require(URL(string: "https://fyre.local/c"))

        // 1. StackEntry equality & hashing use only stable `id`.
        let entry1 = NavigationCoordinator.StackEntry(id: "stable-1", entryIndex: 1, url: urlA, title: "Old", presentationHint: .push)
        let entry2 = NavigationCoordinator.StackEntry(id: "stable-1", entryIndex: 1, url: urlB, title: "New", presentationHint: .replace)
        let entryOther = NavigationCoordinator.StackEntry(id: "stable-2", entryIndex: 1, url: urlA, title: "Old", presentationHint: .push)
        #expect(entry1 == entry2)
        #expect(entry1.hashValue == entry2.hashValue)
        #expect(entry1 != entryOther)

        // 2. Empty entryKey reuses matching entryIndex ID on backward traversal and replace.
        let coordinator = NavigationCoordinator()
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: urlA, title: "A", entryIndex: 0, entryKey: ""),
            currentRoot: nil
        )
        let rootID = try #require(coordinator.rootEntry?.id)
        #expect(!rootID.isEmpty)

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .sameDocumentPush, url: urlB, title: "B", entryIndex: 1, entryKey: ""),
            currentRoot: nil
        )
        let pushedID = try #require(coordinator.path.last?.id)
        #expect(pushedID != rootID)

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .sameDocumentTraverse, url: urlA, title: "A", entryIndex: 0, entryKey: ""),
            currentRoot: nil
        )
        #expect(coordinator.path.isEmpty)
        #expect(coordinator.rootEntry?.id == rootID)

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .sameDocumentReplace, url: urlC, title: "C", entryIndex: 0, entryKey: ""),
            currentRoot: nil
        )
        #expect(coordinator.rootEntry?.id == rootID)
        #expect(coordinator.rootEntry?.url == urlC)
        #expect(coordinator.rootEntry?.title == "C")

        // 3. Backward .committed returning to an earlier .sheet trims newer path entries first.
        let modalCoord = NavigationCoordinator()
        modalCoord.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: urlA, entryIndex: 0, entryKey: "k0"),
            currentRoot: nil
        )
        modalCoord.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: urlB, entryIndex: 1, entryKey: "k1", presentationHint: .sheet),
            currentRoot: nil
        )
        modalCoord.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: urlC, entryIndex: 2, entryKey: "k2", presentationHint: .push),
            currentRoot: nil
        )
        #expect(modalCoord.path.map(\.id) == ["k2"])
        #expect(modalCoord.activeSheet == nil)

        modalCoord.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: urlB, entryIndex: 1, entryKey: "k1", presentationHint: .sheet),
            currentRoot: nil
        )
        #expect(modalCoord.path.isEmpty)
        #expect(modalCoord.activeSheet?.id == "k1")
        #expect(modalCoord.currentEntryIndex == 1)
    }

    @Test("pendingOutgoingSnapshot is skipped on resync reset and cleared on navigation failure (P1-15)")
    func pendingOutgoingSnapshotSkippedOnResyncAndClearedOnFailure() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host, registry: .standard())
            let session = try await engine.openTab()

            let url0 = try #require(URL(string: "https://fyre.local/p0"))
            let url1 = try #require(URL(string: "https://fyre.local/p1"))
            let url2 = try #require(URL(string: "https://fyre.local/p2"))
            let badURL = try #require(URL(string: "https://fyre.local/broken"))

            // 1. Load initial page 0 ("Pre-Gap").
            let preGapRoot = FyreSubtreeNode(id: 1, kind: .document, children: [FyreSubtreeNode(id: 2, kind: .text, textValue: "Pre-Gap")])
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: preGapRoot)], sequence: 1)
            host.emitNavigation(FyreNavigationEvent(tabID: session.id, kind: .committed, url: url0, entryIndex: 0, entryKey: "k0"))
            #expect(await waitUntil { session.navigation.rootEntry?.id == "k0" } == true)

            // Trigger sequence gap -> sets awaitingResyncReset = true.
            host.emitOps(tabID: session.id, ops: [.setText(nodeID: 2, text: "Skipped")], sequence: 5)
            #expect(await waitUntil { host.resyncRequestCount == 1 } == true)

            // Resync resetDocument arrives (seq 6) with "Post-Resync" — must NOT stash "Pre-Gap" in pendingOutgoingSnapshot!
            let resyncRoot = FyreSubtreeNode(id: 10, kind: .document, children: [FyreSubtreeNode(id: 11, kind: .text, textValue: "Post-Resync")])
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: resyncRoot)], sequence: 6)
            #expect(await waitUntil { session.store.lastSequence == 6 } == true)

            // Subsequent push to k1 captures live "Post-Resync" root rather than stale "Pre-Gap".
            host.emitNavigation(FyreNavigationEvent(tabID: session.id, kind: .sameDocumentPush, url: url1, entryIndex: 1, entryKey: "k1"))
            #expect(await waitUntil { session.navigation.path.last?.id == "k1" } == true)
            #expect(session.navigation.snapshot(for: "k0")?.toFyreNode().textContent == "Post-Resync")

            // 2. Capture pendingOutgoingSnapshot via resetDocument, then emit navigationFailure -> must clear it!
            let page1Root = FyreSubtreeNode(id: 20, kind: .document, children: [FyreSubtreeNode(id: 21, kind: .text, textValue: "Before-Failure")])
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: page1Root)], sequence: 7)
            #expect(await waitUntil { session.store.lastSequence == 7 } == true)
            host.emitNavigationFailure(tabID: session.id, url: badURL, errorDescription: "500 Server Error")
            #expect(await waitUntil { session.lastNavigationError == "500 Server Error" } == true)

            // Mutate live DOM to "After-Failure", then push k2 -> snapshot for k1 must reflect "After-Failure"!
            host.emitOps(tabID: session.id, ops: [.setText(nodeID: 21, text: "After-Failure")], sequence: 8)
            host.emitNavigation(FyreNavigationEvent(tabID: session.id, kind: .sameDocumentPush, url: url2, entryIndex: 2, entryKey: "k2"))
            #expect(await waitUntil { session.navigation.path.last?.id == "k2" } == true)
            #expect(session.navigation.snapshot(for: "k1")?.toFyreNode().textContent == "After-Failure")

            await engine.shutdown()
        }
    }

    // MARK: - P3-4: Ordered Preferences & Memory Pressure Maintenance Queue

    @Test("FyreEngine.setPreferences and handleMemoryPressure deliver to host in strict FIFO order (P3-4)")
    func enginePreferencesAndMemoryPressureExecuteFIFO() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        try await engine.start()

        let light = FyreUserPreferences(colorScheme: .light, reducedMotion: false, highContrast: false)
        let dark = FyreUserPreferences(colorScheme: .dark, reducedMotion: true, highContrast: false)
        let darkHighContrast = FyreUserPreferences(colorScheme: .dark, reducedMotion: true, highContrast: true)

        engine.setPreferences(light)
        engine.handleMemoryPressure(.warning)
        engine.setPreferences(dark)
        engine.handleMemoryPressure(.critical)
        engine.setPreferences(darkHighContrast)

        let delivered = await waitUntil {
            host.preferencesHistory.count == 3 && host.memoryPressureEvents.count == 2
        }
        #expect(delivered == true)
        #expect(host.preferencesHistory == [light, dark, darkHighContrast])
        #expect(host.memoryPressureEvents == [.warning, .critical])

        await engine.shutdown()
    }

    // MARK: - P3-16: Live ScrollView Geometry Reporting

    #if os(macOS)
    @Test("Live ScrollView reports content/viewport scroll geometry into GeometrySnapshot (P3-16)")
    func liveScrollViewReportsGeometryMetrics() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = LocalVMLMockHost()
            var rows = ""
            for i in 1...20 {
                rows += #"<Text style="frame(maxWidth: .infinity, height: 50)">Row \#(i)</Text>"#
            }
            host.registerRoute(
                "/scroll",
                vml: #"<ScrollView id="live-scroll"><VStack spacing="8">\#(rows)</VStack></ScrollView>"#
            )

            let engine = FyreEngine(host: host, registry: .standard())
            let url = try #require(URL(string: "https://fyre.local/scroll"))
            let session = try await engine.openTab(url: url)
            #expect(await waitUntil { session.store.root != nil } == true)

            @MainActor
            func findElement(id explicitID: String, in node: FyreNode) -> FyreNode? {
                if node.explicitID == explicitID { return node }
                for child in node.children {
                    if let found = findElement(id: explicitID, in: child) { return found }
                }
                return nil
            }
            let root = try #require(session.store.root)
            let scrollNode = try #require(findElement(id: "live-scroll", in: root))

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let hosting = NSHostingView(
                rootView: FyreView(session: session)
                    .frame(width: 320, height: 200)
            )
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 320, height: 200),
                styleMask: [.titled, .resizable],
                backing: .buffered,
                defer: false
            )
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            hosting.layoutSubtreeIfNeeded()
            await pumpMacOSRunLoop(25)

            let gotScrollMetrics = await waitUntil {
                guard let metrics = session.geometry.scrollPosition(for: scrollNode.id) else {
                    return false
                }
                return metrics.viewportHeight > 0 && metrics.contentHeight > metrics.viewportHeight
            }
            #expect(gotScrollMetrics == true)

            let metrics = try #require(session.geometry.scrollPosition(for: scrollNode.id))
            #expect(metrics.viewportWidth > 0)
            #expect(metrics.viewportHeight > 0)
            #expect(metrics.contentHeight > metrics.viewportHeight)
            #expect(metrics.offsetX.isFinite)
            #expect(metrics.offsetY.isFinite)

            await engine.shutdown()
        }
    }
    #endif
}
