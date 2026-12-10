import Foundation
import Synchronization

/// Tier 1 deterministic mock implementation of ``FyreEngineHost`` for unit and integration tests.
///
/// Records every incoming host call behind a `Synchronization.Mutex` and provides synchronous
/// helper methods to drive delegate callbacks deterministically from any thread or actor.
public final class ProgrammaticMockHost: FyreEngineHost, Sendable {
    public struct RecordedInput: Sendable, Equatable {
        public let tabID: FyreTabID
        public let event: FyreInputEvent

        public init(tabID: FyreTabID, event: FyreInputEvent) {
            self.tabID = tabID
            self.event = event
        }
    }

    public enum NavigationAction: Sendable, Equatable {
        case navigate(url: URL)
        case reload
        case goBack
        case goForward
    }

    public struct RecordedNavigation: Sendable, Equatable {
        public let tabID: FyreTabID
        public let action: NavigationAction

        public init(tabID: FyreTabID, action: NavigationAction) {
            self.tabID = tabID
            self.action = action
        }
    }

    public struct RecordedDialogResponse: Sendable, Equatable {
        public let requestID: UInt64
        public let response: FyreDialogResponse

        public init(requestID: UInt64, response: FyreDialogResponse) {
            self.requestID = requestID
            self.response = response
        }
    }

    private struct State: Sendable {
        weak var delegate: (any FyreHostDelegate)?
        var isStarted: Bool = false
        var isShutdown: Bool = false
        var nextTabID: FyreTabID = 1
        var openTabs: [FyreTabID] = []
        var initialURLs: [FyreTabID: URL] = [:]
        var geometrySnapshots: [FyreTabID: GeometrySnapshot] = [:]
        var nextSequenceByTab: [FyreTabID: UInt64] = [:]
        var visibilityByTab: [FyreTabID: Bool] = [:]
        var viewportByTab: [FyreTabID: FyreViewportMetrics] = [:]
        var cssEnvByTab: [FyreTabID: FyreCSSEnv] = [:]

        var recordedInputs: [RecordedInput] = []
        var recordedNavigations: [RecordedNavigation] = []
        var recordedDialogResponses: [RecordedDialogResponse] = []
        var resyncRequestCount: Int = 0
        var resyncRequestedTabs: [FyreTabID] = []
        var layoutUpdateCount: Int = 0
        var layoutUpdatedTabs: [FyreTabID] = []
        var preferencesHistory: [FyreUserPreferences] = []
        var memoryPressureEvents: [FyreMemoryPressureLevel] = []
        var flushStorageCount: Int = 0
        var registeredCapabilities: [String: any FyreCapabilityProvider] = [:]
    }

    private let state: Mutex<State>

    public init() {
        self.state = Mutex(State())
    }

    // MARK: - FyreEngineHost

    public var delegate: (any FyreHostDelegate)? {
        get {
            state.withLock { $0.delegate }
        }
        set {
            state.withLock { $0.delegate = newValue }
        }
    }

    public func start() async throws {
        state.withLock { state in
            state.isStarted = true
            state.isShutdown = false
        }
    }

    public func shutdown() async {
        state.withLock { state in
            state.isStarted = false
            state.isShutdown = true
            state.openTabs.removeAll()
            state.initialURLs.removeAll()
            state.geometrySnapshots.removeAll()
            state.nextSequenceByTab.removeAll()
            state.visibilityByTab.removeAll()
            state.viewportByTab.removeAll()
            state.cssEnvByTab.removeAll()
        }
    }

    public func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        state.withLock { state in
            let tabID = state.nextTabID
            state.nextTabID &+= 1
            state.openTabs.append(tabID)
            if let initialURL {
                state.initialURLs[tabID] = initialURL
            }
            state.geometrySnapshots[tabID] = geometry
            state.nextSequenceByTab[tabID] = 1
            return tabID
        }
    }

    public func closeTab(_ tabID: FyreTabID) async {
        state.withLock { state in
            state.openTabs.removeAll { $0 == tabID }
            state.initialURLs.removeValue(forKey: tabID)
            state.geometrySnapshots.removeValue(forKey: tabID)
            state.nextSequenceByTab.removeValue(forKey: tabID)
            state.visibilityByTab.removeValue(forKey: tabID)
            state.viewportByTab.removeValue(forKey: tabID)
            state.cssEnvByTab.removeValue(forKey: tabID)
        }
    }

    public func navigate(tabID: FyreTabID, url: URL) async {
        state.withLock { state in
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .navigate(url: url)))
        }
    }

    public func reload(tabID: FyreTabID) async {
        state.withLock { state in
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .reload))
        }
    }

    public func goBack(tabID: FyreTabID) async {
        state.withLock { state in
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .goBack))
        }
    }

    public func goForward(tabID: FyreTabID) async {
        state.withLock { state in
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .goForward))
        }
    }

    public func requestResync(tabID: FyreTabID) async {
        state.withLock { state in
            state.resyncRequestCount += 1
            state.resyncRequestedTabs.append(tabID)
        }
    }

    public func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {
        state.withLock { state in
            state.recordedInputs.append(RecordedInput(tabID: tabID, event: event))
        }
    }

    public func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async {
        state.withLock { state in
            state.recordedDialogResponses.append(
                RecordedDialogResponse(requestID: requestID, response: response)
            )
        }
    }

    public func notifyLayoutUpdated(tabID: FyreTabID) async {
        state.withLock { state in
            state.layoutUpdateCount += 1
            state.layoutUpdatedTabs.append(tabID)
        }
    }

    public func setVisibility(tabID: FyreTabID, visible: Bool) async {
        state.withLock { state in
            state.visibilityByTab[tabID] = visible
        }
    }

    public func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async {
        state.withLock { state in
            state.viewportByTab[tabID] = metrics
        }
    }

    public func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async {
        state.withLock { state in
            state.cssEnvByTab[tabID] = env
        }
    }

    public func setPreferences(_ preferences: FyreUserPreferences) async {
        state.withLock { state in
            state.preferencesHistory.append(preferences)
        }
    }

    public func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async {
        state.withLock { state in
            state.memoryPressureEvents.append(level)
        }
    }

    public func flushStorage() async {
        state.withLock { state in
            state.flushStorageCount += 1
        }
    }

    public func registerCapability(_ provider: any FyreCapabilityProvider) async {
        state.withLock { state in
            state.registeredCapabilities[provider.capabilityID] = provider
        }
    }

    public func unregisterCapability(id: String) async {
        state.withLock { state in
            _ = state.registeredCapabilities.removeValue(forKey: id)
        }
    }

    // MARK: - Recorded State Inspection

    public var isStarted: Bool {
        state.withLock { $0.isStarted }
    }

    public var isShutdown: Bool {
        state.withLock { $0.isShutdown }
    }

    public var recordedInputs: [RecordedInput] {
        state.withLock { $0.recordedInputs }
    }

    public var recordedNavigations: [RecordedNavigation] {
        state.withLock { $0.recordedNavigations }
    }

    public var recordedDialogResponses: [RecordedDialogResponse] {
        state.withLock { $0.recordedDialogResponses }
    }

    public var resyncRequestCount: Int {
        state.withLock { $0.resyncRequestCount }
    }

    public var layoutUpdateCount: Int {
        state.withLock { $0.layoutUpdateCount }
    }

    public var preferencesHistory: [FyreUserPreferences] {
        state.withLock { $0.preferencesHistory }
    }

    public var memoryPressureEvents: [FyreMemoryPressureLevel] {
        state.withLock { $0.memoryPressureEvents }
    }

    public var flushStorageCount: Int {
        state.withLock { $0.flushStorageCount }
    }

    public var registeredCapabilities: [String: any FyreCapabilityProvider] {
        state.withLock { $0.registeredCapabilities }
    }

    public var openTabs: [FyreTabID] {
        state.withLock { $0.openTabs }
    }

    public func initialURL(for tabID: FyreTabID) -> URL? {
        state.withLock { $0.initialURLs[tabID] }
    }

    public func visibility(for tabID: FyreTabID) -> Bool? {
        state.withLock { $0.visibilityByTab[tabID] }
    }

    public func viewport(for tabID: FyreTabID) -> FyreViewportMetrics? {
        state.withLock { $0.viewportByTab[tabID] }
    }

    public func cssEnv(for tabID: FyreTabID) -> FyreCSSEnv? {
        state.withLock { $0.cssEnvByTab[tabID] }
    }

    // MARK: - Test Driving Helpers

    public func emitCommit(_ commit: RenderCommit) {
        let currentDelegate = state.withLock { state -> (any FyreHostDelegate)? in
            let next = commit.sequence &+ 1
            if let existing = state.nextSequenceByTab[commit.tabID] {
                if next > existing {
                    state.nextSequenceByTab[commit.tabID] = next
                }
            } else {
                state.nextSequenceByTab[commit.tabID] = next
            }
            return state.delegate
        }
        currentDelegate?.hostDidEmitCommit(commit)
    }

    @discardableResult
    public func emitOps(tabID: FyreTabID, ops: [RenderOp], sequence: UInt64? = nil) -> RenderCommit {
        let (commit, currentDelegate) = state.withLock { state -> (RenderCommit, (any FyreHostDelegate)?) in
            let seq: UInt64
            if let explicitSequence = sequence {
                seq = explicitSequence
                let next = explicitSequence &+ 1
                if let existing = state.nextSequenceByTab[tabID] {
                    if next > existing {
                        state.nextSequenceByTab[tabID] = next
                    }
                } else {
                    state.nextSequenceByTab[tabID] = next
                }
            } else {
                seq = state.nextSequenceByTab[tabID] ?? 1
                state.nextSequenceByTab[tabID] = seq &+ 1
            }
            let commit = RenderCommit(tabID: tabID, sequence: seq, ops: ops)
            return (commit, state.delegate)
        }
        currentDelegate?.hostDidEmitCommit(commit)
        return commit
    }

    public func emitNavigation(_ event: FyreNavigationEvent) {
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidEmitNavigation(event)
    }

    public func emitDialog(_ request: FyreDialogRequest) {
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidRequestDialog(request)
    }

    public func emitConsole(level: FyreConsoleLevel, message: String) {
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidEmitConsole(level: level, message: message)
    }

    public func emitNavigationFailure(tabID: FyreTabID, url: URL, errorDescription: String) {
        let currentDelegate = state.withLock { $0.delegate }
        currentDelegate?.hostDidFailNavigation(tabID: tabID, url: url, errorDescription: errorDescription)
    }

    public func geometrySnapshot(for tabID: FyreTabID) -> GeometrySnapshot? {
        state.withLock { $0.geometrySnapshots[tabID] }
    }

    public func resetRecordings() {
        state.withLock { state in
            state.recordedInputs.removeAll()
            state.recordedNavigations.removeAll()
            state.recordedDialogResponses.removeAll()
            state.resyncRequestCount = 0
            state.resyncRequestedTabs.removeAll()
            state.layoutUpdateCount = 0
            state.layoutUpdatedTabs.removeAll()
            state.preferencesHistory.removeAll()
            state.memoryPressureEvents.removeAll()
            state.flushStorageCount = 0
        }
    }
}
