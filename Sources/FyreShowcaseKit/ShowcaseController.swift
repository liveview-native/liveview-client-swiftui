import CoreText
import Foundation
import Observation
import os
import SwiftUI
import Synchronization
import FyreBridge
import FyreSwiftUI

/// Showcase resource fetcher serving real CoreText-readable SFNT bytes for deterministic
/// `https://fonts.fyre.local/*` demos while delegating arbitrary `http`/`https` URLs to
/// `FyreDefaultFontFetcher` for live remote `.ttf`/`.otf` downloads.
private final class ShowcaseFontResourceFetcher: FyreFontResourceFetcher, Sendable {
    private let fallback = FyreDefaultFontFetcher()

    func fetchFontData(from url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse {
        if url.host?.lowercased() == "fonts.fyre.local" {
            let candidates: [String]
            switch url.path.lowercased() {
            case "/editorial.ttf":
                candidates = ["Didot", "Georgia", "Baskerville", "Palatino-Roman", "TimesNewRomanPSMT"]
            case "/editorial-italic.ttf":
                candidates = ["Didot-Italic", "Georgia-Italic", "Baskerville-Italic", "Palatino-Italic", "TimesNewRomanPS-ItalicMT"]
            case "/typewriter.ttf":
                candidates = ["AmericanTypewriter", "Chalkduster", "CourierNewPSMT", "Menlo-Regular"]
            default:
                throw FyreFontRegistrationError.invalidHTTPStatus(404)
            }
            guard let loaded = Self.loadInstalledFontBytes(candidates: candidates) else {
                throw FyreFontRegistrationError.invalidFontData
            }
            if loaded.data.count > maxBytes {
                throw FyreFontRegistrationError.dataTooLarge(limitBytes: maxBytes)
            }
            return FyreFontFetchResponse(
                data: loaded.data,
                mimeType: loaded.mimeType,
                statusCode: 200
            )
        }
        return try await fallback.fetchFontData(from: url, maxBytes: maxBytes)
    }

    private static func loadInstalledFontBytes(candidates: [String]) -> (data: Data, mimeType: String)? {
        for name in candidates {
            let ctFont = CTFontCreateWithName(name as CFString, 16, nil)
            let resolvedPS = CTFontCopyPostScriptName(ctFont) as String
            guard resolvedPS.lowercased().contains(name.prefix(5).lowercased()) else {
                continue
            }
            guard let fontURL = CTFontCopyAttribute(ctFont, kCTFontURLAttribute) as? URL,
                  fontURL.isFileURL,
                  let data = try? Data(contentsOf: fontURL),
                  !data.isEmpty else {
                continue
            }
            let mime: String
            switch fontURL.pathExtension.lowercased() {
            case "otf": mime = "font/otf"
            case "ttc": mime = "font/collection"
            default: mime = "font/ttf"
            }
            return (data, mime)
        }
        return nil
    }
}

/// Deliberate view builder error thrown by `<SimulatedCrashView>` in the Resiliency & Diagnostics Lab.
private struct SimulatedShowcaseViewError: LocalizedError {
    var errorDescription: String? {
        "SimulatedCrashView intentionally threw an error to demonstrate FyreSwiftUI fault isolation."
    }
}

/// Thread-safe bridge forwarding `@Sendable` host input callbacks into a cancellable FIFO `AsyncStream`.
private final class InputStreamBox: Sendable {
    private let storage = Mutex<AsyncStream<(FyreTabID, FyreInputEvent)>.Continuation?>(nil)

    func replace(with continuation: AsyncStream<(FyreTabID, FyreInputEvent)>.Continuation?) {
        let previous = storage.withLock { current -> AsyncStream<(FyreTabID, FyreInputEvent)>.Continuation? in
            let old = current
            current = continuation
            return old
        }
        previous?.finish()
    }

    func yield(tabID: FyreTabID, event: FyreInputEvent) {
        storage.withLock { current in
            _ = current?.yield((tabID, event))
        }
    }

    func finish() {
        replace(with: nil)
    }
}

/// Thread-safe bridge forwarding `@Sendable` host dialog responses into a cancellable FIFO `AsyncStream`.
private final class DialogResponseStreamBox: Sendable {
    private let storage = Mutex<AsyncStream<(UInt64, FyreDialogResponse)>.Continuation?>(nil)

    func replace(with continuation: AsyncStream<(UInt64, FyreDialogResponse)>.Continuation?) {
        let previous = storage.withLock { current -> AsyncStream<(UInt64, FyreDialogResponse)>.Continuation? in
            let old = current
            current = continuation
            return old
        }
        previous?.finish()
    }

    func yield(requestID: UInt64, response: FyreDialogResponse) {
        storage.withLock { current in
            _ = current?.yield((requestID, response))
        }
    }

    func finish() {
        replace(with: nil)
    }
}

/// Thread-safe reference box holding ``DeviceNativeShowcaseState`` across host route handlers.
private final class DeviceNativeStateBox: Sendable {
    private let lock = Mutex(DeviceNativeShowcaseState())

    func read() -> DeviceNativeShowcaseState {
        lock.withLock { $0 }
    }

    @discardableResult
    func mutate<R: Sendable>(_ body: (inout DeviceNativeShowcaseState) -> R) -> R {
        lock.withLock { body(&$0) }
    }
}

/// Thread-safe bridge forwarding `@Sendable` host client-profile updates into a cancellable FIFO `AsyncStream`.
private final class ClientProfileStreamBox: Sendable {
    private let storage = Mutex<AsyncStream<FyreClientProfile>.Continuation?>(nil)

    func replace(with continuation: AsyncStream<FyreClientProfile>.Continuation?) {
        let previous = storage.withLock { current -> AsyncStream<FyreClientProfile>.Continuation? in
            let old = current
            current = continuation
            return old
        }
        previous?.finish()
    }

    func yield(_ profile: FyreClientProfile) {
        storage.withLock { current in
            _ = current?.yield(profile)
        }
    }

    func finish() {
        replace(with: nil)
    }
}

/// Lock-protected one-shot continuation signal used to await `@Observable` sequence updates without busy-spinning.
private final class SignalContinuation: Sendable {
    private struct State: Sendable {
        var isResumed: Bool = false
        var continuation: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())

    func install(_ continuation: CheckedContinuation<Void, Never>) {
        let immediate = state.withLock { state -> CheckedContinuation<Void, Never>? in
            if state.isResumed {
                return continuation
            }
            state.continuation = continuation
            return nil
        }
        immediate?.resume()
    }

    func resume() {
        let pending = state.withLock { state -> CheckedContinuation<Void, Never>? in
            guard !state.isResumed else { return nil }
            state.isResumed = true
            let continuation = state.continuation
            state.continuation = nil
            return continuation
        }
        pending?.resume()
    }
}

/// Shared observable controller powering both `FyrePreviewApp` (SwiftPM CLI) and
/// the multiplatform `FyreShowcase` Xcode app (iPhone, iPad, Mac, Vision Pro, Apple TV, Apple Watch).
@Observable
@MainActor
public final class ShowcaseController {
    private static let logger = Logger(subsystem: "dev.fyre.showcase", category: "app")
    private static let commitWaitTimeout: Duration = .seconds(2)
    private static let commitWaitSliceTimeout: Duration = .milliseconds(50)
    private static let maxBenchmarkSamples = 200

    public let host: LocalVMLMockHost
    public let engine: FyreEngine
    public let reachability = FyreReachabilityMonitor()

    public var selectedRoute: ShowcaseRoute = .counter {
        didSet {
            if selectedRoute != .lifecycleAndPWA && isLifecycleOfflineSimulated {
                setLifecycleOffline(false)
            }
        }
    }
    /// The most recently ready route whose session is safe to keep on screen while
    /// a newly selected route finishes its ~1-4ms async `openTab` (avoids tearing down
    /// the current screen for a spinner flash without pre-opening unvisited tabs).
    public private(set) var displayedRoute: ShowcaseRoute?
    public var showVMLInspector: Bool = false
    public var sessionsByRoute: [ShowcaseRoute: FyreTabSession] = [:]
    public var startupError: String?
    /// Whether simulated offline mode is currently active for the Lifecycle & PWA showcase.
    public private(set) var isLifecycleOfflineSimulated: Bool = false

    /// Latest measured commit-to-apply latency in milliseconds across all tabs.
    public var latestCommitLatencyMs: Double?

    /// Recorded 200-op benchmark burst latencies in milliseconds.
    public var benchmarkSamplesMs: [Double] = [] {
        didSet {
            recomputeBenchmarkPercentiles()
        }
    }
    /// Cached nearest-rank p50 latency in milliseconds, updated only when `benchmarkSamplesMs` mutates.
    public private(set) var benchmarkP50Ms: Double?
    /// Cached nearest-rank p95 latency in milliseconds, updated only when `benchmarkSamplesMs` mutates.
    public private(set) var benchmarkP95Ms: Double?
    public var benchmarkBurstCount: Int = 0
    public var isRunningBenchmark: Bool = false

    private struct LiveVMLOverride: Equatable {
        let rootNodeID: FyreNodeID?
        let vml: String
    }

    private struct TabElementIndex {
        let rootNodeID: FyreNodeID
        var elementsByID: [String: FyreNodeID]
    }

    /// Tracked dynamic VML source overrides for screens that regenerate full VML (Collections filter, Resiliency Lab).
    private var liveVMLOverrides: [ShowcaseRoute: LiveVMLOverride] = [:]

    @ObservationIgnored
    private let signposter = OSSignposter(subsystem: "dev.fyre.showcase", category: "benchmark")

    // Counter state
    @ObservationIgnored private var counterValue: Int = 0
    @ObservationIgnored private var counterInteractionCount: Int = 0
    @ObservationIgnored private var counterHistoryEntries: [String] = ["0"]

    // Buttons & Menus state
    @ObservationIgnored private var activeFormattingControls: Set<String> = []

    // Indicators state
    @ObservationIgnored private var progressValue: Double = 0.65
    @ObservationIgnored private var indicatorsRetryCount: Int = 0

    // Collections state
    @ObservationIgnored private var collectionsFilter: String = "all"
    @ObservationIgnored private var collectionsSelectedRow: String?

    // Graphics & Effects state
    @ObservationIgnored private var gfxTrimPercent: Double = 72
    @ObservationIgnored private var gfxRotationDegrees: Double = 0
    @ObservationIgnored private var gfxOpacityPercent: Double = 100
    @ObservationIgnored private var gfxBlurRadius: Double = 0

    // Animations & Motion state
    @ObservationIgnored private var animActiveTab: String = "springs"
    @ObservationIgnored private var animHeroExpanded: Bool = false
    @ObservationIgnored private var animRaceFinished: Bool = false
    @ObservationIgnored private var animRaceTick: Int = 0
    @ObservationIgnored private var animWaveLifted: Bool = false
    @ObservationIgnored private var animWaveTick: Int = 0
    @ObservationIgnored private var animKeyframeTicks: [String: Int] = [:]
    @ObservationIgnored private var animOdometerValue: Int = 1_024
    @ObservationIgnored private var animOdometerTick: Int = 0
    @ObservationIgnored private var animCardFlipped: Bool = false
    @ObservationIgnored private var animSymbolTick: Int = 0

    // Images & Media state
    @ObservationIgnored private var mediaVarPercent: Double = 65
    @ObservationIgnored private var asyncImageLoaded: Bool = false

    // Typography Remote Font state
    @ObservationIgnored private var customFontURLText: String = ""

    // View Style Sheets (VSS) state
    @ObservationIgnored private var vssIsCompact: Bool = false
    @ObservationIgnored private var vssIsHighlighted: Bool = false
    @ObservationIgnored private var vssIsUnstyled: Bool = false
    @ObservationIgnored private var vssThemeIndex: Int = 0
    @ObservationIgnored private var vssPadIndex: Int = 1 // 0 -> "10", 1 -> "16", 2 -> "24"

    // Lifecycle & PWA state
    @ObservationIgnored private var lifecycleCounterValue: Int = 0

    // Device Native (Accept-negotiated) state
    @ObservationIgnored private let deviceNativeStateBox = DeviceNativeStateBox()
    @ObservationIgnored private var lastRenderedDeviceNativeProfile: FyreClientProfile?
    @ObservationIgnored public var onOpenVisionVolume: (@MainActor () -> Void)?
    @ObservationIgnored public var onToggleVisionImmersive: (@MainActor () -> Void)?

    // Dialog tracking
    @ObservationIgnored private var nextDialogID: UInt64 = 1
    @ObservationIgnored private var pendingDialogTabs: [UInt64: (tabID: FyreTabID, kindLabel: String)] = [:]

    // Per-tab O(1) element ID index avoiding full-tree host materialization on slider ticks and inputs
    @ObservationIgnored private var elementIndexByTab: [FyreTabID: TabElementIndex] = [:]

    // Lifecycle & concurrency coalescing
    @ObservationIgnored private var hasRegisteredHostHandlers: Bool = false
    @ObservationIgnored private var startTask: Task<Void, Error>?
    @ObservationIgnored private var shutdownTask: Task<Void, Never>?
    @ObservationIgnored private var inFlightSessions: [ShowcaseRoute: Task<FyreTabSession?, Never>] = [:]
    @ObservationIgnored private let inputStreamBox = InputStreamBox()
    @ObservationIgnored private var inputConsumerTask: Task<Void, Never>?
    @ObservationIgnored private let dialogResponseStreamBox = DialogResponseStreamBox()
    @ObservationIgnored private var dialogResponseConsumerTask: Task<Void, Never>?
    @ObservationIgnored private let clientProfileStreamBox = ClientProfileStreamBox()
    @ObservationIgnored private var clientProfileConsumerTask: Task<Void, Never>?
    @ObservationIgnored private var benchmarkTask: Task<Void, Never>?
    @ObservationIgnored private var benchmarkGeneration: UInt64 = 0

    public init() {
        let localHost = LocalVMLMockHost()
        localHost.fontResourceFetcher = ShowcaseFontResourceFetcher()
        ShowcaseFixtures.registerAllRoutes(on: localHost)

        let stateBox = self.deviceNativeStateBox
        localHost.registerDynamicRoute(ShowcaseRoute.deviceNative.rawValue) { _, acceptHeader, parsed in
            let state = stateBox.read()
            return ShowcaseFixtures.deviceNativeVML(
                acceptHeader: acceptHeader,
                parsed: parsed,
                state: state
            )
        }

        let registry = FyreElementRegistry.standard()
        registry.registerThrowingView("SimulatedCrashView") { _ -> AnyView in
            throw SimulatedShowcaseViewError()
        }

        let bundledLifecycleTemplates = (try? FyreLifecycleTemplateSet(
            vml: ShowcaseFixtures.bundledLifecycleVML,
            source: .bundled
        )) ?? FyreLifecycleTemplateSet()

        self.host = localHost
        self.engine = FyreEngine(
            host: localHost,
            registry: registry,
            bundledLifecycleTemplates: bundledLifecycleTemplates
        )

        if let initialRoute = Self.routeFromLaunchArguments() {
            self.selectedRoute = initialRoute
        }

        registerHostHandlers()
        startEventConsumers()
    }

    public static func routeFromLaunchArguments() -> ShowcaseRoute? {
        routeFromArguments(ProcessInfo.processInfo.arguments)
    }

    /// Parses either `--route /path` (or `--route path`) and `--route=/path` (or `--route=path`) from `args`.
    public static func routeFromArguments(_ args: [String]) -> ShowcaseRoute? {
        for idx in args.indices {
            let arg = args[idx]
            let raw: String?
            if arg == "--route", args.indices.contains(idx + 1) {
                raw = args[idx + 1]
            } else if arg.hasPrefix("--route=") {
                raw = String(arg.dropFirst("--route=".count))
            } else {
                raw = nil
            }
            if let raw, !raw.isEmpty {
                let normalized = raw.hasPrefix("/") ? raw : "/\(raw)"
                if let route = ShowcaseRoute(rawValue: normalized) {
                    return route
                }
            }
        }
        return nil
    }

    public var activeSession: FyreTabSession? {
        sessionsByRoute[selectedRoute]
    }

    /// Session to render for `selectedRoute`: uses the selected route's session once open,
    /// or retains the previously displayed session during the ~1-4ms async tab open so
    /// switching demos transitions directly from screen A to screen B with zero spinner flash.
    public var displayedSession: FyreTabSession? {
        if let active = sessionsByRoute[selectedRoute] {
            return active
        }
        if let displayedRoute, let fallback = sessionsByRoute[displayedRoute] {
            return fallback
        }
        return nil
    }

    /// Updates `selectedRoute` and immediately begins opening its session on demand if needed.
    public func selectRoute(_ route: ShowcaseRoute) {
        if route != .lifecycleAndPWA && isLifecycleOfflineSimulated {
            setLifecycleOffline(false)
        }
        selectedRoute = route
        if sessionsByRoute[route] != nil {
            displayedRoute = route
            return
        }
        Task { @MainActor [weak self] in
            await self?.ensureStartedAndOpen(route)
        }
    }

    /// Synchronizes `displayedRoute` when `selectedRoute` is mutated directly (e.g. bindings/tests).
    public func syncDisplayedRouteIfReady(for route: ShowcaseRoute) {
        if route != .lifecycleAndPWA && isLifecycleOfflineSimulated {
            setLifecycleOffline(false)
        }
        if sessionsByRoute[route] != nil {
            displayedRoute = route
        }
    }

    // MARK: - Lifecycle & PWA Simulator

    /// Canonical origin key used to scope persisted `<head>` lifecycle templates for `/lifecycle`.
    public var lifecycleOriginKey: String {
        FyreLifecycleTemplateStore.originKey(for: ShowcaseRoute.lifecycleAndPWA.url) ?? "fyre://showcase"
    }

    /// Human-readable label for the highest-priority template tier currently active for `/lifecycle`.
    public var activeLifecycleTemplateTierLabel: String {
        _ = engine.lifecycleTemplates.revision
        switch engine.lifecycleTemplates.template(for: .disconnected, origin: lifecycleOriginKey)?.source {
        case .liveRemoteHead:
            return "Remote <head> (Tier 1)"
        case .cachedRemoteHead:
            return "Disk Cache (Tier 2)"
        case .bundled:
            return "App-Bundled (Tier 3)"
        case .builtIn, nil:
            return "Built-in (Tier 4)"
        }
    }

    /// Human-readable label for the live connection state of the `/lifecycle` tab session.
    public var activeLifecycleConnectionStateLabel: String {
        switch sessionsByRoute[.lifecycleAndPWA]?.connectionState {
        case .launch:
            return "Launch"
        case .connecting:
            return "Connecting"
        case .connected:
            return isLifecycleOfflineSimulated ? "Connected (PWA Offline)" : "Connected"
        case .disconnected:
            return "Disconnected"
        case let .error(failure):
            return failure.statusCode.map { "HTTP \($0)" } ?? "Error"
        case nil:
            return "Starting"
        }
    }

    /// Toggles simulated offline mode across both `LocalVMLMockHost` and `FyreReachabilityMonitor`.
    public func setLifecycleOffline(_ offline: Bool) {
        isLifecycleOfflineSimulated = offline
        host.setSimulatedOffline(offline)
        reachability.statusOverride = offline ? .offline : .connected(interfaceKind: .wifi)
    }

    /// Simulates a fresh cold install while offline with an empty `<head>` disk cache,
    /// exercising Tier 3 App-Bundled lifecycle templates with `hasRenderedBody == false`.
    public func simulateLifecycleFreshOfflineInstall() async {
        guard await ensureEngineStarted() else { return }
        guard !Task.isCancelled else { return }

        lifecycleCounterValue = 0
        liveVMLOverrides.removeValue(forKey: .lifecycleAndPWA)

        if let pendingTask = inFlightSessions.removeValue(forKey: .lifecycleAndPWA) {
            pendingTask.cancel()
            _ = await pendingTask.value
        }

        if let existing = sessionsByRoute.removeValue(forKey: .lifecycleAndPWA) {
            elementIndexByTab.removeValue(forKey: existing.id)
            await engine.closeTab(existing)
        }

        clearLifecycleHeadCache()
        setLifecycleOffline(true)

        guard !Task.isCancelled, engine.isStarted else { return }

        do {
            let session = try await engine.openTab(url: ShowcaseRoute.lifecycleAndPWA.url)
            if Task.isCancelled || !engine.isStarted {
                await engine.closeTab(session)
                return
            }

            let deadline = ContinuousClock.now.advanced(by: .milliseconds(500))
            while session.lastNavigationFailure == nil
                    && (session.connectionState == .launch || session.connectionState == .connecting)
                    && !session.hasRenderedBody
                    && ContinuousClock.now < deadline
            {
                try? await Task.sleep(for: .milliseconds(15))
            }

            sessionsByRoute[.lifecycleAndPWA] = session
            displayedRoute = .lifecycleAndPWA
            startupError = nil
        } catch is CancellationError {
            return
        } catch {
            let message = error.localizedDescription
            Self.logger.error("Failed to simulate cold offline install: \(message, privacy: .public)")
            startupError = message
        }
    }

    /// Injects an explicit `FyreConnectionState` transition on the `/lifecycle` session.
    public func simulateLifecycleConnectionState(_ state: FyreConnectionState) {
        guard let session = sessionsByRoute[.lifecycleAndPWA] else { return }
        host.simulateConnectionState(tabID: session.id, state: state)
    }

    /// Navigates the `/lifecycle` session to the mock HTTP 503 route to demonstrate the error template.
    public func triggerLifecycleHTTPError() {
        guard let session = sessionsByRoute[.lifecycleAndPWA] else { return }
        if isLifecycleOfflineSimulated {
            session.clearNavigationError()
            setLifecycleOffline(false)
        }
        session.navigate(to: ShowcaseFixtures.lifecycleError503URL)
    }

    /// Restores online connectivity and transitions `/lifecycle` back to `.connected`
    /// (preserving in-page body state if already rendered, or navigating to `/lifecycle` from cold start).
    public func restoreLifecycleConnected() async {
        setLifecycleOffline(false)
        if let session = sessionsByRoute[.lifecycleAndPWA] {
            if session.hasRenderedBody {
                host.simulateConnectionState(tabID: session.id, state: .connected)
                session.clearNavigationError()
            } else {
                session.navigate(to: ShowcaseRoute.lifecycleAndPWA.url)
            }
        } else {
            await ensureStartedAndOpen(.lifecycleAndPWA)
        }
    }

    /// Clears live and on-disk `<head>` lifecycle templates for the showcase origin,
    /// falling back immediately to Tier 3 App-Bundled templates.
    public func clearLifecycleHeadCache() {
        engine.lifecycleTemplates.clearCachedTemplates(forOrigin: lifecycleOriginKey)
    }

    /// Returns the live VML source displayed by the VML Source Inspector for `route`.
    public func vmlSource(for route: ShowcaseRoute) -> String {
        let session = sessionsByRoute[route]
        if let override = liveVMLOverrides[route] {
            let currentRootID = session?.store.root?.id
            if currentRootID == nil || override.rootNodeID == nil || currentRootID == override.rootNodeID {
                return override.vml
            }
        }
        if route == .deviceNative {
            let profile = host.currentClientProfile
            let header = profile.acceptHeaderValue
            let parsed = FyreAcceptHeader.parse(header, fallbackProfile: profile)
                ?? FyreAcceptHeader(
                    rawHeader: header,
                    mediaType: FyreMediaType.swiftUIVML,
                    quality: 1.0,
                    parameters: Dictionary(uniqueKeysWithValues: profile.orderedParameters),
                    profile: profile
                )
            let state = deviceNativeStateBox.read()
            return ShowcaseFixtures.deviceNativeVML(acceptHeader: header, parsed: parsed, state: state)
        }
        let activeURL = session?.navigation.activeSheet?.url
            ?? session?.navigation.path.last?.url
            ?? session?.navigation.rootEntry?.url
        return ShowcaseFixtures.vmlSource(for: activeURL, fallback: route)
    }

    // MARK: - Engine & Session Lifecycle

    private func registerHostHandlers() {
        guard !hasRegisteredHostHandlers else { return }
        hasRegisteredHostHandlers = true

        let inputBox = self.inputStreamBox
        host.onInput { _, tabID, event in
            inputBox.yield(tabID: tabID, event: event)
        }

        let dialogBox = self.dialogResponseStreamBox
        host.onDialogResponse { _, requestID, response in
            dialogBox.yield(requestID: requestID, response: response)
        }

        let profileBox = self.clientProfileStreamBox
        host.onClientProfileChanged { _, profile in
            profileBox.yield(profile)
        }
    }

    private func startEventConsumers() {
        if inputConsumerTask == nil {
            let (stream, continuation) = AsyncStream<(FyreTabID, FyreInputEvent)>.makeStream()
            inputStreamBox.replace(with: continuation)
            inputConsumerTask = Task { @MainActor [weak self] in
                for await (tabID, event) in stream {
                    guard let self, !Task.isCancelled else { break }
                    await self.handleInput(tabID: tabID, event: event)
                }
            }
        }

        if dialogResponseConsumerTask == nil {
            let (stream, continuation) = AsyncStream<(UInt64, FyreDialogResponse)>.makeStream()
            dialogResponseStreamBox.replace(with: continuation)
            dialogResponseConsumerTask = Task { @MainActor [weak self] in
                for await (requestID, response) in stream {
                    guard let self, !Task.isCancelled else { break }
                    await self.handleDialogResponse(requestID: requestID, response: response)
                }
            }
        }

        if clientProfileConsumerTask == nil {
            let (stream, continuation) = AsyncStream<FyreClientProfile>.makeStream()
            clientProfileStreamBox.replace(with: continuation)
            clientProfileConsumerTask = Task { @MainActor [weak self] in
                for await profile in stream {
                    guard let self, !Task.isCancelled else { break }
                    await self.handleClientProfileUpdated(profile)
                }
            }
        }
    }

    private func ensureEngineStarted() async -> Bool {
        if let pendingShutdown = shutdownTask {
            await pendingShutdown.value
        }
        guard !Task.isCancelled else { return false }

        if engine.isStarted {
            registerHostHandlers()
            startEventConsumers()
            return true
        }

        let task: Task<Void, Error>
        if let existing = startTask {
            task = existing
        } else {
            let newTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try await self.engine.start()
            }
            startTask = newTask
            task = newTask
        }

        do {
            try await task.value
            if startTask == task {
                startTask = nil
            }
            guard !Task.isCancelled, engine.isStarted else {
                return false
            }
            registerHostHandlers()
            startEventConsumers()
            startupError = nil
            return true
        } catch is CancellationError {
            if startTask == task {
                startTask = nil
            }
            return false
        } catch {
            if startTask == task {
                startTask = nil
            }
            let message = error.localizedDescription
            Self.logger.error("Failed to start FyreEngine: \(message, privacy: .public)")
            startupError = message
            return false
        }
    }

    /// Starts the showcase engine without opening any tabs (used on watchOS catalog startup).
    public func ensureStarted() async {
        _ = await ensureEngineStarted()
    }

    /// Starts the engine and opens only the currently selected route on demand.
    public func ensureStartedAndOpenActive() async {
        guard await ensureEngineStarted() else { return }
        guard !Task.isCancelled else { return }
        await ensureSession(for: selectedRoute)
    }

    /// Starts the engine and opens all showcase routes (used by full-suite rendering tests).
    public func ensureStartedAndOpenAll() async {
        guard await ensureEngineStarted() else { return }
        guard !Task.isCancelled else { return }

        let initialSelectedRoute = selectedRoute
        await ensureSession(for: initialSelectedRoute)
        for route in ShowcaseRoute.allCases where route != initialSelectedRoute {
            guard !Task.isCancelled, engine.isStarted else { return }
            await Task.yield()
            await ensureSession(for: route)
        }
    }

    public func ensureStartedAndOpen(_ route: ShowcaseRoute) async {
        guard await ensureEngineStarted() else { return }
        guard !Task.isCancelled else { return }
        await ensureSession(for: route)
    }

    public func ensureSession(for route: ShowcaseRoute) async {
        if route != .lifecycleAndPWA && isLifecycleOfflineSimulated {
            setLifecycleOffline(false)
        }
        if sessionsByRoute[route] != nil {
            if selectedRoute == route || displayedRoute == nil {
                displayedRoute = route
            }
            return
        }
        if let existingTask = inFlightSessions[route] {
            _ = await existingTask.value
            if sessionsByRoute[route] != nil, selectedRoute == route || displayedRoute == nil {
                displayedRoute = route
            }
            return
        }
        guard engine.isStarted else { return }

        let task = Task<FyreTabSession?, Never> { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.engine.isStarted else { return nil }

            let startNanos = DispatchTime.now().uptimeNanoseconds
            do {
                let session = try await self.engine.openTab(url: route.url)
                if Task.isCancelled || !self.engine.isStarted {
                    await self.engine.closeTab(session)
                    return nil
                }
                let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- startNanos) / 1_000_000.0
                self.sessionsByRoute[route] = session
                if self.selectedRoute == route || self.displayedRoute == nil {
                    self.displayedRoute = route
                }
                self.latestCommitLatencyMs = elapsedMs
                self.startupError = nil
                return session
            } catch is CancellationError {
                return nil
            } catch {
                let message = error.localizedDescription
                Self.logger.error("Failed to open tab for \(route.rawValue, privacy: .public): \(message, privacy: .public)")
                self.startupError = message
                return nil
            }
        }

        inFlightSessions[route] = task
        _ = await task.value
        if inFlightSessions[route] == task {
            inFlightSessions.removeValue(forKey: route)
        }
    }

    public func reloadActiveRoute() {
        guard let session = activeSession else { return }
        liveVMLOverrides.removeValue(forKey: selectedRoute)
        elementIndexByTab.removeValue(forKey: session.id)
        session.clearDiagnostics()
        session.clearNavigationError()

        switch selectedRoute {
        case .counter:
            counterValue = 0
            counterInteractionCount = 0
            counterHistoryEntries = ["0"]
        case .buttonsAndMenus:
            activeFormattingControls.removeAll()
        case .indicators:
            progressValue = 0.65
            indicatorsRetryCount = 0
        case .collections:
            collectionsFilter = "all"
            collectionsSelectedRow = nil
        case .graphicsAndEffects:
            gfxTrimPercent = 72
            gfxRotationDegrees = 0
            gfxOpacityPercent = 100
            gfxBlurRadius = 0
        case .animations:
            animActiveTab = "springs"
            animHeroExpanded = false
            animRaceFinished = false
            animRaceTick = 0
            animWaveLifted = false
            animWaveTick = 0
            animKeyframeTicks.removeAll()
            animOdometerValue = 1_024
            animOdometerTick = 0
            animCardFlipped = false
            animSymbolTick = 0
        case .imagesAndSymbols:
            mediaVarPercent = 65
            asyncImageLoaded = false
        case .navigation:
            pendingDialogTabs = pendingDialogTabs.filter { $0.value.tabID != session.id }
        case .benchmark:
            cancelBenchmarkTask()
            benchmarkSamplesMs.removeAll()
            benchmarkBurstCount = 0
        case .deviceNative:
            deviceNativeStateBox.mutate { $0 = DeviceNativeShowcaseState() }
            lastRenderedDeviceNativeProfile = nil
        case .typography:
            customFontURLText = ""
            engine.fontRegistry.unregisterAll()
            engine.fontRegistry.clearDiskCache()
        case .vssStylesheets:
            resetVSSState()
        case .lifecycleAndPWA:
            lifecycleCounterValue = 0
        case .forms, .layoutAndGrids, .resiliencyLab:
            break
        }

        session.reload()
    }

    public func goBackActiveRoute() {
        activeSession?.goBack()
    }

    public func shutdown() async {
        if let existing = shutdownTask {
            await existing.value
            return
        }

        let task = Task { @MainActor in
            self.cancelBenchmarkTask()

            self.inputStreamBox.finish()
            self.inputConsumerTask?.cancel()
            self.inputConsumerTask = nil

            self.dialogResponseStreamBox.finish()
            self.dialogResponseConsumerTask?.cancel()
            self.dialogResponseConsumerTask = nil

            self.clientProfileStreamBox.finish()
            self.clientProfileConsumerTask?.cancel()
            self.clientProfileConsumerTask = nil

            self.onOpenVisionVolume = nil
            self.onToggleVisionImmersive = nil

            self.startTask?.cancel()
            self.startTask = nil

            let pendingSessions = Array(self.inFlightSessions.values)
            self.inFlightSessions.removeAll()
            for pending in pendingSessions {
                pending.cancel()
            }

            self.isLifecycleOfflineSimulated = false
            self.lifecycleCounterValue = 0
            self.resetVSSState()
            self.host.setSimulatedOffline(false)
            self.reachability.statusOverride = nil
            self.reachability.stop()

            self.hasRegisteredHostHandlers = false
            self.elementIndexByTab.removeAll()
            self.pendingDialogTabs.removeAll()
            self.liveVMLOverrides.removeAll()
            self.sessionsByRoute.removeAll()
            self.displayedRoute = nil

            await self.engine.shutdown()
            self.isLifecycleOfflineSimulated = false
            self.lifecycleCounterValue = 0
            self.resetVSSState()
            self.host.setSimulatedOffline(false)
            self.reachability.statusOverride = nil
            self.reachability.stop()

            self.hasRegisteredHostHandlers = false
            self.shutdownTask = nil
        }

        shutdownTask = task
        await task.value
        if shutdownTask == task {
            shutdownTask = nil
        }
    }

    // MARK: - Live Store Element Index (Zero Full-Tree Host Materialization)

    private func elementNode(
        withElementID elementID: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) -> FyreNode? {
        guard let rootNode = session.store.root else {
            elementIndexByTab.removeValue(forKey: tabID)
            return nil
        }

        if elementIndexByTab[tabID]?.rootNodeID != rootNode.id {
            elementIndexByTab[tabID] = Self.buildElementIndex(for: rootNode)
        }

        if let cachedNodeID = elementIndexByTab[tabID]?.elementsByID[elementID] {
            if let liveNode = session.store.node(for: cachedNodeID) {
                return liveNode
            }
            // Partial structural mutation invalidated cached node — rebuild once.
            let rebuilt = Self.buildElementIndex(for: rootNode)
            elementIndexByTab[tabID] = rebuilt
            if let refreshedID = rebuilt.elementsByID[elementID] {
                return session.store.node(for: refreshedID)
            }
            return nil
        }

        return nil
    }

    private static func buildElementIndex(for rootNode: FyreNode) -> TabElementIndex {
        var elementsByID: [String: FyreNodeID] = [:]
        var stack: [FyreNode] = [rootNode]
        while let current = stack.popLast() {
            if current.kind == .element, let elementID = current.explicitID ?? current.attributes["id"] {
                elementsByID[elementID] = current.id
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return TabElementIndex(rootNodeID: rootNode.id, elementsByID: elementsByID)
    }

    private func textUpdateOp(
        elementID: String,
        text: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) -> RenderOp? {
        guard let node = elementNode(withElementID: elementID, tabID: tabID, session: session) else {
            return nil
        }
        return Self.textUpdateOp(for: node, text: text)
    }

    private static func textUpdateOp(for node: FyreNode, text: String) -> RenderOp {
        if let textChild = node.children.first(where: { $0.kind == .text }) {
            return .setText(nodeID: textChild.id, text: text)
        }
        return .setAttribute(nodeID: node.id, name: "content", value: text)
    }

    private func attributeUpdateOp(
        elementID: String,
        name: String,
        value: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) -> RenderOp? {
        guard let node = elementNode(withElementID: elementID, tabID: tabID, session: session) else {
            return nil
        }
        return .setAttribute(nodeID: node.id, name: name, value: value)
    }

    // MARK: - Interactive Host Input Routing

    private func handleInput(tabID: FyreTabID, event: FyreInputEvent) async {
        guard let session = engine.session(for: tabID),
              session.store.root != nil
        else {
            return
        }

        switch event {
        case let .activate(nodeID):
            guard let element = session.store.node(for: nodeID) else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .event,
                    code: "FYRE-EVT-002",
                    message: "Activation event targeted stale or unknown node #\(nodeID) not found in the active document.",
                    hint: "Ensure the tapped control belongs to the currently active VML document.",
                    session: session
                )
                return
            }
            guard let elementID = element.explicitID ?? element.attributes["id"] else {
                return
            }
            await handleActivation(elementID: elementID, tabID: tabID, session: session)

        case let .editControl(nodeID, controlState):
            guard let element = session.store.node(for: nodeID),
                  let elementID = element.explicitID ?? element.attributes["id"]
            else {
                return
            }
            await handleControlEdit(
                elementID: elementID,
                controlState: controlState,
                tabID: tabID,
                session: session
            )

        case let .customEvent(nodeID, name, detailJSON):
            guard let element = session.store.node(for: nodeID),
                  let elementID = element.explicitID ?? element.attributes["id"]
            else {
                return
            }
            await handleCustomEvent(
                elementID: elementID,
                name: name,
                detailJSON: detailJSON,
                tabID: tabID,
                session: session
            )

        case let .attributeMutation(nodeID, name, value, _, _):
            guard let element = session.store.node(for: nodeID),
                  let elementID = element.explicitID ?? element.attributes["id"]
            else {
                return
            }
            await handleAttributeMutation(
                elementID: elementID,
                name: name,
                value: value,
                tabID: tabID,
                session: session
            )

        case .key, .ime, .focus, .hover:
            break
        }
    }

    private func handleActivation(
        elementID: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        switch elementID {
        // MARK: Screen 1 — Counter
        case "btn-counter-sub-ten":
            counterValue -= 10
            counterInteractionCount += 1
            appendCounterHistory("-10 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session)

        case "btn-counter-decrement":
            counterValue -= 1
            counterInteractionCount += 1
            appendCounterHistory("-1 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session)

        case "btn-counter-increment":
            counterValue += 1
            counterInteractionCount += 1
            appendCounterHistory("+1 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session)

        case "btn-counter-add-ten":
            counterValue += 10
            counterInteractionCount += 1
            appendCounterHistory("+10 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session)

        case "btn-counter-reset":
            counterValue = 0
            counterInteractionCount = 0
            counterHistoryEntries = ["0"]
            await emitCounterUpdate(tabID: tabID, session: session)

        // MARK: Screen 2 — Typography Remote @font-face
        case "btn-font-load-editorial":
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreEditorial",
                        sourceURL: URL(string: "https://fonts.fyre.local/editorial.ttf"),
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                    FyreFontFaceDescriptor(
                        family: "FyreEditorial",
                        sourceURL: URL(string: "https://fonts.fyre.local/editorial-italic.ttf"),
                        weight: .regular,
                        style: .italic,
                        display: .swap
                    ),
                ],
                label: "FyreEditorial",
                tabID: tabID,
                session: session
            )

        case "btn-font-load-typewriter":
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreTypewriter",
                        sourceURL: URL(string: "https://fonts.fyre.local/typewriter.ttf"),
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                ],
                label: "FyreTypewriter",
                tabID: tabID,
                session: session
            )

        case "btn-font-load-playfair":
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreRemoteCustom",
                        sourceURL: URL(string: "https://raw.githubusercontent.com/google/fonts/main/ofl/playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf"),
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                ],
                label: "Playfair Display (HTTPS)",
                tabID: tabID,
                session: session
            )

        case "btn-font-load-jetbrains":
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreRemoteCustom",
                        sourceURL: URL(string: "https://raw.githubusercontent.com/google/fonts/main/ofl/jetbrainsmono/JetBrainsMono%5Bwght%5D.ttf"),
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                ],
                label: "JetBrains Mono (HTTPS)",
                tabID: tabID,
                session: session
            )

        case "btn-font-load-pacifico":
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreRemoteCustom",
                        sourceURL: URL(string: "https://raw.githubusercontent.com/google/fonts/main/ofl/pacifico/Pacifico-Regular.ttf"),
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                ],
                label: "Pacifico (HTTPS)",
                tabID: tabID,
                session: session
            )

        case "btn-font-load-url":
            let raw = customFontURLText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                await updateRemoteFontStatus(
                    badge: "invalid url",
                    status: "Enter a valid http:// or https:// URL pointing to a raw .ttf, .otf, or .ttc file.",
                    tabID: tabID,
                    session: session
                )
                break
            }
            await loadShowcaseRemoteFonts(
                descriptors: [
                    FyreFontFaceDescriptor(
                        family: "FyreRemoteCustom",
                        sourceURL: url,
                        weight: .regular,
                        style: .normal,
                        display: .swap
                    ),
                ],
                label: "FyreRemoteCustom",
                tabID: tabID,
                session: session
            )

        case "btn-font-reset":
            engine.fontRegistry.unregisterAll()
            engine.fontRegistry.clearDiskCache()
            await updateRemoteFontStatus(
                badge: "fallback",
                status: "Unregistered custom fonts & cleared disk cache — views swapped back to system fallback.",
                tabID: tabID,
                session: session
            )

        // MARK: Screen 3 — Buttons, Menus & Links
        case "btn-demo-automatic":
            await updateText(elementID: "buttons-last-action", text: "Tapped .automatic button", tabID: tabID, session: session)
        case "btn-demo-bordered":
            await updateText(elementID: "buttons-last-action", text: "Tapped .bordered button", tabID: tabID, session: session)
        case "btn-demo-prominent":
            await updateText(elementID: "buttons-last-action", text: "Tapped .borderedProminent button", tabID: tabID, session: session)
        case "btn-demo-borderless":
            await updateText(elementID: "buttons-last-action", text: "Tapped .borderless button", tabID: tabID, session: session)
        case "btn-demo-plain":
            await updateText(elementID: "buttons-last-action", text: "Tapped .plain button", tabID: tabID, session: session)
        case "btn-role-cancel":
            await updateText(elementID: "buttons-last-action", text: "Tapped role=\"cancel\" button", tabID: tabID, session: session)
        case "btn-role-destructive":
            await updateText(elementID: "buttons-last-action", text: "Tapped role=\"destructive\" button", tabID: tabID, session: session)
        case "btn-size-mini":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.mini)", tabID: tabID, session: session)
        case "btn-size-small":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.small)", tabID: tabID, session: session)
        case "btn-size-regular":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.regular)", tabID: tabID, session: session)
        case "btn-size-large":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.large)", tabID: tabID, session: session)
        case "btn-shape-capsule":
            await updateText(elementID: "buttons-last-action", text: "Tapped buttonBorderShape(.capsule)", tabID: tabID, session: session)
        case "btn-shape-rounded":
            await updateText(elementID: "buttons-last-action", text: "Tapped buttonBorderShape(.roundedRectangle)", tabID: tabID, session: session)
        case "btn-disabled-target":
            await updateText(elementID: "buttons-last-action", text: "Disabled-demo target tapped (enabled)", tabID: tabID, session: session)

        case "btn-cg-bold":
            await toggleFormattingControl("Bold", tabID: tabID, session: session)
        case "btn-cg-italic":
            await toggleFormattingControl("Italic", tabID: tabID, session: session)
        case "btn-cg-underline":
            await toggleFormattingControl("Underline", tabID: tabID, session: session)

        case "btn-menu-share":
            await updateMenuAction("Share selected", tabID: tabID, session: session)
        case "btn-menu-duplicate":
            await updateMenuAction("Duplicate selected", tabID: tabID, session: session)
        case "btn-menu-archive":
            await updateMenuAction("Archive selected", tabID: tabID, session: session)
        case "btn-menu-delete":
            await updateMenuAction("Delete selected (destructive)", tabID: tabID, session: session)

        // MARK: Screen 4 — Form Controls
        case "btn-forms-reset":
            await loadAndMeasureVML(
                ShowcaseFixtures.activeFormsVML,
                into: tabID,
                session: session,
                url: ShowcaseRoute.forms.url,
                presentationHint: .replace
            )

        // MARK: Screen 5 — Indicators & States
        case "btn-prog-minus":
            progressValue = max(0.0, progressValue - 0.15)
            await emitProgressUpdate(tabID: tabID, session: session)

        case "btn-prog-plus":
            progressValue = min(1.0, progressValue + 0.15)
            await emitProgressUpdate(tabID: tabID, session: session)

        case "btn-prog-complete":
            progressValue = 1.0
            await emitProgressUpdate(tabID: tabID, session: session)

        case "btn-ind-retry":
            indicatorsRetryCount += 1
            let plural = indicatorsRetryCount == 1 ? "retry" : "retries"
            await updateText(
                elementID: "ind-retry-status",
                text: "Attempted \(indicatorsRetryCount) \(plural) - still offline",
                tabID: tabID,
                session: session
            )

        // MARK: Screen 7 — Lists, Disclosures & Table
        case "btn-col-filter-all":
            await applyCollectionsFilter("all", tabID: tabID, session: session)

        case "btn-col-filter-shipped":
            await applyCollectionsFilter("shipped", tabID: tabID, session: session)

        case "btn-col-filter-next":
            await applyCollectionsFilter("next", tabID: tabID, session: session)

        case let id where id.hasPrefix("btn-tv-col-select-"):
            let rowID = String(id.dropFirst("btn-tv-col-select-".count))
            guard !rowID.isEmpty else { break }
            collectionsSelectedRow = rowID
            var ops: [RenderOp] = []
            for itemID in ShowcaseFixtures.collectionItemIDs(forFilter: "all") {
                guard let cardNode = elementNode(
                    withElementID: "col-card-\(itemID)",
                    tabID: tabID,
                    session: session
                ) else {
                    continue
                }
                let targetStyle = ShowcaseFixtures.tvCollectionCardStyle(isSelected: itemID == rowID)
                if cardNode.attributes["style"] != targetStyle {
                    ops.append(.setAttribute(nodeID: cardNode.id, name: "style", value: targetStyle))
                }
            }
            if let textOp = textUpdateOp(
                elementID: "col-table-selection",
                text: "Selected: \(rowID)",
                tabID: tabID,
                session: session
            ) {
                ops.append(textOp)
            }
            if !ops.isEmpty {
                _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
            }

        // MARK: Screen 8 — Shapes, Colors & Effects
        case "btn-tv-trim-minus":
            gfxTrimPercent = max(0, gfxTrimPercent - 15)
            await emitTrimUpdate(tabID: tabID, session: session)

        case "btn-tv-trim-plus":
            gfxTrimPercent = min(100, gfxTrimPercent + 15)
            await emitTrimUpdate(tabID: tabID, session: session)

        case "btn-tv-rot-minus":
            gfxRotationDegrees = max(-180, gfxRotationDegrees - 30)
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session)

        case "btn-tv-rot-plus":
            gfxRotationDegrees = min(180, gfxRotationDegrees + 30)
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session)

        case "btn-tv-opacity-cycle":
            if gfxOpacityPercent >= 95 {
                gfxOpacityPercent = 70
            } else if gfxOpacityPercent >= 60 {
                gfxOpacityPercent = 40
            } else {
                gfxOpacityPercent = 100
            }
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session)

        case "btn-tv-blur-cycle":
            if gfxBlurRadius < 1 {
                gfxBlurRadius = 3
            } else if gfxBlurRadius < 6 {
                gfxBlurRadius = 7
            } else {
                gfxBlurRadius = 0
            }
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session)

        case "btn-gfx-reset":
            gfxTrimPercent = 72
            gfxRotationDegrees = 0
            gfxOpacityPercent = 100
            gfxBlurRadius = 0
            await loadAndMeasureVML(
                ShowcaseFixtures.activeGraphicsAndEffectsVML,
                into: tabID,
                session: session,
                url: ShowcaseRoute.graphicsAndEffects.url,
                presentationHint: .replace
            )

        // MARK: Screen 9 — Images & SF Symbols
        case "btn-tv-var-minus":
            mediaVarPercent = max(0, mediaVarPercent - 20)
            await emitMediaVariableUpdate(tabID: tabID, session: session)

        case "btn-tv-var-plus":
            mediaVarPercent = min(100, mediaVarPercent + 20)
            await emitMediaVariableUpdate(tabID: tabID, session: session)

        case "btn-media-load-async":
            asyncImageLoaded.toggle()
            let nextURL = asyncImageLoaded
                ? "https://picsum.photos/seed/fyre-swiftui/320/200"
                : ""
            let nextLabel = asyncImageLoaded ? "Clear Image" : "Load Image"
            var ops: [RenderOp] = []
            if let urlOp = attributeUpdateOp(
                elementID: "media-async-live",
                name: "url",
                value: nextURL,
                tabID: tabID,
                session: session
            ) {
                ops.append(urlOp)
            }
            if let labelOp = textUpdateOp(
                elementID: "btn-media-load-async-label",
                text: nextLabel,
                tabID: tabID,
                session: session
            ) {
                ops.append(labelOp)
            }
            if !ops.isEmpty {
                _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
            }

        // MARK: Screen 10 — Navigation & Sheets
        case "btn-nav-detail-1":
            await loadAndMeasureVML(
                ShowcaseFixtures.activeDetail1VML,
                into: tabID,
                session: session,
                url: ShowcaseFixtures.detail1URL,
                presentationHint: .push
            )

        case "btn-nav-detail-2":
            await loadAndMeasureVML(
                ShowcaseFixtures.activeDetail2VML,
                into: tabID,
                session: session,
                url: ShowcaseFixtures.detail2URL,
                presentationHint: .push
            )

        case "btn-nav-sheet":
            await loadAndMeasureVML(
                ShowcaseFixtures.activeNavigationSheetVML,
                into: tabID,
                session: session,
                url: ShowcaseFixtures.navigationSheetURL,
                presentationHint: .sheet
            )

        case "btn-nav-back", "btn-nav-dismiss-sheet":
            session.goBack()

        case "btn-nav-pop-root":
            await loadAndMeasureVML(
                ShowcaseFixtures.activeNavigationRootVML,
                into: tabID,
                session: session,
                url: ShowcaseRoute.navigation.url,
                presentationHint: .popToRoot
            )

        case "btn-dialog-alert":
            let requestID = allocateDialogID()
            pendingDialogTabs[requestID] = (tabID: tabID, kindLabel: "alert()")
            await updateText(elementID: "nav-dialog-status", text: "alert() #\(requestID) pending", tabID: tabID, session: session)
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .alert(message: "Hello from LocalVMLMockHost alert()!")
                )
            )

        case "btn-dialog-confirm":
            let requestID = allocateDialogID()
            pendingDialogTabs[requestID] = (tabID: tabID, kindLabel: "confirm()")
            await updateText(elementID: "nav-dialog-status", text: "confirm() #\(requestID) pending", tabID: tabID, session: session)
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .confirm(message: "Confirm native dialog action from VML?")
                )
            )

        case "btn-dialog-prompt":
            let requestID = allocateDialogID()
            pendingDialogTabs[requestID] = (tabID: tabID, kindLabel: "prompt()")
            await updateText(elementID: "nav-dialog-status", text: "prompt() #\(requestID) pending", tabID: tabID, session: session)
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .prompt(
                        message: "Enter a custom tag for this showcase tab:",
                        defaultText: "Fyre SwiftUI"
                    )
                )
            )

        // MARK: Screen 11 — Resiliency & Diagnostics Lab
        case "btn-lab-lowercase":
            await loadResiliencyScenario("lowercase", tabID: tabID, session: session)

        case "btn-lab-unknown":
            await loadResiliencyScenario("unknown", tabID: tabID, session: session)

        case "btn-lab-bad-mods":
            await loadResiliencyScenario("bad-mods", tabID: tabID, session: session)

        case "btn-lab-nan":
            await loadResiliencyScenario("nan", tabID: tabID, session: session)

        case "btn-lab-throw":
            await loadResiliencyScenario("throw", tabID: tabID, session: session)

        case "btn-lab-missing-route":
            session.navigate(to: ShowcaseFixtures.missingRouteURL)

        case "btn-lab-reset":
            session.clearNavigationError()
            await loadResiliencyScenario("clean", tabID: tabID, session: session)

        // MARK: Screen 12 — Benchmark
        case "btn-benchmark-burst":
            startBenchmarkTask(count: 1, tabID: tabID, session: session)

        case "btn-benchmark-series":
            startBenchmarkTask(count: 10, tabID: tabID, session: session)

        case "btn-benchmark-reset":
            await resetBenchmark(tabID: tabID, session: session)

        // MARK: Screen — Animations & Motion
        case let id where id.hasPrefix("btn-anim-tab-"):
            let tabKey = String(id.dropFirst("btn-anim-tab-".count))
            await switchAnimationTab(to: tabKey, tabID: tabID, session: session)

        case "btn-anim-hero-toggle":
            await toggleAnimationHeroCard(tabID: tabID, session: session)

        case "btn-anim-race":
            await runAnimationSpringRace(tabID: tabID, session: session)

        case "btn-anim-wave":
            await rippleAnimationWave(tabID: tabID, session: session)

        case "btn-anim-kf-jelly":
            await triggerAnimationKeyframes(["anim-kf-jelly"], tabID: tabID, session: session)

        case "btn-anim-kf-shake":
            await triggerAnimationKeyframes(["anim-kf-shake"], tabID: tabID, session: session)

        case "btn-anim-kf-flip":
            await triggerAnimationKeyframes(["anim-kf-flip"], tabID: tabID, session: session)

        case "btn-anim-kf-pop":
            await triggerAnimationKeyframes(["anim-kf-pop"], tabID: tabID, session: session)

        case "btn-anim-kf-rocket":
            await triggerAnimationKeyframes(["anim-kf-rocket"], tabID: tabID, session: session)

        case "btn-anim-kf-all":
            await triggerAnimationKeyframes(
                ["anim-kf-jelly", "anim-kf-shake", "anim-kf-flip", "anim-kf-pop", "anim-kf-rocket"],
                tabID: tabID,
                session: session
            )

        case "btn-anim-odo-sub":
            await updateAnimationOdometer(delta: -42, jumpRandom: false, tabID: tabID, session: session)

        case "btn-anim-odo-add":
            await updateAnimationOdometer(delta: 137, jumpRandom: false, tabID: tabID, session: session)

        case "btn-anim-odo-rand":
            await updateAnimationOdometer(delta: 0, jumpRandom: true, tabID: tabID, session: session)

        case "btn-anim-flip-card":
            await flipAnimationCard(tabID: tabID, session: session)

        case "btn-anim-sym-pulse":
            await triggerAnimationSymbols(tabID: tabID, session: session)

        // MARK: Screen — Device Native (Accept-negotiated)
        case "btn-dn-vision-palette":
            deviceNativeStateBox.mutate { $0.visionPaletteIndex = ($0.visionPaletteIndex + 1) % 4 }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-vision-rotate":
            deviceNativeStateBox.mutate { $0.visionRotationDegrees = ($0.visionRotationDegrees + 30) % 360 }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-vision-formation":
            deviceNativeStateBox.mutate { $0.visionFormationIndex = ($0.visionFormationIndex + 1) % 3 }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-vision-metallic":
            deviceNativeStateBox.mutate { $0.visionMetallic.toggle() }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "dn-3d-cube", "dn-3d-sphere", "dn-3d-cylinder", "dn-3d-cone":
            let shapeTitle: String
            switch elementID {
            case "dn-3d-cube": shapeTitle = "3D Box"
            case "dn-3d-sphere": shapeTitle = "3D Sphere"
            case "dn-3d-cylinder": shapeTitle = "3D Cylinder"
            default: shapeTitle = "3D Cone"
            }
            deviceNativeStateBox.mutate { state in
                state.visionFocusedEntityID = (state.visionFocusedEntityID == elementID) ? nil : elementID
                state.visionTappedEntity = "Spatial tap on \(shapeTitle)"
            }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-vision-open-volume":
            onOpenVisionVolume?()

        case "btn-dn-vision-toggle-immersive":
            onToggleVisionImmersive?()

        case "btn-dn-mac-mode-studio":
            deviceNativeStateBox.mutate {
                $0.macWorkspaceMode = "Studio"
                $0.macShortcutHits += 1
            }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-mac-mode-inspector":
            deviceNativeStateBox.mutate {
                $0.macWorkspaceMode = "Inspector"
                $0.macShortcutHits += 1
            }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-mac-mode-live":
            deviceNativeStateBox.mutate {
                $0.macWorkspaceMode = "Live Diff"
                $0.macShortcutHits += 1
            }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        case "btn-dn-watch-crown-minus":
            let nextVal = deviceNativeStateBox.mutate { state -> Double in
                state.watchCrownValue = max(0, state.watchCrownValue - 10)
                return state.watchCrownValue
            }
            await emitWatchCrownUpdate(value: nextVal, tabID: tabID, session: session)

        case "btn-dn-watch-crown-plus":
            let nextVal = deviceNativeStateBox.mutate { state -> Double in
                state.watchCrownValue = min(100, state.watchCrownValue + 10)
                return state.watchCrownValue
            }
            await emitWatchCrownUpdate(value: nextVal, tabID: tabID, session: session)

        case let id where id.hasPrefix("btn-dn-tv-card-"):
            let cardID = String(id.dropFirst("btn-dn-tv-card-".count))
            guard !cardID.isEmpty else { break }
            deviceNativeStateBox.mutate { $0.tvSelectedCardID = cardID }
            await reloadDeviceNativeTab(tabID: tabID, session: session)

        // MARK: Screen — Lifecycle & PWA
        case "btn-lifecycle-increment":
            lifecycleCounterValue += 1
            await updateText(
                elementID: "lifecycle-counter-value",
                text: "\(lifecycleCounterValue)",
                tabID: tabID,
                session: session
            )

        // MARK: Screen — View Style Sheets (VSS)
        case "vss-toggle-compact":
            vssIsUnstyled = false
            vssIsCompact.toggle()
            await emitVSSLiveUpdate(tabID: tabID, session: session)

        case "vss-toggle-highlight":
            vssIsUnstyled = false
            vssIsHighlighted.toggle()
            await emitVSSLiveUpdate(tabID: tabID, session: session)

        case "vss-toggle-reset":
            vssIsUnstyled.toggle()
            await emitVSSLiveUpdate(tabID: tabID, session: session)

        case "vss-cycle-theme":
            vssIsUnstyled = false
            vssThemeIndex = (vssThemeIndex + 1) % Self.vssThemes.count
            await emitVSSLiveUpdate(tabID: tabID, session: session)

        case "vss-cycle-pad":
            vssIsUnstyled = false
            vssIsCompact = false
            vssPadIndex = (vssPadIndex + 1) % Self.vssPadValues.count
            await emitVSSLiveUpdate(tabID: tabID, session: session)

        default:
            break
        }
    }

    private func handleControlEdit(
        elementID: String,
        controlState: FyreControlState,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []

        switch (elementID, controlState) {
        // MARK: Screen 3 — Buttons disabled toggle
        case ("toggle-buttons-disabled", .checked(let isDisabled)):
            let style = "buttonStyle(.borderedProminent).disabled(\(isDisabled ? "true" : "false"))"
            if let op = attributeUpdateOp(
                elementID: "btn-disabled-target",
                name: "style",
                value: style,
                tabID: tabID,
                session: session
            ) {
                ops.append(op)
            }
            if let statusOp = textUpdateOp(
                elementID: "buttons-last-action",
                text: isDisabled ? "Target button disabled" : "Target button enabled",
                tabID: tabID,
                session: session
            ) {
                ops.append(statusOp)
            }

        // MARK: Screen 2 — Typography Remote Font URL Input
        case ("font-custom-url", .text(let value, _, _)):
            customFontURLText = value

        // MARK: Screen 4 — Form Controls
        case ("form-textfield", .text(let value, _, _)):
            let display = value.isEmpty ? "(empty)" : value
            if let op = textUpdateOp(elementID: "sync-textfield", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-securefield", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = textUpdateOp(elementID: "sync-securefield", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-texteditor", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = textUpdateOp(elementID: "sync-texteditor", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-toggle", .checked(let isOn)):
            if let op = textUpdateOp(elementID: "sync-toggle", text: isOn ? "true" : "false", tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-slider", .numeric(let value, _, _, _)):
            let formatted = String(format: "%.0f", value)
            if let op = textUpdateOp(elementID: "sync-slider", text: formatted, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-stepper", .numeric(let value, _, _, _)):
            let intValue = Int(value.rounded())
            if let op = textUpdateOp(elementID: "sync-stepper", text: "\(intValue)", tabID: tabID, session: session) {
                ops.append(op)
            }
            if let labelOp = textUpdateOp(
                elementID: "form-stepper-label",
                text: "Batch Size: \(intValue)",
                tabID: tabID,
                session: session
            ) {
                ops.append(labelOp)
            }

        case ("form-picker", .selection(let values)):
            let display = values.first ?? "(none)"
            if let op = textUpdateOp(elementID: "sync-picker", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-picker-segmented", .selection(let values)):
            let display = values.first ?? "(none)"
            if let op = textUpdateOp(elementID: "sync-picker-segmented", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-datepicker", .date(let iso8601)):
            if let op = textUpdateOp(elementID: "sync-datepicker", text: iso8601, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("form-colorpicker", .color(let cssValue)):
            if let op = textUpdateOp(elementID: "sync-colorpicker", text: cssValue, tabID: tabID, session: session) {
                ops.append(op)
            }

        // MARK: Screen 5 — Indicators Gauge Slider
        case ("ind-gauge-slider", .numeric(let value, _, _, _)):
            let clamped = min(max(value, 0), 100)
            let intText = "\(Int(clamped.rounded()))"
            let rawValue = String(format: "%.0f", clamped)
            for gaugeID in ["ind-gauge-linear", "ind-gauge-circular", "ind-gauge-capacity"] {
                if let op = attributeUpdateOp(elementID: gaugeID, name: "value", value: rawValue, tabID: tabID, session: session) {
                    ops.append(op)
                }
            }
            for labelID in ["ind-gauge-val-1", "ind-gauge-val-2", "ind-gauge-val-3"] {
                if let op = textUpdateOp(elementID: labelID, text: intText, tabID: tabID, session: session) {
                    ops.append(op)
                }
            }

        // MARK: Screen 7 — Collections Table Selection
        case ("col-table", .selection(let values)):
            collectionsSelectedRow = values.first
            let label = values.first.map { "Selected: \($0)" } ?? "Selected: None"
            if let op = textUpdateOp(elementID: "col-table-selection", text: label, tabID: tabID, session: session) {
                ops.append(op)
            }

        // MARK: Screen 8 — Graphics & Effects Sliders
        case ("gfx-trim-slider", .numeric(let value, _, _, _)):
            gfxTrimPercent = min(max(value, 0), 100)
            await emitTrimUpdate(tabID: tabID, session: session)
            return

        case ("gfx-rotation-slider", .numeric(let value, _, _, _)):
            gfxRotationDegrees = min(max(value, -180), 180)
            if let op = textUpdateOp(elementID: "gfx-rotation-val", text: "\(Int(gfxRotationDegrees.rounded()))°", tabID: tabID, session: session) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("gfx-opacity-slider", .numeric(let value, _, _, _)):
            gfxOpacityPercent = min(max(value, 10), 100)
            if let op = textUpdateOp(elementID: "gfx-opacity-val", text: "\(Int(gfxOpacityPercent.rounded()))%", tabID: tabID, session: session) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("gfx-blur-slider", .numeric(let value, _, _, _)):
            gfxBlurRadius = min(max(value, 0), 12)
            if let op = textUpdateOp(elementID: "gfx-blur-val", text: String(format: "%.1f pt", gfxBlurRadius), tabID: tabID, session: session) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(tabID: tabID, session: session) {
                ops.append(op)
            }

        // MARK: Screen 9 — Images Variable Value Slider
        case ("media-var-slider", .numeric(let value, _, _, _)):
            mediaVarPercent = min(max(value, 0), 100)
            await emitMediaVariableUpdate(tabID: tabID, session: session)
            return

        // MARK: Device Native Controls
        case ("dn-mac-accept-table", .selection(let values)):
            let selected = values.first
            deviceNativeStateBox.mutate { $0.macSelectedParam = selected }
            let label = selected.map { "Selected: \($0)" } ?? "Selected: None"
            if let op = textUpdateOp(elementID: "dn-mac-table-selection", text: label, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("dn-ios-colorpicker", .color(let cssValue)):
            deviceNativeStateBox.mutate { $0.iosAccentHex = cssValue }
            await reloadDeviceNativeTab(tabID: tabID, session: session)
            return

        case ("dn-ios-multidate", .multiDate(let dates)):
            deviceNativeStateBox.mutate { $0.iosSelectedDates = dates }
            let summary = dates.isEmpty ? "None selected" : dates.joined(separator: ", ")
            if let op = textUpdateOp(elementID: "dn-ios-dates-readout", text: summary, tabID: tabID, session: session) {
                ops.append(op)
            }

        case ("dn-watch-textlink", .text(let note, _, _)):
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = trimmed.isEmpty ? "(empty note)" : trimmed
            deviceNativeStateBox.mutate { $0.watchQuickNote = display }
            if let op = textUpdateOp(elementID: "dn-watch-note-status", text: display, tabID: tabID, session: session) {
                ops.append(op)
            }

        default:
            return
        }

        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - Device Native Helpers (Runtime Accept Updates, Paste, Digital Crown, VisionOS Scenes)

    public func setVisionImmersiveOpen(_ isOpen: Bool) async {
        deviceNativeStateBox.mutate { $0.visionImmersiveOpen = isOpen }
        if let session = sessionsByRoute[.deviceNative] {
            await reloadDeviceNativeTab(tabID: session.id, session: session)
        }
    }

    private func handleClientProfileUpdated(_ profile: FyreClientProfile) async {
        guard lastRenderedDeviceNativeProfile != profile else { return }
        lastRenderedDeviceNativeProfile = profile
        guard let session = sessionsByRoute[.deviceNative] else { return }
        await reloadDeviceNativeTab(tabID: session.id, session: session)
    }

    private func reloadDeviceNativeTab(tabID: FyreTabID, session: FyreTabSession) async {
        let profile = host.currentClientProfile
        lastRenderedDeviceNativeProfile = profile
        let header = profile.acceptHeaderValue
        let parsed = FyreAcceptHeader.parse(header, fallbackProfile: profile)
            ?? FyreAcceptHeader(
                rawHeader: header,
                mediaType: FyreMediaType.swiftUIVML,
                quality: 1.0,
                parameters: Dictionary(uniqueKeysWithValues: profile.orderedParameters),
                profile: profile
            )
        let state = deviceNativeStateBox.read()
        let vml = ShowcaseFixtures.deviceNativeVML(acceptHeader: header, parsed: parsed, state: state)
        let rootID = await loadAndMeasureVML(
            vml,
            into: tabID,
            session: session,
            url: ShowcaseRoute.deviceNative.url,
            presentationHint: .replace
        )
        liveVMLOverrides[.deviceNative] = LiveVMLOverride(rootNodeID: rootID, vml: vml)
    }

    private func handleCustomEvent(
        elementID: String,
        name: String,
        detailJSON: String?,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        guard elementID == "dn-mac-paste", name == "paste" else { return }
        var pastedSummary = "Pasted empty clipboard"
        if let detailJSON,
           let data = detailJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let strings = obj["strings"] as? [String],
           let first = strings.first, !first.isEmpty {
            let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
            pastedSummary = "Pasted: \(String(trimmed.prefix(80)))"
        }
        deviceNativeStateBox.mutate { $0.macPastedPreview = pastedSummary }
        await updateText(elementID: "dn-mac-paste-status", text: pastedSummary, tabID: tabID, session: session)
    }

    private func handleAttributeMutation(
        elementID: String,
        name: String,
        value: String?,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        guard elementID == "dn-watch-crown-host",
              name.lowercased() == "crownvalue",
              let value,
              let parsed = Double(value),
              parsed.isFinite else {
            return
        }
        let clamped = min(max(parsed, 0), 100)
        deviceNativeStateBox.mutate { $0.watchCrownValue = clamped }
        await emitWatchCrownUpdate(value: clamped, tabID: tabID, session: session)
    }

    private func emitWatchCrownUpdate(value: Double, tabID: FyreTabID, session: FyreTabSession) async {
        let intVal = Int(value.rounded())
        var ops: [RenderOp] = []
        if let gaugeOp = attributeUpdateOp(elementID: "dn-watch-gauge", name: "value", value: "\(intVal)", tabID: tabID, session: session) {
            ops.append(gaugeOp)
        }
        if let readoutOp = textUpdateOp(elementID: "dn-watch-crown-readout", text: "\(intVal)", tabID: tabID, session: session) {
            ops.append(readoutOp)
        }
        if let hostOp = attributeUpdateOp(elementID: "dn-watch-crown-host", name: "crownValue", value: "\(intVal)", tabID: tabID, session: session) {
            ops.append(hostOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - Typography Remote Font Helpers

    private func loadShowcaseRemoteFonts(
        descriptors: [FyreFontFaceDescriptor],
        label: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        let startNanos = DispatchTime.now().uptimeNanoseconds
        var loadedNames: [String] = []

        do {
            for descriptor in descriptors {
                let registered = try await engine.fontRegistry.loadFont(descriptor)
                if let psName = registered.postScriptNames.first ?? registered.familyNames.first {
                    loadedNames.append(psName)
                }
            }
            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- startNanos) / 1_000_000.0
            let facesSummary = loadedNames.isEmpty ? label : loadedNames.joined(separator: ", ")
            await updateRemoteFontStatus(
                badge: "loaded",
                status: String(format: "Registered %@ -> [%@] in %.2f ms (swapped live).", label, facesSummary, elapsedMs),
                tabID: tabID,
                session: session
            )
        } catch {
            await updateRemoteFontStatus(
                badge: "error",
                status: "Failed to load \(label): \(error.localizedDescription)",
                tabID: tabID,
                session: session
            )
        }
    }

    private func updateRemoteFontStatus(
        badge: String,
        status: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []
        if let badgeOp = textUpdateOp(elementID: "font-remote-badge", text: badge, tabID: tabID, session: session) {
            ops.append(badgeOp)
        }
        if let statusOp = textUpdateOp(elementID: "font-remote-status", text: status, tabID: tabID, session: session) {
            ops.append(statusOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - View Style Sheets (VSS) Atomic RenderOp Helpers

    private static let vssThemes: [(className: String?, label: String, hex: String)] = [
        (nil, "Default", "#4f46e5"),
        ("ocean", "Ocean", "#0ea5e9"),
        ("emerald", "Emerald", "#10b981"),
        ("amber", "Amber", "#f59e0b"),
    ]

    private static let vssPadValues: [String] = ["10", "16", "24"]

    private func resetVSSState() {
        vssIsCompact = false
        vssIsHighlighted = false
        vssIsUnstyled = false
        vssThemeIndex = 0
        vssPadIndex = 1
    }

    private func emitVSSLiveUpdate(tabID: FyreTabID, session: FyreTabSession) async {
        let theme = Self.vssThemes[vssThemeIndex]
        let padValue = Self.vssPadValues[vssPadIndex]

        var classes: [String] = ["vss-card"]
        if vssIsCompact { classes.append("compact") }
        if vssIsHighlighted { classes.append("highlighted") }
        if let themeClass = theme.className { classes.append(themeClass) }
        if vssIsUnstyled { classes.append("vss-unstyled") }
        let classAttr = classes.joined(separator: " ")

        let statusText = "classes: \(classAttr) · theme: \(theme.label.lowercased()) (\(theme.hex)) · data-pad: \(padValue) · compact: \(vssIsCompact ? "on" : "off") · highlight: \(vssIsHighlighted ? "on" : "off") · reset: \(vssIsUnstyled ? "on" : "off")"

        var ops: [RenderOp] = []
        if let classOp = attributeUpdateOp(
            elementID: "vss-live-card",
            name: "class",
            value: classAttr,
            tabID: tabID,
            session: session
        ) {
            ops.append(classOp)
        }
        if let padOp = attributeUpdateOp(
            elementID: "vss-live-card",
            name: "data-pad",
            value: padValue,
            tabID: tabID,
            session: session
        ) {
            ops.append(padOp)
        }
        if let statusOp = textUpdateOp(
            elementID: "vss-live-status",
            text: statusText,
            tabID: tabID,
            session: session
        ) {
            ops.append(statusOp)
        }
        if let compactOp = textUpdateOp(
            elementID: "vss-toggle-compact-label",
            text: "Compact: \(vssIsCompact ? "On" : "Off")",
            tabID: tabID,
            session: session
        ) {
            ops.append(compactOp)
        }
        if let highlightOp = textUpdateOp(
            elementID: "vss-toggle-highlight-label",
            text: "Highlight: \(vssIsHighlighted ? "On" : "Off")",
            tabID: tabID,
            session: session
        ) {
            ops.append(highlightOp)
        }
        if let resetOp = textUpdateOp(
            elementID: "vss-toggle-reset-label",
            text: "Reset: \(vssIsUnstyled ? "On" : "Off")",
            tabID: tabID,
            session: session
        ) {
            ops.append(resetOp)
        }
        if let themeOp = textUpdateOp(
            elementID: "vss-cycle-theme-label",
            text: "Theme: \(theme.label)",
            tabID: tabID,
            session: session
        ) {
            ops.append(themeOp)
        }
        if let padLabelOp = textUpdateOp(
            elementID: "vss-cycle-pad-label",
            text: "data-pad: \(padValue)",
            tabID: tabID,
            session: session
        ) {
            ops.append(padLabelOp)
        }

        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - Animations & Motion Atomic RenderOp Helpers

    private struct TabNodeIDAllocationUnavailableError: Error {}

    private func switchAnimationTab(to tabKey: String, tabID: FyreTabID, session: FyreTabSession) async {
        guard tabKey != animActiveTab,
              let spec = ShowcaseFixtures.animationTabSpecs.first(where: { $0.id == tabKey }),
              let targetSlot = elementNode(withElementID: "anim-tab-slot-\(tabKey)", tabID: tabID, session: session),
              let pillNodeID = host.allocateNodeID(in: tabID) else {
            return
        }

        animActiveTab = tabKey
        var ops: [RenderOp] = []

        if let existingPill = elementNode(withElementID: "anim-tab-pill", tabID: tabID, session: session) {
            ops.append(.removeNode(nodeID: existingPill.id))
        }

        let newPill = ShowcaseFixtures.makeMatchedTabPillSubtree(
            nodeID: pillNodeID,
            color: spec.color
        )
        ops.append(.insertSubtree(parentID: targetSlot.id, previousSiblingID: nil, node: newPill))

        if let tabBarOp = attributeUpdateOp(elementID: "anim-tab-bar", name: "activeTab", value: tabKey, tabID: tabID, session: session) {
            ops.append(tabBarOp)
        }
        let plainDetail = spec.detail.replacingOccurrences(of: "&amp;", with: "&")
        if let detailOp = textUpdateOp(elementID: "anim-tab-detail", text: plainDetail, tabID: tabID, session: session) {
            ops.append(detailOp)
        }

        elementIndexByTab.removeValue(forKey: tabID)
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func toggleAnimationHeroCard(tabID: FyreTabID, session: FyreTabSession) async {
        guard let stage = elementNode(withElementID: "anim-hero-stage", tabID: tabID, session: session) else {
            return
        }

        let nextExpanded = !animHeroExpanded
        guard let nextCard = try? ShowcaseFixtures.makeHeroCardSubtree(expanded: nextExpanded, allocateID: {
            guard let id = self.host.allocateNodeID(in: tabID) else {
                throw TabNodeIDAllocationUnavailableError()
            }
            return id
        }) else {
            return
        }

        animHeroExpanded = nextExpanded
        var ops: [RenderOp] = []

        if let existingCard = elementNode(withElementID: "anim-hero-card", tabID: tabID, session: session) {
            ops.append(.removeNode(nodeID: existingCard.id))
        }

        ops.append(.insertSubtree(parentID: stage.id, previousSiblingID: nil, node: nextCard))
        ops.append(.setAttribute(nodeID: stage.id, name: "heroExpanded", value: animHeroExpanded ? "true" : "false"))

        elementIndexByTab.removeValue(forKey: tabID)
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func runAnimationSpringRace(tabID: FyreTabID, session: FyreTabSession) async {
        animRaceFinished.toggle()
        animRaceTick += 1
        let tickStr = "\(animRaceTick)"

        var ops: [RenderOp] = []
        for curve in ShowcaseFixtures.animationRaceCurves {
            let elemID = "anim-race-orb-\(curve.id)"
            let style = "fill(.\(curve.color)).\(ShowcaseFixtures.animationRaceOrbStyle(curveExpr: curve.animExpr, finished: animRaceFinished))"
            if let styleOp = attributeUpdateOp(elementID: elemID, name: "style", value: style, tabID: tabID, session: session) {
                ops.append(styleOp)
            }
            if let tickOp = attributeUpdateOp(elementID: elemID, name: "raceTick", value: tickStr, tabID: tabID, session: session) {
                ops.append(tickOp)
            }
        }
        if let btnOp = textUpdateOp(
            elementID: "btn-anim-race-label",
            text: animRaceFinished ? "Reset Race" : "Run Race",
            tabID: tabID,
            session: session
        ) {
            ops.append(btnOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func rippleAnimationWave(tabID: FyreTabID, session: FyreTabSession) async {
        animWaveLifted.toggle()
        animWaveTick += 1
        let tickStr = "\(animWaveTick)"
        let colors = ["blue", "cyan", "mint", "purple", "pink"]

        var ops: [RenderOp] = []
        for (idx, color) in colors.enumerated() {
            let elemID = "anim-wave-dot-\(idx)"
            let style = "fill(.\(color)).\(ShowcaseFixtures.animationWaveDotStyle(index: idx, lifted: animWaveLifted))"
            if let styleOp = attributeUpdateOp(elementID: elemID, name: "style", value: style, tabID: tabID, session: session) {
                ops.append(styleOp)
            }
            if let tickOp = attributeUpdateOp(elementID: elemID, name: "waveTick", value: tickStr, tabID: tabID, session: session) {
                ops.append(tickOp)
            }
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func triggerAnimationKeyframes(_ elementIDs: [String], tabID: FyreTabID, session: FyreTabSession) async {
        var ops: [RenderOp] = []
        for elemID in elementIDs {
            let nextTick = (animKeyframeTicks[elemID] ?? 0) + 1
            animKeyframeTicks[elemID] = nextTick
            if let op = attributeUpdateOp(elementID: elemID, name: "tick", value: "\(nextTick)", tabID: tabID, session: session) {
                ops.append(op)
            }
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func updateAnimationOdometer(delta: Int, jumpRandom: Bool, tabID: FyreTabID, session: FyreTabSession) async {
        if jumpRandom {
            let presets = [256, 4_096, 8_192, 9_999, 1_337, 65_536]
            let nextIndex = (animOdometerTick + 1) % presets.count
            animOdometerValue = presets[nextIndex]
        } else {
            animOdometerValue = max(0, animOdometerValue + delta)
        }
        animOdometerTick += 1

        let formatted = animOdometerValue.formatted(.number)
        var ops: [RenderOp] = []
        if let textOp = textUpdateOp(elementID: "anim-odometer", text: formatted, tabID: tabID, session: session) {
            ops.append(textOp)
        }
        if let tickOp = attributeUpdateOp(elementID: "anim-odometer", name: "odometerTick", value: "\(animOdometerTick)", tabID: tabID, session: session) {
            ops.append(tickOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func flipAnimationCard(tabID: FyreTabID, session: FyreTabSession) async {
        animCardFlipped.toggle()
        let flag = animCardFlipped ? "true" : "false"

        let frontStyle = "padding(18).frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading).background(.linearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).\(ShowcaseFixtures.animationFlipFaceStyle(isFront: true, flipped: animCardFlipped))"
        let backStyle = "padding(18).frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading).background(.linearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).\(ShowcaseFixtures.animationFlipFaceStyle(isFront: false, flipped: animCardFlipped))"

        var ops: [RenderOp] = []
        if let s1 = attributeUpdateOp(elementID: "anim-flip-front", name: "style", value: frontStyle, tabID: tabID, session: session) {
            ops.append(s1)
        }
        if let f1 = attributeUpdateOp(elementID: "anim-flip-front", name: "flipped", value: flag, tabID: tabID, session: session) {
            ops.append(f1)
        }
        if let s2 = attributeUpdateOp(elementID: "anim-flip-back", name: "style", value: backStyle, tabID: tabID, session: session) {
            ops.append(s2)
        }
        if let f2 = attributeUpdateOp(elementID: "anim-flip-back", name: "flipped", value: flag, tabID: tabID, session: session) {
            ops.append(f2)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func triggerAnimationSymbols(tabID: FyreTabID, session: FyreTabSession) async {
        animSymbolTick += 1
        let tickStr = "\(animSymbolTick)"
        let ids = ["anim-sym-wiggle", "anim-sym-breathe", "anim-sym-rotate", "anim-sym-varcolor", "anim-sym-bounce"]
        var ops: [RenderOp] = []
        for elemID in ids {
            if let op = attributeUpdateOp(elementID: elemID, name: "symTick", value: tickStr, tabID: tabID, session: session) {
                ops.append(op)
            }
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - Domain Mutation Helpers

    private func appendCounterHistory(_ step: String) {
        counterHistoryEntries.append(step)
        if counterHistoryEntries.count > 5 {
            counterHistoryEntries.removeFirst(counterHistoryEntries.count - 5)
        }
    }

    private func emitCounterUpdate(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []
        if let valueOp = textUpdateOp(
            elementID: "counter-value",
            text: "\(counterValue)",
            tabID: tabID,
            session: session
        ) {
            ops.append(valueOp)
        }
        let interactionWord = counterInteractionCount == 1 ? "interaction" : "interactions"
        let statusText = counterInteractionCount == 0
            ? "Ready - 0 interactions"
            : "Synced via RenderCommit - \(counterInteractionCount) \(interactionWord)"
        if let statusOp = textUpdateOp(
            elementID: "counter-status",
            text: statusText,
            tabID: tabID,
            session: session
        ) {
            ops.append(statusOp)
        }
        if let historyOp = textUpdateOp(
            elementID: "counter-history",
            text: counterHistoryEntries.joined(separator: "  ·  "),
            tabID: tabID,
            session: session
        ) {
            ops.append(historyOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func toggleFormattingControl(
        _ name: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        if activeFormattingControls.contains(name) {
            activeFormattingControls.remove(name)
        } else {
            activeFormattingControls.insert(name)
        }
        let ordered = ["Bold", "Italic", "Underline"].filter { activeFormattingControls.contains($0) }
        let status = ordered.isEmpty ? "None" : ordered.joined(separator: ", ")
        var ops: [RenderOp] = []
        if let op = textUpdateOp(elementID: "buttons-cg-status", text: status, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "buttons-last-action", text: "ControlGroup: \(status)", tabID: tabID, session: session) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func updateMenuAction(
        _ text: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []
        if let op = textUpdateOp(elementID: "buttons-menu-status", text: text, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "buttons-last-action", text: "Menu: \(text)", tabID: tabID, session: session) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitProgressUpdate(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        let percent = Int((progressValue * 100.0).rounded())
        var ops: [RenderOp] = []
        if let op = attributeUpdateOp(
            elementID: "ind-progress",
            name: "value",
            value: String(format: "%.2f", progressValue),
            tabID: tabID,
            session: session
        ) {
            ops.append(op)
        }
        if let op = textUpdateOp(
            elementID: "ind-progress-label",
            text: "\(percent)%",
            tabID: tabID,
            session: session
        ) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func applyCollectionsFilter(
        _ filter: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        collectionsFilter = filter
        if let selectedRow = collectionsSelectedRow,
           !ShowcaseFixtures.collectionItemIDs(forFilter: filter).contains(selectedRow) {
            collectionsSelectedRow = nil
        }
        let vml = ShowcaseFixtures.activeCollectionsVML(filter: filter, selectedRow: collectionsSelectedRow)
        let rootID = await loadAndMeasureVML(
            vml,
            into: tabID,
            session: session,
            url: ShowcaseRoute.collections.url,
            presentationHint: .replace
        )
        if let rootID {
            liveVMLOverrides[.collections] = LiveVMLOverride(rootNodeID: rootID, vml: vml)
        }
    }

    private func emitTrimUpdate(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        let fraction = String(format: "%.2f", gfxTrimPercent / 100.0)
        #if os(watchOS)
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 8).rotationEffect(.degrees(-90)).frame(width: 78, height: 78)"
        #elseif os(tvOS)
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 14).rotationEffect(.degrees(-90)).frame(width: 160, height: 160)"
        #else
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 10).rotationEffect(.degrees(-90)).frame(width: 110, height: 110)"
        #endif
        var ops: [RenderOp] = []
        if let op = attributeUpdateOp(elementID: "gfx-trim-ring", name: "style", value: ringStyle, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "gfx-trim-label", text: "\(Int(gfxTrimPercent.rounded()))%", tabID: tabID, session: session) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitGraphicsEffectsUpdate(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []
        if let op = textUpdateOp(elementID: "gfx-rotation-val", text: "\(Int(gfxRotationDegrees.rounded()))°", tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "gfx-opacity-val", text: "\(Int(gfxOpacityPercent.rounded()))%", tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "gfx-blur-val", text: String(format: "%.1f pt", gfxBlurRadius), tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = buildGraphicsEffectCardStyleOp(tabID: tabID, session: session) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitMediaVariableUpdate(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        let fraction = String(format: "%.2f", mediaVarPercent / 100.0)
        var ops: [RenderOp] = []
        if let op = textUpdateOp(elementID: "media-var-label", text: "\(Int(mediaVarPercent.rounded()))%", tabID: tabID, session: session) {
            ops.append(op)
        }
        for symID in ["media-sym-wifi", "media-sym-speaker", "media-sym-chart", "media-sym-cellular"] {
            if let op = attributeUpdateOp(elementID: symID, name: "variableValue", value: fraction, tabID: tabID, session: session) {
                ops.append(op)
            }
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func buildGraphicsEffectCardStyleOp(tabID: FyreTabID, session: FyreTabSession) -> RenderOp? {
        let opacity = String(format: "%.2f", gfxOpacityPercent / 100.0)
        let degrees = String(format: "%.0f", gfxRotationDegrees)
        let blur = String(format: "%.1f", gfxBlurRadius)
        #if os(watchOS)
        let style = "padding(12).frame(maxWidth: .infinity).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 14, style: .continuous)).foregroundStyle(.white).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #elseif os(tvOS)
        let style = "padding(28).frame(maxWidth: 340).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 24, style: .continuous)).foregroundStyle(.white).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #else
        let style = "padding(18).frame(maxWidth: 240).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).foregroundStyle(.white).shadow(radius: 8, y: 4).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #endif
        return attributeUpdateOp(
            elementID: "gfx-fx-card",
            name: "style",
            value: style,
            tabID: tabID,
            session: session
        )
    }

    private func loadResiliencyScenario(
        _ scenario: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        session.clearDiagnostics()
        let vml = ShowcaseFixtures.activeResiliencyLabVML(scenario: scenario)
        if scenario == "clean" {
            liveVMLOverrides.removeValue(forKey: .resiliencyLab)
        }
        let rootID = await loadAndMeasureVML(
            vml,
            into: tabID,
            session: session,
            url: ShowcaseRoute.resiliencyLab.url,
            presentationHint: .replace
        )
        if scenario != "clean", let rootID {
            liveVMLOverrides[.resiliencyLab] = LiveVMLOverride(rootNodeID: rootID, vml: vml)
        }
    }

    private func handleDialogResponse(requestID: UInt64, response: FyreDialogResponse) async {
        let pending = pendingDialogTabs.removeValue(forKey: requestID)
        let session = pending.flatMap { engine.session(for: $0.tabID) } ?? sessionsByRoute[.navigation]
        guard let session, session.store.root != nil else {
            return
        }

        let responseSummary: String
        switch response {
        case .accepted(let text):
            if let text, !text.isEmpty {
                responseSummary = "accepted: \(text)"
            } else {
                responseSummary = "accepted"
            }
        case .dismissed:
            responseSummary = "dismissed"
        }

        let statusText: String
        if let kindLabel = pending?.kindLabel {
            statusText = "\(kindLabel) #\(requestID) -> \(responseSummary)"
        } else {
            statusText = "#\(requestID) -> \(responseSummary)"
        }

        await updateText(
            elementID: "nav-dialog-status",
            text: statusText,
            tabID: session.id,
            session: session
        )
    }

    private func updateText(
        elementID: String,
        text: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        guard let op = textUpdateOp(elementID: elementID, text: text, tabID: tabID, session: session) else {
            return
        }
        _ = await emitAndMeasureOps([op], tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func allocateDialogID() -> UInt64 {
        let id = nextDialogID
        nextDialogID &+= 1
        return id
    }

    // MARK: - Benchmark Execution

    /// Triggers `count` sequential 200-op `RenderCommit` bursts timed with `OSSignposter`.
    public func runBenchmarkBursts(count: Int, tabID: FyreTabID, session: FyreTabSession) async {
        guard let task = startBenchmarkTask(count: count, tabID: tabID, session: session) else {
            return
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @discardableResult
    private func startBenchmarkTask(
        count: Int,
        tabID: FyreTabID,
        session: FyreTabSession
    ) -> Task<Void, Never>? {
        guard !isRunningBenchmark else { return nil }
        benchmarkGeneration &+= 1
        let generation = benchmarkGeneration
        isRunningBenchmark = true

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.benchmarkGeneration == generation {
                    self.isRunningBenchmark = false
                    self.benchmarkTask = nil
                }
            }
            await self.executeBenchmarkBursts(
                count: count,
                tabID: tabID,
                session: session,
                generation: generation
            )
        }
        benchmarkTask = task
        return task
    }

    private func cancelBenchmarkTask() {
        benchmarkGeneration &+= 1
        benchmarkTask?.cancel()
        benchmarkTask = nil
        isRunningBenchmark = false
    }

    private func executeBenchmarkBursts(
        count: Int,
        tabID: FyreTabID,
        session: FyreTabSession,
        generation: UInt64
    ) async {
        for _ in 0..<count {
            guard !Task.isCancelled,
                  benchmarkGeneration == generation,
                  engine.session(for: tabID) === session,
                  session.store.root != nil
            else {
                break
            }

            let nextBurstIndex = benchmarkBurstCount + 1
            let ops = buildBenchmarkBurstOps(burstIndex: nextBurstIndex, tabID: tabID, session: session)
            guard !ops.isEmpty else { break }

            guard let latencyMs = await emitAndMeasureOps(
                ops,
                tabID: tabID,
                session: session,
                signpostBenchmark: true
            ) else {
                // Timed out, cancelled, or session replaced — do not count an unapplied burst.
                break
            }

            guard !Task.isCancelled, benchmarkGeneration == generation else {
                break
            }

            benchmarkBurstCount = nextBurstIndex
            recordBenchmarkSample(latencyMs)
        }

        guard !Task.isCancelled,
              benchmarkGeneration == generation,
              engine.session(for: tabID) === session,
              session.store.root != nil
        else {
            return
        }
        await syncBenchmarkHUDNodes(tabID: tabID, session: session)
    }

    private func buildBenchmarkBurstOps(
        burstIndex: Int,
        tabID: FyreTabID,
        session: FyreTabSession
    ) -> [RenderOp] {
        var ops: [RenderOp] = []
        ops.reserveCapacity(ShowcaseFixtures.benchmarkOpsPerBurst)

        for row in 0..<ShowcaseFixtures.benchmarkRowCount {
            guard let element = elementNode(
                withElementID: "bench-cell-\(row)",
                tabID: tabID,
                session: session
            ) else {
                continue
            }
            let token = (burstIndex &* 31 &+ row) % 1000
            let formattedToken = String(format: "%03d", token)
            ops.append(Self.textUpdateOp(for: element, text: "burst #\(burstIndex)   val \(formattedToken)"))
            ops.append(.setAttribute(nodeID: element.id, name: "data-burst", value: "\(burstIndex)"))
        }

        return ops
    }

    private func recordBenchmarkSample(_ latencyMs: Double) {
        var updated = benchmarkSamplesMs
        updated.append(latencyMs)
        if updated.count > Self.maxBenchmarkSamples {
            updated.removeFirst(updated.count - Self.maxBenchmarkSamples)
        }
        benchmarkSamplesMs = updated
    }

    private func recomputeBenchmarkPercentiles() {
        guard !benchmarkSamplesMs.isEmpty else {
            benchmarkP50Ms = nil
            benchmarkP95Ms = nil
            return
        }
        let sorted = benchmarkSamplesMs.sorted()
        let p50Index = min(max(Int(ceil(0.50 * Double(sorted.count))) - 1, 0), sorted.count - 1)
        let p95Index = min(max(Int(ceil(0.95 * Double(sorted.count))) - 1, 0), sorted.count - 1)
        benchmarkP50Ms = sorted[p50Index]
        benchmarkP95Ms = sorted[p95Index]
    }

    private func resetBenchmark(tabID: FyreTabID, session: FyreTabSession) async {
        cancelBenchmarkTask()
        benchmarkSamplesMs.removeAll()
        benchmarkBurstCount = 0
        await loadAndMeasureVML(
            ShowcaseFixtures.activeBenchmarkVML,
            into: tabID,
            session: session,
            url: ShowcaseRoute.benchmark.url,
            presentationHint: .replace
        )
    }

    private func syncBenchmarkHUDNodes(
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        var ops: [RenderOp] = []
        let lastText = benchmarkSamplesMs.last.map { String(format: "%.2f ms", $0) } ?? "-- ms"
        let p50Text = benchmarkP50Ms.map { String(format: "%.2f ms", $0) } ?? "-- ms"
        let p95Text = benchmarkP95Ms.map { String(format: "%.2f ms", $0) } ?? "-- ms"

        if let op = textUpdateOp(elementID: "bench-hud-last", text: lastText, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "bench-hud-p50", text: p50Text, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "bench-hud-p95", text: p95Text, tabID: tabID, session: session) {
            ops.append(op)
        }
        if let op = textUpdateOp(elementID: "bench-hud-runs", text: "\(benchmarkBurstCount)", tabID: tabID, session: session) {
            ops.append(op)
        }

        guard !ops.isEmpty else { return }
        _ = host.emitOps(tabID: tabID, ops: ops)
    }

    // MARK: - Commit-to-Apply Latency Measurement

    private func emitAndMeasureOps(
        _ ops: [RenderOp],
        tabID: FyreTabID,
        session: FyreTabSession,
        signpostBenchmark: Bool
    ) async -> Double? {
        let intervalState: OSSignpostIntervalState?
        if signpostBenchmark {
            let signpostID = signposter.makeSignpostID()
            intervalState = signposter.beginInterval("RenderCommitBurst", id: signpostID, "ops=\(ops.count)")
        } else {
            intervalState = nil
        }

        let startNanos = DispatchTime.now().uptimeNanoseconds
        let commit = host.emitOps(tabID: tabID, ops: ops)

        defer {
            if let intervalState {
                signposter.endInterval("RenderCommitBurst", intervalState, "seq=\(commit.sequence)")
            }
        }

        let applied = await waitUntilApplied(sequence: commit.sequence, in: session, tabID: tabID)
        let endNanos = DispatchTime.now().uptimeNanoseconds
        let latencyMs = Double(endNanos &- startNanos) / 1_000_000.0

        if applied {
            latestCommitLatencyMs = latencyMs
            return latencyMs
        }
        return nil
    }

    @discardableResult
    private func loadAndMeasureVML(
        _ vml: String,
        into tabID: FyreTabID,
        session: FyreTabSession,
        url: URL,
        presentationHint: FyrePresentationHint?
    ) async -> FyreNodeID? {
        let startNanos = DispatchTime.now().uptimeNanoseconds
        guard let commit = host.loadVML(
            vml,
            into: tabID,
            url: url,
            presentationHint: presentationHint
        ) else {
            return nil
        }
        let loadedRootID: FyreNodeID?
        if case let .resetDocument(root) = commit.ops.first {
            loadedRootID = root.id
        } else {
            loadedRootID = nil
        }
        elementIndexByTab.removeValue(forKey: tabID)

        let applied = await waitUntilApplied(sequence: commit.sequence, in: session, tabID: tabID)
        if applied {
            let endNanos = DispatchTime.now().uptimeNanoseconds
            latestCommitLatencyMs = Double(endNanos &- startNanos) / 1_000_000.0
        }
        return loadedRootID ?? session.store.root?.id
    }

    private func waitUntilApplied(
        sequence targetSequence: UInt64,
        in session: FyreTabSession,
        tabID: FyreTabID
    ) async -> Bool {
        guard targetSequence > 0 else { return false }
        let deadline = ContinuousClock.now.advanced(by: Self.commitWaitTimeout)

        while session.store.lastSequence < targetSequence {
            if Task.isCancelled || engine.session(for: tabID) !== session {
                return false
            }
            let remaining = deadline - ContinuousClock.now
            if remaining <= .zero {
                return false
            }
            await waitForSequenceChange(
                in: session,
                targetSequence: targetSequence,
                timeout: min(remaining, Self.commitWaitSliceTimeout)
            )
        }
        return true
    }

    private func waitForSequenceChange(
        in session: FyreTabSession,
        targetSequence: UInt64,
        timeout: Duration
    ) async {
        let signal = SignalContinuation()
        let observed = withObservationTracking {
            session.store.lastSequence
        } onChange: {
            signal.resume()
        }
        if observed >= targetSequence {
            return
        }

        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            signal.resume()
        }
        defer { timeoutTask.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                signal.install(continuation)
            }
        } onCancel: {
            signal.resume()
        }
    }
}
