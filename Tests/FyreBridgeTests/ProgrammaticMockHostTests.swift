import Foundation
import Synchronization
import Testing
@testable import FyreBridge

private final class SpyHostDelegate: FyreHostDelegate, Sendable {
    struct ConsoleMessage: Sendable, Equatable {
        let level: FyreConsoleLevel
        let message: String
    }

    struct NavigationFailure: Sendable, Equatable {
        let tabID: FyreTabID
        let url: URL
        let errorDescription: String
    }

    private struct State: Sendable {
        var commits: [RenderCommit] = []
        var navigations: [FyreNavigationEvent] = []
        var dialogs: [FyreDialogRequest] = []
        var consoleMessages: [ConsoleMessage] = []
        var navigationFailures: [NavigationFailure] = []
    }

    private let state = Mutex(State())

    var commits: [RenderCommit] { state.withLock { $0.commits } }
    var navigations: [FyreNavigationEvent] { state.withLock { $0.navigations } }
    var dialogs: [FyreDialogRequest] { state.withLock { $0.dialogs } }
    var consoleMessages: [ConsoleMessage] { state.withLock { $0.consoleMessages } }
    var navigationFailures: [NavigationFailure] { state.withLock { $0.navigationFailures } }

    func hostDidEmitCommit(_ commit: RenderCommit) {
        state.withLock { $0.commits.append(commit) }
    }

    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
        state.withLock { $0.navigations.append(event) }
    }

    func hostDidRequestDialog(_ request: FyreDialogRequest) {
        state.withLock { $0.dialogs.append(request) }
    }

    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {
        state.withLock { $0.consoleMessages.append(ConsoleMessage(level: level, message: message)) }
    }

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        state.withLock {
            $0.navigationFailures.append(
                NavigationFailure(tabID: tabID, url: url, errorDescription: errorDescription)
            )
        }
    }
}

private struct MockClipboardCapability: FyreClipboardCapability {
    let capabilityID = "clipboard"
    func readString() async -> String? { "copied" }
    func writeString(_ value: String) async -> Bool { true }
}

private struct MockHapticsCapability: FyreHapticsCapability {
    let capabilityID = "haptics"
    func trigger(kind: String) async {}
}

@Suite("ProgrammaticMockHost Tests")
struct ProgrammaticMockHostTests {
    @Test("Tab lifecycle, geometry tracking, and shutdown")
    func tabLifecycle() async throws {
        let host = ProgrammaticMockHost()
        try await host.start()
        #expect(host.isStarted == true)

        let geom1 = GeometrySnapshot()
        let geom2 = GeometrySnapshot()
        let url1 = try #require(URL(string: "https://example.com/one"))

        let tab1 = try await host.createTab(initialURL: url1, geometry: geom1)
        let tab2 = try await host.createTab(initialURL: nil, geometry: geom2)

        #expect(tab1 != tab2)
        #expect(host.openTabs == [tab1, tab2])
        #expect(host.initialURL(for: tab1) == url1)
        #expect(host.initialURL(for: tab2) == nil)
        #expect(host.geometrySnapshot(for: tab1) === geom1)
        #expect(host.geometrySnapshot(for: tab2) === geom2)

        await host.closeTab(tab1)
        #expect(host.openTabs == [tab2])
        #expect(host.geometrySnapshot(for: tab1) == nil)

        await host.shutdown()
        #expect(host.isStarted == false)
        #expect(host.isShutdown == true)
        #expect(host.openTabs.isEmpty)
        #expect(host.geometrySnapshot(for: tab2) == nil)
    }

    @Test("Commit, navigation, dialog, console, and failure emission to delegate")
    func delegateEmissions() async throws {
        let host = ProgrammaticMockHost()
        let delegate = SpyHostDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let root = FyreSubtreeNode(id: 1, kind: .document, children: [
            FyreSubtreeNode(id: 2, kind: .element, tagName: "Text", children: [
                FyreSubtreeNode(id: 3, kind: .text, textValue: "Hello")
            ])
        ])
        let firstCommit = host.emitOps(tabID: tabID, ops: [.resetDocument(root: root)])
        #expect(firstCommit.sequence == 1)

        let secondCommit = host.emitOps(tabID: tabID, ops: [.setText(nodeID: 3, text: "Updated")])
        #expect(secondCommit.sequence == 2)

        let explicitCommit = RenderCommit(
            tabID: tabID,
            sequence: 10,
            timestampNanoseconds: 123_456,
            ops: [.setFocus(nodeID: 2)]
        )
        host.emitCommit(explicitCommit)

        let nextAuto = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: nil)])
        #expect(nextAuto.sequence == 11)
        #expect(delegate.commits.count == 4)
        #expect(delegate.commits[2] == explicitCommit)

        let navURL = try #require(URL(string: "https://example.com/profile"))
        let navEvent = FyreNavigationEvent(
            tabID: tabID,
            kind: .committed,
            url: navURL,
            title: "Profile",
            entryIndex: 0,
            entryKey: "key-0",
            presentationHint: .push
        )
        host.emitNavigation(navEvent)
        #expect(delegate.navigations == [navEvent])

        let dialog = FyreDialogRequest(id: 42, tabID: tabID, kind: .confirm(message: "Delete item?"))
        host.emitDialog(dialog)
        #expect(delegate.dialogs == [dialog])

        host.emitConsole(level: .warning, message: "Deprecated attribute")
        #expect(delegate.consoleMessages == [.init(level: .warning, message: "Deprecated attribute")])

        host.emitNavigationFailure(tabID: tabID, url: navURL, errorDescription: "Offline")
        #expect(delegate.navigationFailures == [
            .init(tabID: tabID, url: navURL, errorDescription: "Offline")
        ])
    }

    @Test("Recording of inputs, navigations, dialogs, preferences, capabilities, and resetRecordings")
    func recordingsAndReset() async throws {
        let host = ProgrammaticMockHost()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let dest = try #require(URL(string: "https://example.com/settings"))

        await host.navigate(tabID: tabID, url: dest)
        await host.reload(tabID: tabID)
        await host.goBack(tabID: tabID)
        await host.goForward(tabID: tabID)

        #expect(host.recordedNavigations == [
            .init(tabID: tabID, action: .navigate(url: dest)),
            .init(tabID: tabID, action: .reload),
            .init(tabID: tabID, action: .goBack),
            .init(tabID: tabID, action: .goForward),
        ])

        let input1 = FyreInputEvent.activate(nodeID: 5)
        let input2 = FyreInputEvent.editControl(nodeID: 6, state: .text(value: "abc", selectionStart: 3, selectionEnd: 3))
        let input3 = FyreInputEvent.key(nodeID: 6, key: "Enter", code: "Enter", isDown: true, modifiers: [.command, .shift])
        await host.dispatchInput(tabID: tabID, event: input1)
        await host.dispatchInput(tabID: tabID, event: input2)
        await host.dispatchInput(tabID: tabID, event: input3)

        #expect(host.recordedInputs == [
            .init(tabID: tabID, event: input1),
            .init(tabID: tabID, event: input2),
            .init(tabID: tabID, event: input3),
        ])

        await host.respondToDialog(requestID: 9, response: .accepted(text: "Confirmed"))
        await host.respondToDialog(requestID: 10, response: .dismissed)
        #expect(host.recordedDialogResponses == [
            .init(requestID: 9, response: .accepted(text: "Confirmed")),
            .init(requestID: 10, response: .dismissed),
        ])

        await host.requestResync(tabID: tabID)
        await host.requestResync(tabID: tabID)
        #expect(host.resyncRequestCount == 2)

        await host.notifyLayoutUpdated(tabID: tabID)
        #expect(host.layoutUpdateCount == 1)

        await host.setVisibility(tabID: tabID, visible: false)
        #expect(host.visibility(for: tabID) == false)

        let vp = FyreViewportMetrics(width: 393, height: 852, scaleFactor: 3, refreshRateHz: 120)
        await host.setViewport(tabID: tabID, metrics: vp)
        #expect(host.viewport(for: tabID) == vp)

        let cssEnv = FyreCSSEnv(safeAreaTop: 59, safeAreaBottom: 34, keyboardInsetBottom: 300, preferredTextScale: 1.2)
        await host.setCSSEnv(tabID: tabID, env: cssEnv)
        #expect(host.cssEnv(for: tabID) == cssEnv)

        let darkPrefs = FyreUserPreferences(colorScheme: .dark, reducedMotion: true, highContrast: false)
        await host.setPreferences(darkPrefs)
        #expect(host.preferencesHistory == [darkPrefs])

        await host.notifyMemoryPressure(.warning)
        await host.notifyMemoryPressure(.critical)
        #expect(host.memoryPressureEvents == [.warning, .critical])

        await host.flushStorage()
        #expect(host.flushStorageCount == 1)

        let clipboard = MockClipboardCapability()
        let haptics = MockHapticsCapability()
        await host.registerCapability(clipboard)
        await host.registerCapability(haptics)
        #expect(Set(host.registeredCapabilities.keys) == ["clipboard", "haptics"])
        await host.unregisterCapability(id: "clipboard")
        #expect(Array(host.registeredCapabilities.keys) == ["haptics"])

        host.resetRecordings()
        #expect(host.recordedInputs.isEmpty)
        #expect(host.recordedNavigations.isEmpty)
        #expect(host.recordedDialogResponses.isEmpty)
        #expect(host.resyncRequestCount == 0)
        #expect(host.layoutUpdateCount == 0)
        #expect(host.preferencesHistory.isEmpty)
        #expect(host.memoryPressureEvents.isEmpty)
        #expect(host.flushStorageCount == 0)
        // Tabs and capabilities survive resetRecordings.
        #expect(host.openTabs == [tabID])
        #expect(Array(host.registeredCapabilities.keys) == ["haptics"])
    }

    @Test("Delegate reference is held weakly")
    func weakDelegateReference() {
        let host = ProgrammaticMockHost()
        do {
            let ephemeralDelegate = SpyHostDelegate()
            host.delegate = ephemeralDelegate
            #expect(host.delegate != nil)
        }
        #expect(host.delegate == nil)
    }

    @Test("Concurrent emitOps and re-entrant delegate callbacks deliver strictly FIFO without deadlock")
    func fifoOrderingAndReentrantDelivery() async throws {
        final class ReentrantDelegate: FyreHostDelegate, Sendable {
            enum Event: Sendable, Equatable {
                case commit(UInt64)
                case console(String)
            }

            private struct State: Sendable {
                var events: [Event] = []
                var activeDepth: Int = 0
                var maxActiveDepth: Int = 0
                var triggeredReentrant: Bool = false
            }

            let host: ProgrammaticMockHost
            let tabID: FyreTabID
            private let state = Mutex(State())

            init(host: ProgrammaticMockHost, tabID: FyreTabID) {
                self.host = host
                self.tabID = tabID
            }

            var events: [Event] { state.withLock { $0.events } }
            var maxActiveDepth: Int { state.withLock { $0.maxActiveDepth } }

            func hostDidEmitCommit(_ commit: RenderCommit) {
                let shouldTrigger = state.withLock { state -> Bool in
                    state.activeDepth += 1
                    state.maxActiveDepth = max(state.maxActiveDepth, state.activeDepth)
                    state.events.append(.commit(commit.sequence))
                    if !state.triggeredReentrant && commit.sequence == 1 {
                        state.triggeredReentrant = true
                        return true
                    }
                    return false
                }
                if shouldTrigger {
                    host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 2)])
                    host.emitConsole(level: .info, message: "reentrant")
                }
                state.withLock { $0.activeDepth -= 1 }
            }

            func hostDidEmitNavigation(_ event: FyreNavigationEvent) {}
            func hostDidRequestDialog(_ request: FyreDialogRequest) {}

            func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {
                state.withLock { state in
                    state.activeDepth += 1
                    state.maxActiveDepth = max(state.maxActiveDepth, state.activeDepth)
                    state.events.append(.console(message))
                    state.activeDepth -= 1
                }
            }

            func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {}
        }

        // 1. Re-entrant callback must not nest or deadlock, and must preserve FIFO order.
        let reentrantHost = ProgrammaticMockHost()
        let reentrantTab = try await reentrantHost.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let reentrantDelegate = ReentrantDelegate(host: reentrantHost, tabID: reentrantTab)
        reentrantHost.delegate = reentrantDelegate

        reentrantHost.emitOps(tabID: reentrantTab, ops: [.setFocus(nodeID: 1)])
        #expect(reentrantDelegate.maxActiveDepth == 1)
        #expect(reentrantDelegate.events == [.commit(1), .commit(2), .console("reentrant")])

        // 2. Concurrent multi-task emitOps must deliver strictly monotonic sequences in FIFO order.
        let host = ProgrammaticMockHost()
        let spy = SpyHostDelegate()
        host.delegate = spy
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for step in 0..<50 {
                        host.emitOps(tabID: tabID, ops: [.setText(nodeID: FyreNodeID(worker * 100 + step), text: "v\(step)")])
                    }
                }
            }
        }

        let deliveredSequences = spy.commits.map(\.sequence)
        #expect(deliveredSequences.count == 400)
        #expect(deliveredSequences == Array(UInt64(1)...UInt64(400)))
    }

    @Test("Sequence wraparound past UInt64.max never emits sequence 0")
    func sequenceWraparoundSkipsZero() async throws {
        let host = ProgrammaticMockHost()
        let delegate = SpyHostDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let nearMax = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 1)], sequence: UInt64.max - 1)
        #expect(nearMax.sequence == UInt64.max - 1)

        let atMax = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 2)])
        #expect(atMax.sequence == UInt64.max)

        let wrapped = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 3)])
        #expect(wrapped.sequence == 1)

        host.emitCommit(RenderCommit(tabID: tabID, sequence: UInt64.max, ops: [.setFocus(nodeID: 4)]))
        let afterMaxCommit = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 5)])
        #expect(afterMaxCommit.sequence == 1)
        #expect(delegate.commits.allSatisfy { $0.sequence != 0 })
    }

    @Test("Post-shutdown rejection, restart via start(), closed-tab guards, and capability cleanup")
    func shutdownAndClosedTabSafety() async throws {
        let host = ProgrammaticMockHost()
        let delegate = SpyHostDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        await host.registerCapability(MockClipboardCapability())
        #expect(host.registeredCapabilities.count == 1)

        // Close tab -> subsequent per-tab mutations and emissions are no-ops.
        await host.closeTab(tabID)
        await host.setVisibility(tabID: tabID, visible: false)
        await host.setViewport(tabID: tabID, metrics: FyreViewportMetrics(width: 100, height: 200))
        await host.setCSSEnv(tabID: tabID, env: FyreCSSEnv(safeAreaTop: 44))
        #expect(host.visibility(for: tabID) == nil)
        #expect(host.viewport(for: tabID) == nil)
        #expect(host.cssEnv(for: tabID) == nil)

        host.emitCommit(RenderCommit(tabID: tabID, sequence: 1, ops: [.setFocus(nodeID: 1)]))
        let dropped = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 1)])
        #expect(dropped.sequence == 0)
        #expect(delegate.commits.isEmpty)

        // Unknown tab IDs are also ignored.
        await host.setVisibility(tabID: 999_999, visible: true)
        #expect(host.visibility(for: 999_999) == nil)
        host.emitCommit(RenderCommit(tabID: 999_999, sequence: 1, ops: [.setFocus(nodeID: 1)]))
        #expect(delegate.commits.isEmpty)

        // Shutdown clears registeredCapabilities and rejects createTab until start() is called again.
        await host.shutdown()
        #expect(host.isShutdown == true)
        #expect(host.registeredCapabilities.isEmpty)

        await #expect(throws: ProgrammaticMockHostError.hostShutDown) {
            _ = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        }

        // Restarting via start() re-enables tab creation.
        try await host.start()
        #expect(host.isShutdown == false)
        #expect(host.isStarted == true)
        let restartedTab = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let commit = host.emitOps(tabID: restartedTab, ops: [.setFocus(nodeID: 1)])
        #expect(commit.sequence == 1)
        #expect(delegate.commits.count == 1)
    }

    @Test("Default FyreEngineHost.goHistory dispatches sequential goBack and goForward actions")
    func defaultGoHistoryImplementation() async throws {
        let host = ProgrammaticMockHost()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        await host.goHistory(tabID: tabID, delta: 0)
        #expect(host.recordedNavigations.isEmpty)

        await host.goHistory(tabID: tabID, delta: -3)
        await host.goHistory(tabID: tabID, delta: 2)

        #expect(host.recordedNavigations == [
            .init(tabID: tabID, action: .goBack),
            .init(tabID: tabID, action: .goBack),
            .init(tabID: tabID, action: .goBack),
            .init(tabID: tabID, action: .goForward),
            .init(tabID: tabID, action: .goForward),
        ])
    }

    @Test("Re-entrant capabilityID getter and deinit do not deadlock ProgrammaticMockHost Mutex (P0-5)")
    func reentrantCapabilityGetterAndDeinitNeverDeadlock() async throws {
        final class AtomicCounterBox: Sendable {
            private let storage = Mutex<Int>(0)
            var value: Int { storage.withLock { $0 } }
            func increment() { storage.withLock { $0 += 1 } }
        }

        final class ReentrantCapability: FyreCapabilityProvider, Sendable {
            private let id: String
            private let host: ProgrammaticMockHost
            private let getterReentries: AtomicCounterBox
            private let deinitReentries: AtomicCounterBox

            init(
                id: String,
                host: ProgrammaticMockHost,
                getterReentries: AtomicCounterBox,
                deinitReentries: AtomicCounterBox
            ) {
                self.id = id
                self.host = host
                self.getterReentries = getterReentries
                self.deinitReentries = deinitReentries
            }

            var capabilityID: String {
                // Re-enter the host Mutex synchronously from the property getter.
                _ = host.isStarted
                host.emitConsole(level: .debug, message: "getter-\(id)")
                getterReentries.increment()
                return id
            }

            deinit {
                // Re-enter the host Mutex synchronously from deinit when evicted or shut down.
                _ = host.isShutdown
                host.emitConsole(level: .debug, message: "deinit-\(id)")
                deinitReentries.increment()
            }
        }

        let host = ProgrammaticMockHost()
        let delegate = SpyHostDelegate()
        host.delegate = delegate
        try await host.start()

        let getterCount = AtomicCounterBox()
        let deinitCount = AtomicCounterBox()

        do {
            let cap1 = ReentrantCapability(id: "reentrant", host: host, getterReentries: getterCount, deinitReentries: deinitCount)
            await host.registerCapability(cap1)
            // Replacing with same ID evicts cap1; cap1.deinit must run outside state.withLock.
            let cap2 = ReentrantCapability(id: "reentrant", host: host, getterReentries: getterCount, deinitReentries: deinitCount)
            await host.registerCapability(cap2)
        }
        #expect(deinitCount.value == 1)

        // Unregistering evicts cap2; cap2.deinit must run outside state.withLock.
        await host.unregisterCapability(id: "reentrant")
        #expect(deinitCount.value == 2)

        do {
            let cap3 = ReentrantCapability(id: "shutdown-cap", host: host, getterReentries: getterCount, deinitReentries: deinitCount)
            await host.registerCapability(cap3)
        }
        // Shutdown evicts cap3; cap3.deinit must run outside state.withLock.
        await host.shutdown()
        #expect(getterCount.value == 3)
        #expect(deinitCount.value == 3)
    }

    @Test("Default goHistory handles Int.min, Int.max, huge deltas safely with 1,024-step cap and stops on cancellation (P0-10)")
    func defaultGoHistoryHandlesExtremesAndCancellation() async throws {
        let host = ProgrammaticMockHost()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        // Int.min must NOT trap on abs(Int.min) or hang indefinitely; capped at 1,024 steps.
        await host.goHistory(tabID: tabID, delta: Int.min)
        #expect(host.recordedNavigations.count == 1_024)
        #expect(host.recordedNavigations.allSatisfy { $0.action == .goBack })

        host.resetRecordings()
        await host.goHistory(tabID: tabID, delta: Int.max)
        #expect(host.recordedNavigations.count == 1_024)
        #expect(host.recordedNavigations.allSatisfy { $0.action == .goForward })

        // Pre-cancelled task executes 0 steps.
        host.resetRecordings()
        let preCancelled = Task {
            await withTaskCancellationHandler {
                while !Task.isCancelled {
                    await Task.yield()
                }
                await host.goHistory(tabID: tabID, delta: -500)
            } onCancel: {}
        }
        preCancelled.cancel()
        await preCancelled.value
        #expect(host.recordedNavigations.isEmpty)

        // Mid-loop cancellation stops traversal promptly.
        final class SelfCancellingHost: FyreEngineHost, Sendable {
            private struct State: Sendable {
                var goBackCount: Int = 0
                var taskToCancel: Task<Void, Never>?
            }
            private let inner = ProgrammaticMockHost()
            private let state = Mutex(State())

            var delegate: (any FyreHostDelegate)? {
                get { inner.delegate }
                set { inner.delegate = newValue }
            }
            var goBackCount: Int { state.withLock { $0.goBackCount } }

            func setTaskToCancel(_ task: Task<Void, Never>) {
                state.withLock { $0.taskToCancel = task }
            }

            func start() async throws { try await inner.start() }
            func shutdown() async { await inner.shutdown() }
            func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
                try await inner.createTab(initialURL: initialURL, geometry: geometry)
            }
            func closeTab(_ tabID: FyreTabID) async { await inner.closeTab(tabID) }
            func navigate(tabID: FyreTabID, url: URL) async { await inner.navigate(tabID: tabID, url: url) }
            func reload(tabID: FyreTabID) async { await inner.reload(tabID: tabID) }
            func goBack(tabID: FyreTabID) async {
                let taskToCancel = state.withLock { s -> Task<Void, Never>? in
                    s.goBackCount += 1
                    return s.goBackCount >= 3 ? s.taskToCancel : nil
                }
                taskToCancel?.cancel()
                await Task.yield()
            }
            func goForward(tabID: FyreTabID) async {}
            func requestResync(tabID: FyreTabID) async {}
            func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {}
            func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async {}
            func notifyLayoutUpdated(tabID: FyreTabID) async {}
            func setVisibility(tabID: FyreTabID, visible: Bool) async {}
            func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async {}
            func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async {}
            func setPreferences(_ preferences: FyreUserPreferences) async {}
            func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async {}
            func flushStorage() async {}
            func registerCapability(_ provider: any FyreCapabilityProvider) async {}
            func unregisterCapability(id: String) async {}
        }

        let cancelHost = SelfCancellingHost()
        let cancelTab = try await cancelHost.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let midLoopTask = Task {
            await cancelHost.goHistory(tabID: cancelTab, delta: -500)
        }
        cancelHost.setTaskToCancel(midLoopTask)
        await midLoopTask.value
        #expect(cancelHost.goBackCount < 500)
        #expect(cancelHost.goBackCount >= 1)
    }

    @Test("closeTab purges queued pendingDeliveries for the closed tab while delivering other tabs (P1-19)")
    func closeTabPurgesQueuedDeliveriesForClosedTab() async throws {
        final class QueuePurgeDelegate: FyreHostDelegate, Sendable {
            private struct State: Sendable {
                var delivered: [(FyreTabID, UInt64)] = []
                var triggered: Bool = false
            }
            let host: ProgrammaticMockHost
            let tabA: FyreTabID
            let tabB: FyreTabID
            private let state = Mutex(State())

            init(host: ProgrammaticMockHost, tabA: FyreTabID, tabB: FyreTabID) {
                self.host = host
                self.tabA = tabA
                self.tabB = tabB
            }

            var delivered: [(FyreTabID, UInt64)] { state.withLock { $0.delivered } }

            func hostDidEmitCommit(_ commit: RenderCommit) {
                let shouldTrigger = state.withLock { s -> Bool in
                    s.delivered.append((commit.tabID, commit.sequence))
                    if !s.triggered && commit.tabID == tabA && commit.sequence == 1 {
                        s.triggered = true
                        return true
                    }
                    return false
                }
                if shouldTrigger {
                    // While isDelivering == true, enqueue a second commit for tabA and a commit for tabB.
                    host.emitOps(tabID: tabA, ops: [.setFocus(nodeID: 2)])
                    host.emitOps(tabID: tabB, ops: [.setFocus(nodeID: 3)])
                    // Synchronously close tabA before returning so its queued commit is purged.
                    let closed = DispatchSemaphore(value: 0)
                    let hostRef = host
                    let tabToClose = tabA
                    Task.detached {
                        await hostRef.closeTab(tabToClose)
                        closed.signal()
                    }
                    closed.wait()
                }
            }

            func hostDidEmitNavigation(_ event: FyreNavigationEvent) {}
            func hostDidRequestDialog(_ request: FyreDialogRequest) {}
            func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {}
            func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {}
        }

        let host = ProgrammaticMockHost()
        let tabA = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let tabB = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let delegate = QueuePurgeDelegate(host: host, tabA: tabA, tabB: tabB)
        host.delegate = delegate

        host.emitOps(tabID: tabA, ops: [.setFocus(nodeID: 1)])

        let delivered = delegate.delivered
        #expect(delivered.count == 2)
        #expect(delivered[0].0 == tabA && delivered[0].1 == 1)
        #expect(delivered[1].0 == tabB && delivered[1].1 == 1)
    }

    @Test("Closed-tab and post-shutdown guards ignore all tab-scoped and host-scoped operations (P1-20)")
    func closedTabAndPostShutdownGuardsIgnoreAllOperations() async throws {
        let host = ProgrammaticMockHost()
        let delegate = SpyHostDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let url = try #require(URL(string: "https://example.com/guarded"))

        await host.closeTab(tabID)
        host.resetRecordings()

        // Tab-scoped operations on closed tab must be no-ops.
        await host.navigate(tabID: tabID, url: url)
        await host.reload(tabID: tabID)
        await host.goBack(tabID: tabID)
        await host.goForward(tabID: tabID)
        await host.requestResync(tabID: tabID)
        await host.dispatchInput(tabID: tabID, event: .activate(nodeID: 1))
        await host.notifyLayoutUpdated(tabID: tabID)
        host.emitNavigation(FyreNavigationEvent(tabID: tabID, kind: .committed, url: url, entryIndex: 0, entryKey: "k"))
        host.emitDialog(FyreDialogRequest(id: 50, tabID: tabID, kind: .alert(message: "Closed")))
        host.emitNavigationFailure(tabID: tabID, url: url, errorDescription: "Closed")

        #expect(host.recordedNavigations.isEmpty)
        #expect(host.recordedInputs.isEmpty)
        #expect(host.resyncRequestCount == 0)
        #expect(host.layoutUpdateCount == 0)
        #expect(delegate.navigations.isEmpty)
        #expect(delegate.dialogs.isEmpty)
        #expect(delegate.navigationFailures.isEmpty)

        // Post-shutdown host-scoped operations must also be no-ops.
        await host.shutdown()
        await host.respondToDialog(requestID: 51, response: .dismissed)
        await host.setPreferences(FyreUserPreferences(colorScheme: .dark))
        await host.notifyMemoryPressure(.critical)
        await host.flushStorage()
        await host.registerCapability(MockClipboardCapability())
        await host.unregisterCapability(id: "clipboard")
        host.emitConsole(level: .error, message: "Ignored after shutdown")

        #expect(host.recordedDialogResponses.isEmpty)
        #expect(host.preferencesHistory.isEmpty)
        #expect(host.memoryPressureEvents.isEmpty)
        #expect(host.flushStorageCount == 0)
        #expect(host.registeredCapabilities.isEmpty)
        #expect(delegate.consoleMessages.isEmpty)
    }
}
