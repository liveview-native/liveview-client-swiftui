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
}
