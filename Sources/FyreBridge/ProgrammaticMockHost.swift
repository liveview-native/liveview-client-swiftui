import Foundation
import Synchronization

/// Errors raised by ``ProgrammaticMockHost`` lifecycle operations.
public enum ProgrammaticMockHostError: Error, Sendable, Equatable, CustomStringConvertible {
    case hostShutDown

    public var description: String {
        switch self {
        case .hostShutDown:
            return "ProgrammaticMockHost has been shut down; call start() before creating new tabs."
        }
    }
}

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

    private enum DeliveryEvent: Sendable {
        case commit(RenderCommit)
        case navigation(FyreNavigationEvent)
        case dialog(FyreDialogRequest)
        case console(level: FyreConsoleLevel, message: String)
        case navigationFailure(tabID: FyreTabID, failure: FyreNavigationFailure)
        case connectionState(tabID: FyreTabID, state: FyreConnectionState)
        case fontFace(FyreFontFacePayload)

        var tabID: FyreTabID? {
            switch self {
            case let .commit(commit):
                return commit.tabID
            case let .navigation(event):
                return event.tabID
            case let .dialog(request):
                return request.tabID
            case .console, .fontFace:
                return nil
            case let .navigationFailure(tabID, _):
                return tabID
            case let .connectionState(tabID, _):
                return tabID
            }
        }
    }

    /// Ring-buffer FIFO queue that immediately nils dequeued slots, compacts oversized idle buffers,
    /// and returns purged/evicted elements so callers can release them outside `Mutex`.
    private struct DeliveryQueue: Sendable {
        private static let retainedIdleCapacity = 64

        private var storage: [DeliveryEvent?] = []
        private var head: Int = 0
        private var count: Int = 0

        mutating func enqueue(_ event: DeliveryEvent) {
            if count == storage.count {
                grow()
            }
            let tailIndex = (head + count) & (storage.count - 1)
            storage[tailIndex] = event
            count += 1
        }

        mutating func dequeue() -> DeliveryEvent? {
            guard count > 0 else {
                compactIfIdle()
                return nil
            }
            let event = storage[head]
            storage[head] = nil
            head = (head + 1) & (storage.count - 1)
            count -= 1
            if count == 0 {
                compactIfIdle()
            }
            return event
        }

        mutating func purge(where shouldPurge: (DeliveryEvent) -> Bool) -> [DeliveryEvent] {
            guard count > 0 else {
                return []
            }
            let capacity = storage.count
            let mask = capacity - 1
            var purged: [DeliveryEvent] = []
            var writeOffset = 0
            for readOffset in 0..<count {
                let readIndex = (head + readOffset) & mask
                guard let item = storage[readIndex] else { continue }
                if shouldPurge(item) {
                    purged.append(item)
                    storage[readIndex] = nil
                } else {
                    if writeOffset != readOffset {
                        let writeIndex = (head + writeOffset) & mask
                        storage[writeIndex] = item
                        storage[readIndex] = nil
                    }
                    writeOffset += 1
                }
            }
            count = writeOffset
            if count == 0 {
                compactIfIdle()
            }
            return purged
        }

        mutating func removeAllReturningEvicted() -> [DeliveryEvent?] {
            let evicted = storage
            storage = []
            head = 0
            count = 0
            return evicted
        }

        private mutating func compactIfIdle() {
            guard count == 0 else { return }
            head = 0
            if storage.count > Self.retainedIdleCapacity {
                storage.removeAll(keepingCapacity: false)
            }
        }

        private mutating func grow() {
            let oldCapacity = storage.count
            let newCapacity = oldCapacity == 0 ? 16 : oldCapacity * 2
            var next = [DeliveryEvent?](repeating: nil, count: newCapacity)
            if oldCapacity > 0 {
                let mask = oldCapacity - 1
                for index in 0..<count {
                    let sourceIndex = (head + index) & mask
                    next[index] = storage[sourceIndex]
                    storage[sourceIndex] = nil
                }
            }
            storage = next
            head = 0
        }
    }

    public enum LifecycleEvent: Sendable, Equatable {
        case hostStart
        case devToolsStart(FyreDevToolsOptions)
        case devToolsStop
        case hostShutdown
    }

    private struct State: Sendable {
        weak var delegate: (any FyreHostDelegate)?
        var customImageResourceFetcher: (any FyreImageResourceFetcher)?
        var customFontResourceFetcher: (any FyreFontResourceFetcher)?
        var stubDevToolsInfo: FyreDevToolsInfo?
        var stubDevToolsStartError: (any Error)?
        var isStarted: Bool = false
        var isShutdown: Bool = false
        var nextTabID: FyreTabID = 1
        var openTabs: [FyreTabID] = []
        var openTabSet: Set<FyreTabID> = []
        var initialURLs: [FyreTabID: URL] = [:]
        var geometrySnapshots: [FyreTabID: GeometrySnapshot] = [:]
        var nextSequenceByTab: [FyreTabID: UInt64] = [:]
        var visibilityByTab: [FyreTabID: Bool] = [:]
        var viewportByTab: [FyreTabID: FyreViewportMetrics] = [:]
        var cssEnvByTab: [FyreTabID: FyreCSSEnv] = [:]

        var recordedInputs: [RecordedInput] = []
        var recordedNavigations: [RecordedNavigation] = []
        var recordedDialogResponses: [RecordedDialogResponse] = []
        var recordedDevToolsStarts: [FyreDevToolsOptions] = []
        var devToolsStopCount: Int = 0
        var lifecycleTrace: [LifecycleEvent] = []
        var resyncRequestCount: Int = 0
        var layoutUpdateCount: Int = 0
        var preferencesHistory: [FyreUserPreferences] = []
        var clientProfileHistory: [FyreClientProfile] = []
        var recordedReachabilityStates: [FyreReachabilityState] = []
        var dialectCapabilities: FyreDialectCapabilities?
        var dialectCapabilitiesUpdateCount: Int = 0
        var memoryPressureEvents: [FyreMemoryPressureLevel] = []
        var flushStorageCount: Int = 0
        var registeredCapabilities: [String: any FyreCapabilityProvider] = [:]

        var pendingDeliveries = DeliveryQueue()
        var isDelivering: Bool = false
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

    public var imageResourceFetcher: (any FyreImageResourceFetcher)? {
        get {
            state.withLock { $0.customImageResourceFetcher }
        }
        set {
            let evicted: (any FyreImageResourceFetcher)? = state.withLock { state in
                let old = state.customImageResourceFetcher
                state.customImageResourceFetcher = newValue
                return old
            }
            withExtendedLifetime(evicted) {}
        }
    }

    public var fontResourceFetcher: (any FyreFontResourceFetcher)? {
        get {
            state.withLock { $0.customFontResourceFetcher }
        }
        set {
            let evicted: (any FyreFontResourceFetcher)? = state.withLock { state in
                let old = state.customFontResourceFetcher
                state.customFontResourceFetcher = newValue
                return old
            }
            withExtendedLifetime(evicted) {}
        }
    }

    public func setStubDevToolsInfo(_ info: FyreDevToolsInfo?) {
        state.withLock { $0.stubDevToolsInfo = info }
    }

    public func setStubDevToolsStartError(_ error: (any Error)?) {
        state.withLock { $0.stubDevToolsStartError = error }
    }

    public func start() async throws {
        state.withLock { state in
            state.isStarted = true
            state.isShutdown = false
            state.lifecycleTrace.append(.hostStart)
        }
    }

    public func startDevTools(_ options: FyreDevToolsOptions) async throws -> FyreDevToolsInfo? {
        try state.withLock { state in
            guard !state.isShutdown else {
                throw ProgrammaticMockHostError.hostShutDown
            }
            state.recordedDevToolsStarts.append(options)
            state.lifecycleTrace.append(.devToolsStart(options))
            if let error = state.stubDevToolsStartError {
                throw error
            }
            if let stub = state.stubDevToolsInfo {
                return stub
            }
            let effectivePort: UInt16 = options.port == 0 ? 9222 : options.port
            let inspectorURL = URL(string: "ws://\(options.host):\(effectivePort)/devtools/browser/mock")
            let mcpURL: URL? = options.enableMCP
                ? URL(string: "http://\(options.host):\(options.mcpPort == 0 ? 9223 : options.mcpPort)/mcp")
                : nil
            return FyreDevToolsInfo(
                inspectorURL: inspectorURL,
                frontendURL: URL(string: "http://\(options.host):\(effectivePort)/json"),
                mcpURL: mcpURL,
                port: effectivePort
            )
        }
    }

    public func stopDevTools() async {
        state.withLock { state in
            state.devToolsStopCount += 1
            state.lifecycleTrace.append(.devToolsStop)
        }
    }

    public func shutdown() async {
        let evicted: (
            [FyreTabID: GeometrySnapshot],
            [String: any FyreCapabilityProvider],
            [DeliveryEvent?]
        ) = state.withLock { state in
            state.isStarted = false
            state.isShutdown = true
            state.lifecycleTrace.append(.hostShutdown)
            state.openTabs.removeAll()
            state.openTabSet.removeAll()
            state.initialURLs.removeAll()
            let oldGeometries = state.geometrySnapshots
            state.geometrySnapshots = [:]
            state.nextSequenceByTab.removeAll()
            state.visibilityByTab.removeAll()
            state.viewportByTab.removeAll()
            state.cssEnvByTab.removeAll()
            let oldCapabilities = state.registeredCapabilities
            state.registeredCapabilities = [:]
            let oldDeliveries = state.pendingDeliveries.removeAllReturningEvicted()
            return (oldGeometries, oldCapabilities, oldDeliveries)
        }
        withExtendedLifetime(evicted) {}
    }

    public func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let (tabID, replacedGeometry): (FyreTabID, GeometrySnapshot?) = try state.withLock { state in
            guard !state.isShutdown else {
                throw ProgrammaticMockHostError.hostShutDown
            }
            var candidate = state.nextTabID == 0 ? 1 : state.nextTabID
            while state.openTabSet.contains(candidate) {
                candidate = candidate == UInt64.max ? 1 : candidate &+ 1
            }
            state.nextTabID = candidate == UInt64.max ? 1 : candidate &+ 1
            state.openTabs.append(candidate)
            state.openTabSet.insert(candidate)
            if let initialURL {
                state.initialURLs[candidate] = initialURL
            }
            let previousGeometry = state.geometrySnapshots.updateValue(geometry, forKey: candidate)
            state.nextSequenceByTab[candidate] = 1
            return (candidate, previousGeometry)
        }
        withExtendedLifetime(replacedGeometry) {}
        return tabID
    }

    public func closeTab(_ tabID: FyreTabID) async {
        let evicted: (GeometrySnapshot?, [DeliveryEvent]) = state.withLock { state in
            state.openTabs.removeAll { $0 == tabID }
            state.openTabSet.remove(tabID)
            state.initialURLs.removeValue(forKey: tabID)
            let oldGeometry = state.geometrySnapshots.removeValue(forKey: tabID)
            state.nextSequenceByTab.removeValue(forKey: tabID)
            state.visibilityByTab.removeValue(forKey: tabID)
            state.viewportByTab.removeValue(forKey: tabID)
            state.cssEnvByTab.removeValue(forKey: tabID)
            let purgedDeliveries = state.pendingDeliveries.purge { $0.tabID == tabID }
            return (oldGeometry, purgedDeliveries)
        }
        withExtendedLifetime(evicted) {}
    }

    public func navigate(tabID: FyreTabID, url: URL) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .navigate(url: url)))
        }
    }

    public func reload(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .reload))
        }
    }

    public func goBack(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .goBack))
        }
    }

    public func goForward(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.recordedNavigations.append(RecordedNavigation(tabID: tabID, action: .goForward))
        }
    }

    public func requestResync(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.resyncRequestCount += 1
        }
    }

    public func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.recordedInputs.append(RecordedInput(tabID: tabID, event: event))
        }
    }

    public func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.recordedDialogResponses.append(
                RecordedDialogResponse(requestID: requestID, response: response)
            )
        }
    }

    public func notifyLayoutUpdated(tabID: FyreTabID) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.layoutUpdateCount += 1
        }
    }

    public func setVisibility(tabID: FyreTabID, visible: Bool) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.visibilityByTab[tabID] = visible
        }
    }

    public func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.viewportByTab[tabID] = metrics
        }
    }

    public func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async {
        state.withLock { state in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else { return }
            state.cssEnvByTab[tabID] = env
        }
    }

    public func setPreferences(_ preferences: FyreUserPreferences) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.preferencesHistory.append(preferences)
        }
    }

    public func setClientProfile(_ profile: FyreClientProfile) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.clientProfileHistory.append(profile)
        }
    }

    public func setNetworkReachability(_ reachability: FyreReachabilityState) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.recordedReachabilityStates.append(reachability)
        }
    }

    public func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.memoryPressureEvents.append(level)
        }
    }

    public func flushStorage() async {
        state.withLock { state in
            guard !state.isShutdown else { return }
            state.flushStorageCount += 1
        }
    }

    public func registerCapability(_ provider: any FyreCapabilityProvider) async {
        let capabilityID = provider.capabilityID
        let evicted: (any FyreCapabilityProvider)? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            return state.registeredCapabilities.updateValue(provider, forKey: capabilityID)
        }
        withExtendedLifetime(evicted) {}
    }

    public func unregisterCapability(id: String) async {
        let evicted: (any FyreCapabilityProvider)? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            return state.registeredCapabilities.removeValue(forKey: id)
        }
        withExtendedLifetime(evicted) {}
    }

    public func setDialectCapabilities(_ capabilities: FyreDialectCapabilities) async {
        let evicted: FyreDialectCapabilities? = state.withLock { state in
            guard !state.isShutdown else { return nil }
            let previous = state.dialectCapabilities
            state.dialectCapabilities = capabilities
            state.dialectCapabilitiesUpdateCount += 1
            return previous
        }
        withExtendedLifetime(evicted) {}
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

    public var recordedDevToolsStarts: [FyreDevToolsOptions] {
        state.withLock { $0.recordedDevToolsStarts }
    }

    public var devToolsStopCount: Int {
        state.withLock { $0.devToolsStopCount }
    }

    public var lifecycleTrace: [LifecycleEvent] {
        state.withLock { $0.lifecycleTrace }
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

    public var clientProfileHistory: [FyreClientProfile] {
        state.withLock { $0.clientProfileHistory }
    }

    public var recordedReachabilityStates: [FyreReachabilityState] {
        state.withLock { $0.recordedReachabilityStates }
    }

    public var dialectCapabilities: FyreDialectCapabilities? {
        state.withLock { $0.dialectCapabilities }
    }

    public var dialectCapabilitiesUpdateCount: Int {
        state.withLock { $0.dialectCapabilitiesUpdateCount }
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
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.openTabSet.contains(commit.tabID) else {
                return false
            }
            Self.advanceNextSequence(for: commit.tabID, after: commit.sequence, in: &state)
            return Self.enqueueDelivery(.commit(commit), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    @discardableResult
    public func emitOps(tabID: FyreTabID, ops: [RenderOp], sequence: UInt64? = nil) -> RenderCommit {
        let (commit, shouldDrain) = state.withLock { state -> (RenderCommit, Bool) in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else {
                return (RenderCommit(tabID: tabID, sequence: 0, ops: []), false)
            }
            let seq: UInt64
            if let explicitSequence = sequence {
                seq = explicitSequence
                Self.advanceNextSequence(for: tabID, after: explicitSequence, in: &state)
            } else {
                let current = state.nextSequenceByTab[tabID] ?? 1
                seq = current == 0 ? 1 : current
                state.nextSequenceByTab[tabID] = seq == UInt64.max ? 1 : seq &+ 1
            }
            let commit = RenderCommit(tabID: tabID, sequence: seq, ops: ops)
            let shouldDrain = Self.enqueueDelivery(.commit(commit), in: &state)
            return (commit, shouldDrain)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
        return commit
    }

    public func emitNavigation(_ event: FyreNavigationEvent) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.openTabSet.contains(event.tabID) else {
                return false
            }
            return Self.enqueueDelivery(.navigation(event), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func emitDialog(_ request: FyreDialogRequest) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.openTabSet.contains(request.tabID) else {
                return false
            }
            return Self.enqueueDelivery(.dialog(request), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func emitConsole(level: FyreConsoleLevel, message: String) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown else {
                return false
            }
            return Self.enqueueDelivery(.console(level: level, message: message), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func emitNavigationFailure(tabID: FyreTabID, url: URL, errorDescription: String) {
        emitNavigationFailure(
            tabID: tabID,
            failure: FyreNavigationFailure(
                url: url,
                message: errorDescription,
                statusCode: nil,
                isOffline: false
            )
        )
    }

    public func emitNavigationFailure(tabID: FyreTabID, failure: FyreNavigationFailure) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else {
                return false
            }
            return Self.enqueueDelivery(
                .navigationFailure(tabID: tabID, failure: failure),
                in: &state
            )
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func emitConnectionState(tabID: FyreTabID, state connectionState: FyreConnectionState) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown, state.openTabSet.contains(tabID) else {
                return false
            }
            return Self.enqueueDelivery(
                .connectionState(tabID: tabID, state: connectionState),
                in: &state
            )
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    public func geometrySnapshot(for tabID: FyreTabID) -> GeometrySnapshot? {
        state.withLock { $0.geometrySnapshots[tabID] }
    }

    public func resetRecordings() {
        state.withLock { state in
            state.recordedInputs.removeAll()
            state.recordedNavigations.removeAll()
            state.recordedDialogResponses.removeAll()
            state.recordedDevToolsStarts.removeAll()
            state.devToolsStopCount = 0
            state.lifecycleTrace.removeAll()
            state.resyncRequestCount = 0
            state.layoutUpdateCount = 0
            state.preferencesHistory.removeAll()
            state.clientProfileHistory.removeAll()
            state.recordedReachabilityStates.removeAll()
            state.dialectCapabilitiesUpdateCount = 0
            state.memoryPressureEvents.removeAll()
            state.flushStorageCount = 0
        }
    }

    // MARK: - Internal Delivery & Sequence Helpers

    private static func advanceNextSequence(for tabID: FyreTabID, after sequence: UInt64, in state: inout State) {
        if sequence == UInt64.max {
            state.nextSequenceByTab[tabID] = 1
        } else {
            let next = sequence &+ 1
            if let existing = state.nextSequenceByTab[tabID] {
                if next > existing {
                    state.nextSequenceByTab[tabID] = next
                }
            } else {
                state.nextSequenceByTab[tabID] = next
            }
        }
    }

    private static func enqueueDelivery(_ event: DeliveryEvent, in state: inout State) -> Bool {
        guard state.delegate != nil else {
            return false
        }
        state.pendingDeliveries.enqueue(event)
        if !state.isDelivering {
            state.isDelivering = true
            return true
        }
        return false
    }

    public func emitFontFace(_ payload: FyreFontFacePayload) {
        let shouldDrain = state.withLock { state -> Bool in
            guard !state.isShutdown else { return false }
            return Self.enqueueDelivery(.fontFace(payload), in: &state)
        }
        if shouldDrain {
            drainDeliveriesLoop()
        }
    }

    private func drainDeliveriesLoop() {
        while true {
            let next: (DeliveryEvent, (any FyreHostDelegate)?)? = state.withLock { state in
                guard let event = state.pendingDeliveries.dequeue() else {
                    state.isDelivering = false
                    return nil
                }
                return (event, state.delegate)
            }

            guard let (event, currentDelegate) = next else {
                return
            }
            guard let currentDelegate else {
                continue
            }

            switch event {
            case let .commit(commit):
                currentDelegate.hostDidEmitCommit(commit)
            case let .navigation(navEvent):
                currentDelegate.hostDidEmitNavigation(navEvent)
            case let .dialog(request):
                currentDelegate.hostDidRequestDialog(request)
            case let .console(level, message):
                currentDelegate.hostDidEmitConsole(level: level, message: message)
            case let .navigationFailure(tabID, failure):
                currentDelegate.hostDidFailNavigation(tabID: tabID, failure: failure)
            case let .connectionState(tabID, connectionState):
                currentDelegate.hostDidChangeConnectionState(tabID: tabID, state: connectionState)
            case let .fontFace(payload):
                currentDelegate.hostDidDeclareFontFace(payload)
            }
        }
    }
}
