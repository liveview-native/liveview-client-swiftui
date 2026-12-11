import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Test Doubles & Helpers

private struct EngineMockCapability: FyreCapabilityProvider {
    let capabilityID: String
}

private final class AtomicCounter: Sendable {
    private let value = Mutex<Int>(0)

    func increment() -> Int {
        value.withLock { current in
            current += 1
            return current
        }
    }

    var current: Int {
        value.withLock { $0 }
    }
}

/// Async mock host with controllable suspension gates for testing startup coalescing
/// and mid-flight `openTab` cancellation / shutdown cleanup.
private final class SlowAsyncMockHost: FyreEngineHost, Sendable {
    private struct GateState: Sendable {
        var startCalls: Int = 0
        var startGate: CheckedContinuation<Void, Never>?
        var startEntered: CheckedContinuation<Void, Never>?
        var startWaitingCount: Int = 0
        var releaseStartImmediately: Bool = true

        var createTabGate: CheckedContinuation<Void, Never>?
        var createTabEntered: CheckedContinuation<Void, Never>?
        var holdCreateTab: Bool = false
        var closedTabIDs: [FyreTabID] = []
    }

    private let inner = ProgrammaticMockHost()
    private let gate = Mutex<GateState>(GateState())

    var delegate: (any FyreHostDelegate)? {
        get { inner.delegate }
        set { inner.delegate = newValue }
    }

    var startCallCount: Int { gate.withLock { $0.startCalls } }
    var openTabs: [FyreTabID] { inner.openTabs }
    var closedTabIDs: [FyreTabID] { gate.withLock { $0.closedTabIDs } }

    func blockStart() {
        gate.withLock { $0.releaseStartImmediately = false }
    }

    func waitUntilStartEntered() async {
        let alreadyEntered = gate.withLock { $0.startWaitingCount > 0 }
        if alreadyEntered { return }
        await withCheckedContinuation { cont in
            let resumeNow = gate.withLock { state -> Bool in
                if state.startWaitingCount > 0 {
                    return true
                }
                state.startEntered = cont
                return false
            }
            if resumeNow {
                cont.resume()
            }
        }
    }

    func releaseStart() {
        let cont = gate.withLock { state -> CheckedContinuation<Void, Never>? in
            state.releaseStartImmediately = true
            let c = state.startGate
            state.startGate = nil
            return c
        }
        cont?.resume()
    }

    func blockCreateTab() {
        gate.withLock { $0.holdCreateTab = true }
    }

    func waitUntilCreateTabEntered() async {
        let alreadyEntered = gate.withLock { $0.createTabGate != nil }
        if alreadyEntered { return }
        await withCheckedContinuation { cont in
            let resumeNow = gate.withLock { state -> Bool in
                if state.createTabGate != nil {
                    return true
                }
                state.createTabEntered = cont
                return false
            }
            if resumeNow {
                cont.resume()
            }
        }
    }

    func releaseCreateTab() {
        let cont = gate.withLock { state -> CheckedContinuation<Void, Never>? in
            state.holdCreateTab = false
            let c = state.createTabGate
            state.createTabGate = nil
            return c
        }
        cont?.resume()
    }

    func start() async throws {
        let shouldWait = gate.withLock { state -> Bool in
            state.startCalls += 1
            if state.releaseStartImmediately {
                return false
            }
            state.startWaitingCount += 1
            return true
        }
        if shouldWait {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { state -> (CheckedContinuation<Void, Never>?, Bool) in
                    if state.releaseStartImmediately {
                        return (nil, true)
                    }
                    state.startGate = cont
                    let e = state.startEntered
                    state.startEntered = nil
                    return (e, false)
                }
                if releaseNow {
                    cont.resume()
                } else {
                    entered?.resume()
                }
            }
        }
        try await inner.start()
    }

    func shutdown() async {
        await inner.shutdown()
    }

    func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let shouldHold = gate.withLock { $0.holdCreateTab }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = gate.withLock { state -> (CheckedContinuation<Void, Never>?, Bool) in
                    if !state.holdCreateTab {
                        return (nil, true)
                    }
                    state.createTabGate = cont
                    let e = state.createTabEntered
                    state.createTabEntered = nil
                    return (e, false)
                }
                if releaseNow {
                    cont.resume()
                } else {
                    entered?.resume()
                }
            }
        }
        return try await inner.createTab(initialURL: initialURL, geometry: geometry)
    }

    func closeTab(_ tabID: FyreTabID) async {
        gate.withLock { $0.closedTabIDs.append(tabID) }
        await inner.closeTab(tabID)
    }

    func navigate(tabID: FyreTabID, url: URL) async { await inner.navigate(tabID: tabID, url: url) }
    func reload(tabID: FyreTabID) async { await inner.reload(tabID: tabID) }
    func goBack(tabID: FyreTabID) async { await inner.goBack(tabID: tabID) }
    func goForward(tabID: FyreTabID) async { await inner.goForward(tabID: tabID) }
    func goHistory(tabID: FyreTabID, delta: Int) async { await inner.goHistory(tabID: tabID, delta: delta) }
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

@MainActor
private struct WeakLifecycleRefs {
    weak var engine: FyreEngine?
    weak var session: FyreTabSession?
    weak var store: FyreNodeStore?
    weak var rootNode: FyreNode?
}

@MainActor
private func waitUntil(
    maxAttempts: Int = 250,
    condition: @MainActor @escaping () -> Bool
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
            try? await Task.sleep(nanoseconds: 1_000_000)
            if condition() {
                return true
            }
        }
    }
    return condition()
}

@MainActor
private func findNode(withElementID elementID: String, in node: FyreNode) -> FyreNode? {
    if node.kind == .element && node.attributeValue(for: "id") == elementID {
        return node
    }
    for child in node.children {
        if let match = findNode(withElementID: elementID, in: child) {
            return match
        }
    }
    return nil
}

private func findSubtreeElement(withElementID elementID: String, in node: FyreSubtreeNode) -> FyreSubtreeNode? {
    if node.kind == .element && node.attributes["id"] == elementID {
        return node
    }
    for child in node.children {
        if let match = findSubtreeElement(withElementID: elementID, in: child) {
            return match
        }
    }
    return nil
}

@Suite("FyreEngine, FyreTabSession & LocalVML Integration Tests")
@MainActor
struct FyreEngineAndSessionTests {
    // MARK: - FyreEngine Lifecycle

    @Test("FyreEngine.start() is idempotent and forwards all registry capabilities to ProgrammaticMockHost")
    func engineStartIsIdempotentAndForwardsRegistryCapabilities() async throws {
        let host = ProgrammaticMockHost()
        let registry = FyreElementRegistry()
        registry.registerCapability(EngineMockCapability(capabilityID: "clipboard"))
        registry.registerCapability(EngineMockCapability(capabilityID: "haptics"))

        let engine = FyreEngine(host: host, registry: registry)
        #expect(engine.isStarted == false)
        #expect(host.isStarted == false)

        try await engine.start()
        #expect(engine.isStarted == true)
        #expect(host.isStarted == true)
        #expect(Set(host.registeredCapabilities.keys) == ["clipboard", "haptics"])

        // Register a new capability after start; second start() is an idempotent no-op.
        registry.registerCapability(EngineMockCapability(capabilityID: "lateCapability"))
        try await engine.start()
        #expect(engine.isStarted == true)
        #expect(host.registeredCapabilities["lateCapability"] == nil)

        await engine.shutdown()
    }

    @Test("FyreEngine.openTab(url:) auto-starts engine and creates 1 FyreTabSession per open tab")
    func engineOpenTabAutoStartsAndCreatesOneSessionPerTab() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())

        let url1 = try #require(URL(string: "https://fyre.local/one"))
        let url2 = try #require(URL(string: "https://fyre.local/two"))

        let session1 = try await engine.openTab(url: url1)
        let session2 = try await engine.openTab(url: url2)

        #expect(engine.isStarted == true)
        #expect(session1.id != session2.id)
        #expect(session1 !== session2)
        #expect(engine.session(for: session1.id) === session1)
        #expect(engine.session(for: session2.id) === session2)
        #expect(host.openTabs == [session1.id, session2.id])
        #expect(host.initialURL(for: session1.id) == url1)
        #expect(host.initialURL(for: session2.id) == url2)
        #expect(host.geometrySnapshot(for: session1.id) === session1.geometry)
        #expect(host.geometrySnapshot(for: session2.id) === session2.geometry)

        await engine.shutdown()
    }

    @Test("FyreEngine.closeTab(_:) removes only the targeted tab from engine and host")
    func engineCloseTabRemovesSessionAndClosesHostTab() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())

        let session1 = try await engine.openTab()
        let session2 = try await engine.openTab()

        await engine.closeTab(session1)

        #expect(engine.session(for: session1.id) == nil)
        #expect(engine.session(for: session2.id) === session2)
        #expect(host.openTabs == [session2.id])

        await engine.shutdown()
    }

    @Test("FyreEngine.shutdown() closes all tabs, clears modifierParser cache, and shuts down host")
    func engineShutdownClosesAllTabsClearsCacheAndShutsDownHost() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())

        let session1 = try await engine.openTab()
        let session2 = try await engine.openTab()
        _ = engine.modifierParser.parse("padding(12).opacity(0.8)")
        #expect(engine.modifierParser.cacheCount == 1)

        await engine.shutdown()

        #expect(engine.isStarted == false)
        #expect(engine.session(for: session1.id) == nil)
        #expect(engine.session(for: session2.id) == nil)
        #expect(engine.modifierParser.cacheCount == 0)
        #expect(host.isShutdown == true)
        #expect(host.isStarted == false)
        #expect(host.openTabs.isEmpty)
    }

    // MARK: - Commit Delivery & Sequence-Gap Resync

    @Test("Commits flow FIFO from ProgrammaticMockHost through FyreEngine and FyreTabSession into FyreNodeStore")
    func commitDeliveryFromProgrammaticMockHostToStore() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "Text",
                    children: [FyreSubtreeNode(id: 3, kind: .text, textValue: "Step 1")]
                ),
            ]
        )

        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        host.emitOps(tabID: session.id, ops: [.setText(nodeID: 3, text: "Step 2")])
        host.emitOps(tabID: session.id, ops: [.setText(nodeID: 3, text: "Step 3")])

        let delivered = await waitUntil { session.store.lastSequence == 3 }
        #expect(delivered == true)
        #expect(session.store.nodeCount == 3)
        #expect(session.store.node(for: 3)?.textValue == "Step 3")

        await engine.shutdown()
    }

    @Test("Sequence gap automatically invokes host.requestResync(tabID:) and recovers on resetDocument")
    func sequenceGapTriggersAutomaticHostRequestResync() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host, registry: .standard())
            let session = try await engine.openTab()

            let initialRoot = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [FyreSubtreeNode(id: 2, kind: .element, tagName: "Text", children: [
                    FyreSubtreeNode(id: 3, kind: .text, textValue: "Healthy"),
                ])]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: initialRoot)], sequence: 1)
            let initialReady = await waitUntil { session.store.lastSequence == 1 }
            #expect(initialReady == true)

            // Emit sequence 5 (skipping 2..4) -> triggers sequence gap & automatic requestResync.
            host.emitOps(tabID: session.id, ops: [.setText(nodeID: 3, text: "Gap")], sequence: 5)

            let resynced = await waitUntil { host.resyncRequestCount == 1 }
            #expect(resynced == true)
            #expect(session.store.lastSequence == 1)
            #expect(session.store.node(for: 3)?.textValue == "Healthy")
            #expect(session.debugDiagnostics.contains { $0.category == "commit" })

            // Host responds with a full resetDocument at sequence 6 -> recovers cleanly.
            let recoveredRoot = FyreSubtreeNode(
                id: 10,
                kind: .document,
                children: [FyreSubtreeNode(id: 11, kind: .element, tagName: "Text", children: [
                    FyreSubtreeNode(id: 12, kind: .text, textValue: "Resynced"),
                ])]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: recoveredRoot)], sequence: 6)
            let recoveredReady = await waitUntil { session.store.lastSequence == 6 }
            #expect(recoveredReady == true)
            #expect(session.store.node(for: 12)?.textValue == "Resynced")

            await engine.shutdown()
        }
    }

    // MARK: - Trusted Input Dispatches

    @Test("FyreTabSession dispatches activate and all editControl variants accurately to host")
    func sessionDispatchesActivateAndAllControlStateEdits() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 10, kind: .element, tagName: "Button"),
                FyreSubtreeNode(id: 11, kind: .element, tagName: "TextField"),
                FyreSubtreeNode(id: 12, kind: .element, tagName: "Toggle"),
                FyreSubtreeNode(id: 13, kind: .element, tagName: "Slider"),
                FyreSubtreeNode(id: 14, kind: .element, tagName: "Picker"),
                FyreSubtreeNode(id: 15, kind: .element, tagName: "DatePicker"),
                FyreSubtreeNode(id: 16, kind: .element, tagName: "MultiDatePicker"),
                FyreSubtreeNode(id: 17, kind: .element, tagName: "ColorPicker"),
            ]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        #expect(await waitUntil { session.store.nodeCount == 9 } == true)

        let textState = FyreControlState.text(value: "Hello", selectionStart: 5, selectionEnd: 5)
        let checkedState = FyreControlState.checked(true)
        let numericState = FyreControlState.numeric(value: 75.5, min: 0, max: 100, step: 0.5)
        let selectionState = FyreControlState.selection(values: ["swift", "elixir"])
        let dateState = FyreControlState.date(iso8601: "2026-12-09T12:00:00Z")
        let multiDateState = FyreControlState.multiDate(iso8601Values: ["2026-12-09", "2026-12-10"])
        let colorState = FyreControlState.color(cssValue: "#007AFF")

        session.activate(10)
        session.editControl(11, state: textState)
        session.editControl(12, state: checkedState)
        session.editControl(13, state: numericState)
        session.editControl(14, state: selectionState)
        session.editControl(15, state: dateState)
        session.editControl(16, state: multiDateState)
        session.editControl(17, state: colorState)

        // Optimistic mirrors update synchronously on the live FyreNodes.
        #expect(session.store.node(for: 11)?.controlState == textState)
        #expect(session.store.node(for: 12)?.controlState == checkedState)
        #expect(session.store.node(for: 13)?.controlState == numericState)
        #expect(session.store.node(for: 14)?.controlState == selectionState)
        #expect(session.store.node(for: 15)?.controlState == dateState)
        #expect(session.store.node(for: 16)?.controlState == multiDateState)
        #expect(session.store.node(for: 17)?.controlState == colorState)

        #expect(await waitUntil { host.recordedInputs.count == 8 } == true)
        let recordedEvents = Set(host.recordedInputs.map { String(describing: $0) })
        #expect(recordedEvents.count == 8)
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .activate(nodeID: 10))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 11, state: textState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 12, state: checkedState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 13, state: numericState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 14, state: selectionState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 15, state: dateState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 16, state: multiDateState))))
        #expect(host.recordedInputs.contains(.init(tabID: session.id, event: .editControl(nodeID: 17, state: colorState))))

        await engine.shutdown()
    }

    @Test("FyreTabSession dispatches key, IME, focus, and hover events accurately to host")
    func sessionDispatchesKeyIMEFocusAndHover() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        session.dispatchKey(20, key: "Enter", code: "Enter", isDown: true, modifiers: [.command, .shift])
        session.dispatchKey(nil, key: "Escape", code: "Escape", isDown: false, modifiers: [])
        session.dispatchIME(20, phase: .start, text: "")
        session.dispatchIME(20, phase: .update, text: "にほん")
        session.dispatchIME(20, phase: .end, text: "日本")
        session.setFocus(20)
        session.setFocus(nil)
        session.setHover(20, isHovering: true)
        session.setHover(20, isHovering: false)

        #expect(await waitUntil { host.recordedInputs.count == 9 } == true)

        let events = host.recordedInputs.map(\.event)
        #expect(events.contains(.key(nodeID: 20, key: "Enter", code: "Enter", isDown: true, modifiers: [.command, .shift])))
        #expect(events.contains(.key(nodeID: nil, key: "Escape", code: "Escape", isDown: false, modifiers: [])))
        #expect(events.contains(.ime(nodeID: 20, phase: .start, text: "")))
        #expect(events.contains(.ime(nodeID: 20, phase: .update, text: "にほん")))
        #expect(events.contains(.ime(nodeID: 20, phase: .end, text: "日本")))
        #expect(events.contains(.focus(nodeID: 20)))
        #expect(events.contains(.focus(nodeID: nil)))
        #expect(events.contains(.hover(nodeID: 20, isHovering: true)))
        #expect(events.contains(.hover(nodeID: 20, isHovering: false)))

        await engine.shutdown()
    }

    @Test("dispatchCustomEvent safely JSON-encodes quotes, newlines, and Unicode and rejects invalid payloads")
    func sessionDispatchesCustomEventWithJSONDictionarySpecialCharacters() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let detail: [String: Any] = [
            "quote": #"She said "hello""#,
            "multiline": "line1\nline2\t\\slash",
            "unicode": "Fyre 🔥 café 日本語",
            "count": 42,
            "flag": true,
        ]
        session.dispatchCustomEvent(30, name: "customPayload", detail: detail)

        #expect(await waitUntil { host.recordedInputs.count == 1 } == true)

        let recorded = try #require(host.recordedInputs.first)
        #expect(recorded.tabID == session.id)
        if case let .customEvent(nodeID, name, detailJSON) = recorded.event {
            #expect(nodeID == 30)
            #expect(name == "customPayload")
            let jsonString = try #require(detailJSON)
            let decoded = try JSONSerialization.jsonObject(with: Data(jsonString.utf8)) as? [String: Any]
            let dict = try #require(decoded)
            #expect(dict["quote"] as? String == #"She said "hello""#)
            #expect(dict["multiline"] as? String == "line1\nline2\t\\slash")
            #expect(dict["unicode"] as? String == "Fyre 🔥 café 日本語")
            #expect(dict["count"] as? Int == 42)
            #expect(dict["flag"] as? Bool == true)
        } else {
            Issue.record("Expected .customEvent input")
        }

        // Non-JSON-serializable payload records a diagnostic and does not dispatch to host.
        session.dispatchCustomEvent(30, name: "invalidPayload", detail: ["bad": Date()])
        #expect(session.debugDiagnostics.contains { $0.category == "event" })
        await Task.yield()
        #expect(host.recordedInputs.count == 1)

        await engine.shutdown()
    }

    @Test("updateBinding mirrors attribute set/removal on FyreNode and dispatches .attributeMutation")
    func sessionUpdateBindingMirrorsAttributeAndDispatchesAttributeMutation() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [FyreSubtreeNode(id: 5, kind: .element, tagName: "VStack")]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        #expect(await waitUntil { session.store.node(for: 5) != nil } == true)

        session.updateBinding(
            5,
            attributeName: "showAlert",
            value: "true",
            eventName: "showAlertChanged",
            detailJSON: #"{"value":true}"#
        )
        #expect(session.store.node(for: 5)?.attributeValue(for: "showAlert") == "true")

        session.updateBinding(
            5,
            attributeName: "showAlert",
            value: nil,
            eventName: "showAlertChanged",
            detailJSON: #"{"value":false}"#
        )
        #expect(session.store.node(for: 5)?.attributeValue(for: "showAlert") == nil)

        #expect(await waitUntil { host.recordedInputs.count == 2 } == true)
        let events = host.recordedInputs.map(\.event)
        #expect(events.contains(.attributeMutation(
            nodeID: 5,
            name: "showAlert",
            value: "true",
            eventName: "showAlertChanged",
            detailJSON: #"{"value":true}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 5,
            name: "showAlert",
            value: nil,
            eventName: "showAlertChanged",
            detailJSON: #"{"value":false}"#
        )))

        await engine.shutdown()
    }

    // MARK: - Navigation, Dialogs, Preferences, Coalescing & Memory Pressure

    @Test("Session navigation commands forward to host and navigation failure clears on next success")
    func sessionNavigationActionsAndNavigationFailureHandling() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()
        let targetURL = try #require(URL(string: "https://fyre.local/settings"))

        session.navigate(to: targetURL)
        session.reload()
        session.goBack()
        session.goForward()

        #expect(await waitUntil { host.recordedNavigations.count == 4 } == true)
        let actions = host.recordedNavigations.map(\.action)
        #expect(actions.contains(.navigate(url: targetURL)))
        #expect(actions.contains(.reload))
        #expect(actions.contains(.goBack))
        #expect(actions.contains(.goForward))

        host.emitNavigationFailure(tabID: session.id, url: targetURL, errorDescription: "Network offline")
        #expect(await waitUntil { session.lastNavigationError == "Network offline" } == true)
        #expect(session.debugDiagnostics.contains { $0.category == "navigation" })

        host.emitNavigation(
            FyreNavigationEvent(tabID: session.id, kind: .committed, url: targetURL, title: "Settings", entryIndex: 0, entryKey: "k0")
        )
        #expect(await waitUntil { session.navigation.rootEntry?.id == "k0" } == true)
        #expect(session.lastNavigationError == nil)

        await engine.shutdown()
    }

    @Test("Dialog flow for alert, confirm, and prompt sets activeDialog and records responses on host")
    func sessionDialogFlowForAlertConfirmAndPrompt() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        // 1. Alert -> accepted
        let alertReq = FyreDialogRequest(id: 1, tabID: session.id, kind: .alert(message: "Saved!"))
        host.emitDialog(alertReq)
        #expect(await waitUntil { session.activeDialog == alertReq } == true)
        session.respondToDialog(.accepted(text: nil))
        #expect(session.activeDialog == nil)

        // 2. Confirm -> dismissed
        let confirmReq = FyreDialogRequest(id: 2, tabID: session.id, kind: .confirm(message: "Delete?"))
        host.emitDialog(confirmReq)
        #expect(await waitUntil { session.activeDialog == confirmReq } == true)
        session.respondToDialog(.dismissed)
        #expect(session.activeDialog == nil)

        // 3. Prompt -> accepted with text
        let promptReq = FyreDialogRequest(id: 3, tabID: session.id, kind: .prompt(message: "Name?", defaultText: "Ada"))
        host.emitDialog(promptReq)
        #expect(await waitUntil { session.activeDialog == promptReq } == true)
        session.respondToDialog(.accepted(text: "Grace"))
        #expect(session.activeDialog == nil)

        // Responding with no active dialog is a safe no-op.
        session.respondToDialog(.dismissed)

        #expect(await waitUntil { host.recordedDialogResponses.count == 3 } == true)
        #expect(host.recordedDialogResponses.contains(.init(requestID: 1, response: .accepted(text: nil))))
        #expect(host.recordedDialogResponses.contains(.init(requestID: 2, response: .dismissed)))
        #expect(host.recordedDialogResponses.contains(.init(requestID: 3, response: .accepted(text: "Grace"))))

        await engine.shutdown()
    }

    @Test("Viewport, visibility, CSS env forward to host and burst notifyLayoutUpdated calls coalesce")
    func sessionViewportVisibilityCSSEnvAndCoalescedLayoutUpdates() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let viewport = FyreViewportMetrics(width: 393, height: 852, scaleFactor: 3, refreshRateHz: 120)
        let cssEnv = FyreCSSEnv(safeAreaTop: 59, safeAreaBottom: 34, keyboardInsetBottom: 280, preferredTextScale: 1.15)

        session.setViewport(viewport)
        session.setVisibility(false)
        session.setCSSEnv(cssEnv)

        #expect(session.geometry.viewport() == viewport)

        // Rapid burst of 10 layout updates in one turn coalesces into 1 host notification.
        for _ in 0..<10 {
            session.notifyLayoutUpdated()
        }

        let synced = await waitUntil {
            host.viewport(for: session.id) == viewport
                && host.visibility(for: session.id) == false
                && host.cssEnv(for: session.id) == cssEnv
                && host.layoutUpdateCount >= 1
        }
        #expect(synced == true)
        // Give extra yields to confirm no duplicate layout update arrives.
        await Task.yield()
        await Task.yield()
        #expect(host.layoutUpdateCount == 1)

        await engine.shutdown()
    }

    @Test("setPreferences and handleMemoryPressure propagate to host, clear modifier cache, and evict snapshots")
    func engineSetPreferencesAndMemoryPressureHandling() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        // Populate modifier cache and navigation snapshots.
        _ = engine.modifierParser.parse("font(.title).padding(16)")
        #expect(engine.modifierParser.cacheCount == 1)

        let url1 = try #require(URL(string: "https://fyre.local/a"))
        let url2 = try #require(URL(string: "https://fyre.local/b"))
        session.navigation.handleNavigationEvent(
            FyreNavigationEvent(tabID: session.id, kind: .committed, url: url1, entryIndex: 0, entryKey: "a"),
            currentRoot: nil
        )
        session.navigation.handleNavigationEvent(
            FyreNavigationEvent(tabID: session.id, kind: .sameDocumentPush, url: url2, entryIndex: 1, entryKey: "b"),
            currentRoot: FyreNode(id: 1, kind: .document)
        )
        #expect(session.navigation.snapshotCount == 1)

        let prefs = FyreUserPreferences(colorScheme: .dark, reducedMotion: true, highContrast: true)
        engine.setPreferences(prefs)
        engine.handleMemoryPressure(.critical)

        #expect(engine.modifierParser.cacheCount == 0)
        #expect(session.navigation.snapshotCount == 0)

        let hostUpdated = await waitUntil {
            host.preferencesHistory == [prefs] && host.memoryPressureEvents == [.critical]
        }
        #expect(hostUpdated == true)

        await engine.shutdown()
    }

    @Test("Debug diagnostics ring buffer caps at 20 newest entries and clears on clearDiagnostics()")
    func sessionDiagnosticsRingBufferCapsAt20AndClears() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        for index in 1...25 {
            session.recordDiagnostic("Event #\(index)", category: "test")
        }

        #expect(session.debugDiagnostics.count == 20)
        #expect(session.debugDiagnostics.first?.message == "Event #6")
        #expect(session.debugDiagnostics.last?.message == "Event #25")

        session.clearDiagnostics()
        #expect(session.debugDiagnostics.isEmpty)

        await engine.shutdown()
    }

    // MARK: - NodeBinding Integration with ProgrammaticMockHost

    @Test("NodeBinding<Bool> dispatches exact camelCase .attributeMutation and JSON detail on set")
    func nodeBindingBoolIntegrationWithProgrammaticMockHost() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [FyreSubtreeNode(id: 42, kind: .element, tagName: "VStack")]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        #expect(await waitUntil { session.store.node(for: 42) != nil } == true)

        let node = try #require(session.store.node(for: 42))
        let nodeBinding = NodeBinding<Bool>(attributeName: "showDeleteAlert")
        let swiftUIBinding = nodeBinding.binding(node: node, session: session)

        #expect(swiftUIBinding.wrappedValue == false)

        swiftUIBinding.wrappedValue = true
        #expect(node.boolAttribute("showDeleteAlert") == true)
        #expect(swiftUIBinding.wrappedValue == true)

        swiftUIBinding.wrappedValue = false
        #expect(node.boolAttribute("showDeleteAlert") == false)
        #expect(node.attributeValue(for: "showDeleteAlert") == nil)

        #expect(await waitUntil { host.recordedInputs.count == 2 } == true)
        let events = host.recordedInputs.map(\.event)
        #expect(events.contains(.attributeMutation(
            nodeID: 42,
            name: "showDeleteAlert",
            value: "true",
            eventName: "showDeleteAlertChanged",
            detailJSON: #"{"value":true}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 42,
            name: "showDeleteAlert",
            value: nil,
            eventName: "showDeleteAlertChanged",
            detailJSON: #"{"value":false}"#
        )))

        await engine.shutdown()
    }

    @Test("NodeBinding<String>, <String?>, <Double>, and <Int> dispatch exact camelCase attribute mutations")
    func nodeBindingStringOptionalDoubleIntIntegration() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let root = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [FyreSubtreeNode(id: 50, kind: .element, tagName: "VStack")]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        #expect(await waitUntil { session.store.node(for: 50) != nil } == true)

        let node = try #require(session.store.node(for: 50))

        let strBinding = NodeBinding<String>(attributeName: "searchQuery").binding(node: node, session: session)
        strBinding.wrappedValue = #"hello "fyre""#
        #expect(strBinding.wrappedValue == #"hello "fyre""#)

        let optStrBinding = NodeBinding<String?>(attributeName: "selectedItemID").binding(node: node, session: session)
        optStrBinding.wrappedValue = "item-9"
        #expect(optStrBinding.wrappedValue == "item-9")
        optStrBinding.wrappedValue = nil
        #expect(optStrBinding.wrappedValue == nil)

        let doubleBinding = NodeBinding<Double>(attributeName: "zoomLevel").binding(node: node, session: session)
        doubleBinding.wrappedValue = 2.5
        #expect(doubleBinding.wrappedValue == 2.5)

        let intBinding = NodeBinding<Int>(attributeName: "selectedTabIndex").binding(node: node, session: session)
        intBinding.wrappedValue = 3
        #expect(intBinding.wrappedValue == 3)

        #expect(await waitUntil { host.recordedInputs.count == 5 } == true)
        let events = host.recordedInputs.map(\.event)

        #expect(events.contains(.attributeMutation(
            nodeID: 50,
            name: "searchQuery",
            value: #"hello "fyre""#,
            eventName: "searchQueryChanged",
            detailJSON: #"{"value":"hello \"fyre\""}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 50,
            name: "selectedItemID",
            value: "item-9",
            eventName: "selectedItemIDChanged",
            detailJSON: #"{"value":"item-9"}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 50,
            name: "selectedItemID",
            value: nil,
            eventName: "selectedItemIDChanged",
            detailJSON: #"{"value":null}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 50,
            name: "zoomLevel",
            value: "2.5",
            eventName: "zoomLevelChanged",
            detailJSON: #"{"value":2.5}"#
        )))
        #expect(events.contains(.attributeMutation(
            nodeID: 50,
            name: "selectedTabIndex",
            value: "3",
            eventName: "selectedTabIndexChanged",
            detailJSON: #"{"value":3}"#
        )))

        await engine.shutdown()
    }

    // MARK: - LocalVMLMockHost End-to-End Integration

    @Test("LocalVMLMockHost + FyreEngine parses strict VML document with controls, styles, and NavigationStack")
    func localVMLMockHostEndToEndDOMAndStyleParsing() async throws {
        let host = LocalVMLMockHost()
        let vml = """
        <NavigationStack id="mainNav">
          <VStack spacing="12" navigationTitle="Profile Form">
            <Text id="headline" style="font(.largeTitle).bold().padding(12)">Welcome</Text>
            <TextField id="nameField" value="Ada" />
            <Toggle id="notifyToggle" isOn="true" />
            <Slider id="volumeSlider" value="50" min="0" max="100" step="5" />
            <Picker id="langPicker" selection="swift" />
          </VStack>
        </NavigationStack>
        """
        host.registerRoute("/form", vml: vml)

        let engine = FyreEngine(host: host, registry: .standard())
        let formURL = try #require(URL(string: "https://fyre.local/form"))
        let session = try await engine.openTab(url: formURL)

        let root = try #require(session.store.root)
        #expect(session.navigation.rootEntry?.url == formURL)
        #expect(session.navigation.rootEntry?.title == "Profile Form")
        #expect(session.navigation.path.isEmpty)

        let navStack = try #require(findNode(withElementID: "mainNav", in: root))
        #expect(navStack.tagName == "NavigationStack")
        #expect(engine.registry.hasView(for: navStack.tagName))

        let headline = try #require(findNode(withElementID: "headline", in: root))
        #expect(headline.tagName == "Text")
        #expect(headline.textContent == "Welcome")
        let styleString = try #require(headline.style)
        let parsedStyle = engine.modifierParser.parse(styleString)
        #expect(parsedStyle.modifiers.map(\.name) == ["font", "bold", "padding"])

        let nameField = try #require(findNode(withElementID: "nameField", in: root))
        #expect(nameField.controlState == .text(value: "Ada", selectionStart: nil, selectionEnd: nil))

        let toggle = try #require(findNode(withElementID: "notifyToggle", in: root))
        #expect(toggle.controlState == .checked(true))
        #expect(toggle.interactionStates.contains(.checked))

        let slider = try #require(findNode(withElementID: "volumeSlider", in: root))
        #expect(slider.controlState == .numeric(value: 50, min: 0, max: 100, step: 5))

        let picker = try #require(findNode(withElementID: "langPicker", in: root))
        #expect(picker.controlState == .selection(values: ["swift"]))

        await engine.shutdown()
    }

    @Test("LocalVMLMockHost editControl round-trip commits update FyreNode.controlState and survive resync")
    func localVMLMockHostEditControlRoundTripUpdatesStore() async throws {
        let host = LocalVMLMockHost()
        host.registerRoute(
            "/controls",
            vml: """
            <VStack>
              <TextField id="email" value="ada@example.com" />
              <Toggle id="darkMode" isOn="false" />
              <Slider id="brightness" value="25" min="0" max="100" step="1" />
              <Picker id="theme" selection="light" />
            </VStack>
            """
        )

        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/controls"))
        let session = try await engine.openTab(url: url)

        let root = try #require(session.store.root)
        let email = try #require(findNode(withElementID: "email", in: root))
        let toggle = try #require(findNode(withElementID: "darkMode", in: root))
        let slider = try #require(findNode(withElementID: "brightness", in: root))
        let picker = try #require(findNode(withElementID: "theme", in: root))

        let startSeq = session.store.lastSequence
        let newEmailState = FyreControlState.text(value: "grace@example.com", selectionStart: 17, selectionEnd: 17)
        let newToggleState = FyreControlState.checked(true)
        let newSliderState = FyreControlState.numeric(value: 80, min: 0, max: 100, step: 1)
        let newPickerState = FyreControlState.selection(values: ["dark"])

        session.editControl(email.id, state: newEmailState)
        session.editControl(toggle.id, state: newToggleState)
        session.editControl(slider.id, state: newSliderState)
        session.editControl(picker.id, state: newPickerState)

        // LocalVMLMockHost emits 4 reflected .setControlState commits.
        let reflected = await waitUntil { session.store.lastSequence >= startSeq + 4 }
        #expect(reflected == true)

        // Full resync verifies the host's authoritative tree retained all 4 edits.
        let preResyncSeq = session.store.lastSequence
        await host.requestResync(tabID: session.id)
        #expect(await waitUntil { session.store.lastSequence >= preResyncSeq + 1 } == true)

        let resyncedRoot = try #require(session.store.root)
        #expect(findNode(withElementID: "email", in: resyncedRoot)?.controlState == newEmailState)
        #expect(findNode(withElementID: "darkMode", in: resyncedRoot)?.controlState == newToggleState)
        #expect(findNode(withElementID: "brightness", in: resyncedRoot)?.controlState == newSliderState)
        #expect(findNode(withElementID: "theme", in: resyncedRoot)?.controlState == newPickerState)

        await engine.shutdown()
    }

    @Test("LocalVMLMockHost multi-screen navigation captures frozen snapshots and goBack restores history")
    func localVMLMockHostMultiScreenNavigationGoBackAndSnapshots() async throws {
        let host = LocalVMLMockHost()
        host.registerRoute("/home", vml: #"<NavigationStack><VStack navigationTitle="Home"><Text id="screen">Home Screen</Text></VStack></NavigationStack>"#)
        host.registerRoute("/details", vml: #"<NavigationStack><VStack navigationTitle="Details"><Text id="screen">Details Screen</Text></VStack></NavigationStack>"#)
        host.registerRoute("/settings", vml: #"<NavigationStack><VStack navigationTitle="Settings"><Text id="screen">Settings Screen</Text></VStack></NavigationStack>"#)

        let homeURL = try #require(URL(string: "https://fyre.local/home"))
        let detailsURL = try #require(URL(string: "https://fyre.local/details"))
        let settingsURL = try #require(URL(string: "https://fyre.local/settings"))

        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab(url: homeURL)

        let homeKey = try #require(session.navigation.rootEntry?.id)
        #expect(session.navigation.rootEntry?.title == "Home")
        #expect(session.navigation.path.isEmpty)
        #expect(try #require(session.store.root).textContent == "Home Screen")

        // Navigate Home -> Details
        session.navigate(to: detailsURL)
        #expect(await waitUntil { session.navigation.path.count == 1 } == true)
        let detailsKey = try #require(session.navigation.path.last?.id)
        #expect(session.navigation.path.last?.title == "Details")
        #expect(try #require(session.store.root).textContent == "Details Screen")
        #expect(try #require(session.navigation.snapshot(for: homeKey)).toFyreNode().textContent == "Home Screen")

        // Navigate Details -> Settings
        session.navigate(to: settingsURL)
        #expect(await waitUntil { session.navigation.path.count == 2 } == true)
        let settingsKey = try #require(session.navigation.path.last?.id)
        #expect(session.navigation.path.last?.title == "Settings")
        #expect(try #require(session.store.root).textContent == "Settings Screen")
        #expect(try #require(session.navigation.snapshot(for: detailsKey)).toFyreNode().textContent == "Details Screen")

        // goBack: Settings -> Details
        session.goBack()
        #expect(await waitUntil { session.navigation.path.count == 1 } == true)
        #expect(session.navigation.path.last?.id == detailsKey)
        #expect(try #require(session.store.root).textContent == "Details Screen")
        #expect(try #require(session.navigation.snapshot(for: settingsKey)).toFyreNode().textContent == "Settings Screen")

        // goBack: Details -> Home
        session.goBack()
        #expect(await waitUntil { session.navigation.path.isEmpty } == true)
        #expect(session.navigation.rootEntry?.id == homeKey)
        #expect(try #require(session.store.root).textContent == "Home Screen")

        await engine.shutdown()
    }

    @Test("LocalVMLMockHost interactive onInput handler pushes live commit mutations to live FyreNode")
    func localVMLMockHostInteractiveOnInputLiveCommit() async throws {
        let host = LocalVMLMockHost()
        host.registerRoute(
            "/counter",
            vml: """
            <VStack>
              <Text id="count">0</Text>
              <Button id="increment">Increment</Button>
            </VStack>
            """
        )

        let counter = AtomicCounter()
        host.onInput { localHost, tabID, event in
            guard case let .activate(nodeID) = event,
                  let currentRoot = localHost.currentRoot(for: tabID),
                  let button = findSubtreeElement(withElementID: "increment", in: currentRoot),
                  button.id == nodeID,
                  let countEl = findSubtreeElement(withElementID: "count", in: currentRoot),
                  let textLeaf = countEl.children.first(where: { $0.kind == .text })
            else {
                return
            }
            let nextValue = counter.increment()
            localHost.emitOps(tabID: tabID, ops: [
                .setText(nodeID: textLeaf.id, text: "\(nextValue)"),
                .setAttribute(nodeID: countEl.id, name: "dataCount", value: "\(nextValue)"),
            ])
        }

        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/counter"))
        let session = try await engine.openTab(url: url)

        let root = try #require(session.store.root)
        let incButton = try #require(findNode(withElementID: "increment", in: root))
        let countText = try #require(findNode(withElementID: "count", in: root))
        #expect(countText.textContent == "0")

        session.activate(incButton.id)
        #expect(await waitUntil { countText.textContent == "1" } == true)
        #expect(countText.attributeValue(for: "dataCount") == "1")

        session.activate(incButton.id)
        #expect(await waitUntil { countText.textContent == "2" } == true)
        #expect(countText.attributeValue(for: "dataCount") == "2")

        await engine.shutdown()
    }

    @Test("FyreEngine, FyreTabSession, FyreNodeStore, and FyreNode release cleanly with zero retain cycles on teardown")
    func engineAndSessionTeardownHasZeroLeaks() async throws {
        let host = LocalVMLMockHost()
        host.registerRoute("/a", vml: #"<VStack navigationTitle="A"><Text>Screen A</Text></VStack>"#)
        host.registerRoute("/b", vml: #"<VStack navigationTitle="B"><Text>Screen B</Text></VStack>"#)

        let refs = try await runTeardownLifecycle(host: host)

        // Allow any trailing MainActor hop to drain cleanly before verifying deallocation.
        let released = await waitUntil {
            refs.engine == nil && refs.session == nil && refs.store == nil && refs.rootNode == nil
        }

        #expect(released == true)
        #expect(refs.engine == nil)
        #expect(refs.session == nil)
        #expect(refs.store == nil)
        #expect(refs.rootNode == nil)
        #expect(host.delegate == nil)
    }

    private func runTeardownLifecycle(host: LocalVMLMockHost) async throws -> WeakLifecycleRefs {
        let engine = FyreEngine(host: host, registry: .standard())
        let urlA = try #require(URL(string: "https://fyre.local/a"))
        let urlB = try #require(URL(string: "https://fyre.local/b"))

        let session = try await engine.openTab(url: urlA)
        _ = host.loadVML(#"<VStack navigationTitle="B"><Text>Screen B</Text></VStack>"#, into: session.id, url: urlB)
        #expect(await waitUntil { session.navigation.path.count == 1 } == true)

        let refs = WeakLifecycleRefs(
            engine: engine,
            session: session,
            store: session.store,
            rootNode: session.store.root
        )

        #expect(refs.engine != nil)
        #expect(refs.session != nil)
        #expect(refs.store != nil)
        #expect(refs.rootNode != nil)

        await engine.shutdown()
        return refs
    }

    @Test("SwiftUI ImageRenderer lays out styled VML screens (Form, ScrollView, chained modifiers) without _viewListCount recursion crash")
    func swiftUIRendererLaysOutStyledVMLWithoutStackOverflow() async throws {
        let host = LocalVMLMockHost()
        let styledVML = """
        <VStack spacing="16" style="padding(24).frame(maxWidth: 480).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
            <Text style="font(.title).bold().monospacedDigit()">42</Text>
            <Form style="formStyle(.grouped)">
                <Section>
                    <Text template="header">Settings</Text>
                    <Button style="buttonStyle(.borderedProminent).controlSize(.large)">
                        <Text>Increment</Text>
                    </Button>
                    <Toggle isOn="true"><Text>Enabled</Text></Toggle>
                </Section>
            </Form>
        </VStack>
        """
        host.registerRoute("/render-test", vml: styledVML)

        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/render-test"))
        let session = try await engine.openTab(url: url)
        #expect(await waitUntil { session.store.root != nil } == true)

        let renderer = ImageRenderer(
            content: FyreView(session: session)
                .frame(width: 600, height: 400)
        )
        let cgImage = renderer.cgImage
        #expect(cgImage != nil)

        await engine.shutdown()
    }

    @Test("NavigationStack push destination and sheet inherit full FyreSession environment inside NavigationSplitView")
    func navigationStackDestinationAndSheetInheritEnvironment() async throws {
        let host = LocalVMLMockHost()
        let rootVML = """
        <NavigationStack id="nav-env-test">
            <VStack><Text>Root</Text></VStack>
        </NavigationStack>
        """
        let detailVML = """
        <NavigationStack id="nav-env-test">
            <VStack style="padding(16)"><Text style="font(.title).bold()">Detail #1</Text></VStack>
        </NavigationStack>
        """
        let sheetVML = """
        <NavigationStack id="nav-env-test">
            <VStack style="padding(16)"><Text>Sheet</Text></VStack>
        </NavigationStack>
        """
        host.registerRoute("/root", vml: rootVML)

        let engine = FyreEngine(host: host, registry: .standard())
        let rootURL = try #require(URL(string: "https://fyre.local/root"))
        let detailURL = try #require(URL(string: "https://fyre.local/detail/1"))
        let sheetURL = try #require(URL(string: "https://fyre.local/sheet"))
        let session = try await engine.openTab(url: rootURL)
        #expect(await waitUntil { session.store.root != nil } == true)

        // Push Detail #1 onto NavigationStack
        _ = host.loadVML(detailVML, into: session.id, url: detailURL, presentationHint: .push)
        #expect(await waitUntil { session.navigation.path.count == 1 } == true)

        let pushedRenderer = ImageRenderer(
            content: SwiftUI.NavigationSplitView {
                SwiftUI.Text("Sidebar")
            } detail: {
                FyreView(session: session)
            }
            .frame(width: 800, height: 500)
        )
        #expect(pushedRenderer.cgImage != nil)

        // Present Sheet on top of Detail #1
        _ = host.loadVML(sheetVML, into: session.id, url: sheetURL, presentationHint: .sheet)
        #expect(await waitUntil { session.navigation.activeSheet != nil } == true)

        let sheetRenderer = ImageRenderer(
            content: FyreView(session: session)
                .frame(width: 800, height: 500)
        )
        #expect(sheetRenderer.cgImage != nil)

        await engine.shutdown()
    }

    // MARK: - Weak Session Lifecycle, Coalesced Start, FIFO Pump, Dialog Queue & Snapshot Preservation

    @Test("FyreEngine and FyreTabSession deallocate cleanly WITHOUT calling shutdown() or closeTab()")
    func engineAndSessionDeallocateWithoutShutdown() async throws {
        let host = ProgrammaticMockHost()

        let refs = try await runDropWithoutShutdownLifecycle(host: host)

        let released = await waitUntil {
            refs.engine == nil
                && refs.session == nil
                && refs.store == nil
                && refs.rootNode == nil
                && host.openTabs.isEmpty
        }
        #expect(released == true)
        #expect(refs.engine == nil)
        #expect(refs.session == nil)
        #expect(refs.store == nil)
        #expect(refs.rootNode == nil)
        #expect(host.delegate == nil)
        #expect(host.openTabs.isEmpty)
    }

    private func runDropWithoutShutdownLifecycle(host: ProgrammaticMockHost) async throws -> WeakLifecycleRefs {
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()
        let root = FyreSubtreeNode(id: 1, kind: .document, children: [FyreSubtreeNode(id: 2, kind: .text, textValue: "Temp")])
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root)])
        #expect(await waitUntil { session.store.root != nil } == true)

        return WeakLifecycleRefs(
            engine: engine,
            session: session,
            store: session.store,
            rootNode: session.store.root
        )
    }

    @Test("Concurrent FyreEngine.start() calls coalesce into a single host.start() invocation")
    func concurrentStartCallsCoalesce() async throws {
        let host = SlowAsyncMockHost()
        host.blockStart()
        let engine = FyreEngine(host: host, registry: .standard())

        let t1 = Task { try await engine.start() }
        await host.waitUntilStartEntered()
        let t2 = Task { try await engine.start() }
        let t3 = Task { try await engine.start() }

        await Task.yield()
        #expect(host.startCallCount == 1)

        host.releaseStart()
        try await t1.value
        try await t2.value
        try await t3.value

        #expect(host.startCallCount == 1)
        #expect(engine.isStarted == true)
        await engine.shutdown()
    }

    @Test("Cancelling openTab() mid-flight closes newly created host tab and throws CancellationError")
    func cancelledOpenTabClosesHostTabWithoutLeak() async throws {
        let host = SlowAsyncMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        try await engine.start()

        host.blockCreateTab()
        let openTask = Task { try await engine.openTab() }
        await host.waitUntilCreateTabEntered()

        openTask.cancel()
        host.releaseCreateTab()

        var caughtCancellation = false
        do {
            _ = try await openTask.value
        } catch is CancellationError {
            caughtCancellation = true
        }
        #expect(caughtCancellation == true)
        #expect(host.openTabs.isEmpty)
        #expect(host.closedTabIDs.count == 1)

        await engine.shutdown()
    }

    @Test("Concurrent shutdown() during openTab() closes the tab and throws CancellationError")
    func shutdownDuringOpenTabClosesHostTabAndCancels() async throws {
        let host = SlowAsyncMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        try await engine.start()

        host.blockCreateTab()
        let openTask = Task { try await engine.openTab() }
        await host.waitUntilCreateTabEntered()

        let shutdownTask = Task { await engine.shutdown() }
        await Task.yield()
        host.releaseCreateTab()

        var caughtCancellation = false
        do {
            _ = try await openTask.value
        } catch is CancellationError {
            caughtCancellation = true
        }
        await shutdownTask.value

        #expect(caughtCancellation == true)
        #expect(host.openTabs.isEmpty)
        #expect(engine.isStarted == false)
    }

    @Test("Dialog requests queue strictly FIFO, promote on next turn, and dismiss on tab close")
    func dialogQueueFIFOAndDismissOnInvalidate() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let d1 = FyreDialogRequest(id: 101, tabID: session.id, kind: .alert(message: "First"))
        let d2 = FyreDialogRequest(id: 102, tabID: session.id, kind: .confirm(message: "Second"))
        let d3 = FyreDialogRequest(id: 103, tabID: session.id, kind: .prompt(message: "Third", defaultText: "abc"))

        host.emitDialog(d1)
        host.emitDialog(d2)
        host.emitDialog(d3)

        #expect(await waitUntil { session.activeDialog == d1 && session.pendingDialogCount == 2 } == true)

        // Responding to #1 clears activeDialog immediately and promotes #2 on the next MainActor turn.
        session.respondToDialog(.accepted(text: nil))
        #expect(session.activeDialog == nil)
        #expect(await waitUntil { session.activeDialog == d2 } == true)
        #expect(session.pendingDialogCount == 1)

        // Closing the tab while #2 is active and #3 is queued sends .dismissed for BOTH.
        await engine.closeTab(session)
        #expect(session.activeDialog == nil)
        #expect(session.pendingDialogCount == 0)

        let allResponded = await waitUntil { host.recordedDialogResponses.count == 3 }
        #expect(allResponded == true)
        #expect(host.recordedDialogResponses == [
            .init(requestID: 101, response: .accepted(text: nil)),
            .init(requestID: 102, response: .dismissed),
            .init(requestID: 103, response: .dismissed),
        ])

        await engine.shutdown()
    }

    @Test("Serialized per-tab outbound pump delivers bursts of inputs to host in strict FIFO order")
    func outboundPumpMaintainsStrictFIFOOrder() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        for index in 0..<25 {
            session.dispatchCustomEvent(1, name: "evt-\(index)")
        }

        #expect(await waitUntil { host.recordedInputs.count == 25 } == true)
        let names = host.recordedInputs.compactMap { recorded -> String? in
            if case .customEvent(_, let name, _) = recorded.event { return name }
            return nil
        }
        #expect(names == (0..<25).map { "evt-\($0)" })

        await engine.shutdown()
    }

    @Test("Intervening incremental commits before navigation event preserve pendingOutgoingSnapshot and track lastFailedNavigationURL")
    func interveningIncrementalCommitPreservesOutgoingSnapshotAndTracksFailedURL() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let url1 = try #require(URL(string: "https://fyre.local/page1"))
        let url2 = try #require(URL(string: "https://fyre.local/page2"))
        let brokenURL = try #require(URL(string: "https://fyre.local/404"))

        // Initial page 1
        let root1 = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [FyreSubtreeNode(id: 2, kind: .text, textValue: "Page One DOM")]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root1)], sequence: 1)
        host.emitNavigation(
            FyreNavigationEvent(tabID: session.id, kind: .committed, url: url1, entryIndex: 0, entryKey: "p1")
        )
        #expect(await waitUntil { session.navigation.rootEntry?.id == "p1" } == true)

        // Page 2 reset commit arrives, followed by an incremental commit BEFORE page 2's navigation event!
        let root2 = FyreSubtreeNode(
            id: 10,
            kind: .document,
            children: [FyreSubtreeNode(id: 11, kind: .element, tagName: "VStack")]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: root2)], sequence: 2)
        host.emitOps(tabID: session.id, ops: [.setAttribute(nodeID: 11, name: "dataReady", value: "true")], sequence: 3)
        host.emitNavigation(
            FyreNavigationEvent(tabID: session.id, kind: .committed, url: url2, entryIndex: 1, entryKey: "p2")
        )

        #expect(await waitUntil { session.navigation.path.last?.id == "p2" } == true)
        #expect(session.navigation.snapshot(for: "p1")?.toFyreNode().textContent == "Page One DOM")

        // Navigation failure records lastFailedNavigationURL and clears on clearNavigationError().
        host.emitNavigationFailure(tabID: session.id, url: brokenURL, errorDescription: "404 Not Found")
        #expect(await waitUntil { session.lastFailedNavigationURL == brokenURL } == true)
        #expect(session.lastNavigationError == "404 Not Found")

        session.clearNavigationError()
        #expect(session.lastFailedNavigationURL == nil)
        #expect(session.lastNavigationError == nil)

        await engine.shutdown()
    }

    @Test("FyreTabSession.trackedGeometryCount updates reactively without polling and RefreshableModifier settles immediately on commit")
    func reactiveTrackedGeometryCountAndEventDrivenRefreshSettlement() async throws {
        let host = LocalVMLMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()
        _ = host.loadVML(#"<VStack id="root"><Text id="t1">Hello</Text></VStack>"#, into: session.id)
        #expect(await waitUntil { session.store.root != nil } == true)

        let rootNode = try #require(session.store.root?.children.first)
        let textNode = try #require(rootNode.children.first)
        #expect(session.trackedGeometryCount == 0)

        session.enqueueGeometryUpdate(
            node: rootNode,
            frame: FyreRect(x: 0, y: 0, width: 200, height: 80),
            isRendered: true,
            zOrderBase: 0,
            renderedText: nil
        )
        session.enqueueGeometryUpdate(
            node: textNode,
            frame: FyreRect(x: 8, y: 8, width: 120, height: 20),
            isRendered: true,
            zOrderBase: 0,
            renderedText: "Hello"
        )
        #expect(await waitUntil { session.trackedGeometryCount == 2 } == true)

        // Removing a node updates trackedGeometryCount on commit without any polling loop.
        host.emitOps(tabID: session.id, ops: [.removeNode(nodeID: textNode.id)])
        #expect(await waitUntil { session.trackedGeometryCount == 1 } == true)

        // RefreshableModifier settles immediately on the next commit (no artificial 150ms floor or polling).
        let seqBefore = session.store.lastSequence
        let clock = ContinuousClock()
        let start = clock.now
        let commitTask = Task {
            try? await Task.sleep(for: .milliseconds(10))
            host.emitOps(tabID: session.id, ops: [.setAttribute(nodeID: rootNode.id, name: "refreshed", value: "true")])
        }
        await RefreshableModifier.awaitRefreshSettlement(
            session: session,
            initialSequence: seqBefore,
            timeout: .seconds(2)
        )
        await commitTask.value
        let elapsed = start.duration(to: clock.now)
        #expect(session.store.lastSequence > seqBefore)
        #expect(elapsed < .milliseconds(500))

        // Invalidating resets trackedGeometryCount to 0.
        await engine.closeTab(session)
        #expect(session.trackedGeometryCount == 0)
        await engine.shutdown()
    }
}
