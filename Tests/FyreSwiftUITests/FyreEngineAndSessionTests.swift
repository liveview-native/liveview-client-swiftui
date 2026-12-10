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
        #expect(await waitUntil { session.store.lastSequence == 1 } == true)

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
        #expect(await waitUntil { session.store.lastSequence == 6 } == true)
        #expect(session.store.node(for: 12)?.textValue == "Resynced")

        await engine.shutdown()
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
}
