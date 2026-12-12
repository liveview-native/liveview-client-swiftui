import Foundation
import Observation
import os
import SwiftUI
import Synchronization
import FyreBridge
#if os(iOS)
import UIKit
#endif

/// Reports the layout frame (in global hosting coordinates) of the startup Retry button
/// when `FyreView` is presenting its startup error fallback.
struct FyreStartupRetryFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

/// Reference-counted lifecycle owner for a `FyreView(url:engine:)`-managed session.
///
/// Stored in SwiftUI `@State` so transient `.onDisappear` transitions (tab switches,
/// navigation pushes, window miniaturization) keep the session alive while permanent
/// view-identity destruction closes the tab cleanly via an uncancelled `@MainActor` task.
@Observable
@MainActor
private final class OwnedSessionBox {
    private struct Storage: @unchecked Sendable {
        var engine: FyreEngine?
        var session: FyreTabSession?
    }

    @ObservationIgnored
    private let storageLock = Mutex(Storage())

    var session: FyreTabSession?

    init() {}

    func adopt(_ newSession: FyreTabSession?, engine: FyreEngine) -> FyreTabSession? {
        let previous = session
        storageLock.withLock { storage in
            storage.engine = engine
            storage.session = newSession
        }
        session = newSession
        return previous
    }

    deinit {
        let (engine, sessionToClose) = storageLock.withLock { storage -> (FyreEngine?, FyreTabSession?) in
            let pair = (storage.engine, storage.session)
            storage.engine = nil
            storage.session = nil
            return pair
        }
        if let engine, let sessionToClose {
            Task { @MainActor in
                await engine.closeTab(sessionToClose)
            }
        }
    }
}

/// Embeds a live Fyre tab session inside a SwiftUI view hierarchy, synchronizing
/// viewport geometry, system appearance/accessibility preferences, scene visibility,
/// and native modal dialogs with the engine.
@MainActor
public struct FyreView: View {
    private struct OpenTaskID: Hashable {
        let url: URL?
        let retryNonce: UInt64
    }

    private let engine: FyreEngine
    private let initialURL: URL?
    private let externalSession: FyreTabSession?
    private let loadingIndicatorDelay: Duration
    private let explicitReachability: FyreReachabilityMonitor?
    private let deepLinkConfiguration: FyreDeepLinkConfiguration?
    private let autoReloadOnReconnect: Bool

    @State private var ownedSessionBox = OwnedSessionBox()
    @State private var startupError: String?
    @State private var showLoadingIndicator: Bool = false
    @State private var openGeneration: UInt64 = 0
    @State private var activeOpenGeneration: UInt64?
    @State private var retryNonce: UInt64 = 0
    @State private var lastAppliedInitialURL: URL?
    @State private var hasAppliedInitialURL: Bool = false
    @State private var pendingDeepLinkURL: URL?
    @State private var lastViewportSize: CGSize = .zero
    @State private var lastSafeAreaInsets: EdgeInsets = EdgeInsets()
    @State private var keyboardInsetBottom: Double = 0
    @State private var isContentVisible: Bool = false

    @Namespace private var fyreNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.fyreReachabilityMonitor) private var environmentReachability

    /// Creates a `FyreView` that opens and manages its own ``FyreTabSession`` on `engine`.
    ///
    /// `loadingIndicatorDelay` suppresses transient Frame-0 spinner flashes for fast local,
    /// cached, or preloaded documents while still showing a `ProgressView` if initial loading
    /// takes noticeable time.
    public init(
        url: URL?,
        engine: FyreEngine,
        loadingIndicatorDelay: Duration = .milliseconds(150),
        reachability: FyreReachabilityMonitor? = nil,
        deepLinkConfiguration: FyreDeepLinkConfiguration? = nil,
        autoReloadOnReconnect: Bool = false
    ) {
        self.engine = engine
        self.initialURL = url
        self.externalSession = nil
        self.loadingIndicatorDelay = loadingIndicatorDelay
        self.explicitReachability = reachability
        self.deepLinkConfiguration = deepLinkConfiguration
        self.autoReloadOnReconnect = autoReloadOnReconnect
    }

    /// Creates a `FyreView` bound to an existing, caller-managed ``FyreTabSession``.
    public init(
        session: FyreTabSession,
        reachability: FyreReachabilityMonitor? = nil,
        deepLinkConfiguration: FyreDeepLinkConfiguration? = nil,
        autoReloadOnReconnect: Bool = false
    ) {
        self.engine = session.engine
        self.initialURL = nil
        self.externalSession = session
        self.loadingIndicatorDelay = .milliseconds(150)
        self.explicitReachability = reachability
        self.deepLinkConfiguration = deepLinkConfiguration
        self.autoReloadOnReconnect = autoReloadOnReconnect
    }

    private var activeSession: FyreTabSession? {
        externalSession ?? ownedSessionBox.session
    }

    private var activeReachability: FyreReachabilityMonitor? {
        explicitReachability ?? environmentReachability
    }

    public var body: some View {
        SwiftUI.Group {
            if let session = activeSession {
                sessionContent(for: session)
                    .id(session.id)
            } else {
                FyreStartupLifecycleContentView(
                    engine: engine,
                    initialURL: initialURL,
                    startupError: startupError,
                    showLoadingIndicator: showLoadingIndicator,
                    isOpening: activeOpenGeneration != nil,
                    reachability: activeReachability,
                    autoReloadOnReconnect: autoReloadOnReconnect,
                    onRetry: {
                        retryNonce &+= 1
                    }
                )
            }
        }
        .modifier(
            FyreOptionalDeepLinkModifier(
                configuration: deepLinkConfiguration,
                activeSession: activeSession,
                onDeferredURL: { deferredURL in
                    pendingDeepLinkURL = deferredURL
                }
            )
        )
        .task(id: OpenTaskID(url: initialURL, retryNonce: retryNonce)) {
            guard externalSession == nil else { return }
            if let startupOrigin = FyreLifecycleTemplateStore.originKey(for: initialURL) {
                engine.lifecycleTemplates.preloadOrigin(startupOrigin)
            }
            if let existing = ownedSessionBox.session {
                if !hasAppliedInitialURL || initialURL != lastAppliedInitialURL {
                    hasAppliedInitialURL = true
                    lastAppliedInitialURL = initialURL
                    if let initialURL {
                        existing.navigate(to: initialURL)
                    }
                }
                return
            }
            await openOwnedTab(for: initialURL)
        }
    }

    @ViewBuilder
    private func sessionContent(for session: FyreTabSession) -> some View {
        FyreSessionModalHost(
            session: session,
            navigation: session.navigation,
            namespace: fyreNamespace
        ) {
            FyreRootDocumentView(
                session: session,
                reachability: activeReachability,
                autoReloadOnReconnect: autoReloadOnReconnect
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
        .modifier(FyreVoiceOverFocusSyncModifier(session: session, isContentVisible: isContentVisible))
        .modifier(FyreClientProfileSyncModifier(engine: engine, viewportSize: lastViewportSize))
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            lastViewportSize = newSize
            updateViewport(for: session, size: newSize)
        }
        .onGeometryChange(for: EdgeInsets.self) { proxy in
            proxy.safeAreaInsets
        } action: { newInsets in
            lastSafeAreaInsets = newInsets
            syncCSSEnv(for: session, safeArea: newInsets)
        }
        .onChange(of: displayScale) { _, _ in
            if lastViewportSize.width > 0 || lastViewportSize.height > 0 {
                updateViewport(for: session, size: lastViewportSize)
            }
        }
        .onChange(of: dynamicTypeSize) { _, _ in
            syncCSSEnv(for: session, safeArea: lastSafeAreaInsets)
        }
        .onAppear {
            isContentVisible = true
            syncPreferences()
            syncCSSEnv(for: session, safeArea: lastSafeAreaInsets)
            session.noteFyreViewMounted(true)
            session.setVisibility(scenePhase == .active)
        }
        .onDisappear {
            isContentVisible = false
            session.noteFyreViewMounted(false)
            session.setVisibility(false)
        }
        .onChange(of: colorScheme) { _, _ in
            syncPreferences()
        }
        .onChange(of: accessibilityReduceMotion) { _, _ in
            syncPreferences()
        }
        .onChange(of: colorSchemeContrast) { _, _ in
            syncPreferences()
        }
        .onChange(of: scenePhase) { _, newPhase in
            session.setVisibility(isContentVisible && newPhase == .active)
            if newPhase == .background {
                engine.flushStorage()
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            let inset = Self.keyboardBottomInset(from: notification)
            if keyboardInsetBottom != inset {
                keyboardInsetBottom = inset
                syncCSSEnv(for: session, safeArea: lastSafeAreaInsets)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            if keyboardInsetBottom != 0 {
                keyboardInsetBottom = 0
                syncCSSEnv(for: session, safeArea: lastSafeAreaInsets)
            }
        }
        #endif
        .modifier(
            FyreDialogPresenter(
                session: session,
                isActiveHost: session.navigation.activeSheet == nil
                    && session.navigation.activeFullScreenCover == nil
            )
        )
        .background {
            SwiftUI.Color.clear
                .modifier(FyreFilePickerPresenter(coordinator: engine.filePickerCoordinator))
        }
        #if DEBUG
        .overlay {
            FyreNodeHighlightOverlay(session: session)
        }
        .overlay(alignment: .bottom) {
            FyreDiagnosticsOverlay(session: session)
        }
        #endif
    }

    private func openOwnedTab(for url: URL?) async {
        if let startupOrigin = FyreLifecycleTemplateStore.originKey(for: url) {
            engine.lifecycleTemplates.preloadOrigin(startupOrigin)
        }
        openGeneration &+= 1
        let generation = openGeneration
        activeOpenGeneration = generation
        startupError = nil
        showLoadingIndicator = false

        let delay = loadingIndicatorDelay
        let spinnerTask: Task<Void, Never>?
        if delay <= .zero {
            showLoadingIndicator = true
            spinnerTask = nil
        } else {
            spinnerTask = Task { @MainActor in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                if activeSession == nil && startupError == nil && openGeneration == generation {
                    showLoadingIndicator = true
                }
            }
        }

        defer {
            spinnerTask?.cancel()
            if openGeneration == generation {
                showLoadingIndicator = false
            }
            if activeOpenGeneration == generation {
                activeOpenGeneration = nil
            }
        }

        do {
            let opened = try await engine.openTab(url: url)
            guard !Task.isCancelled, openGeneration == generation else {
                let engineToClose = engine
                Task { @MainActor in
                    await engineToClose.closeTab(opened)
                }
                return
            }
            let previous = ownedSessionBox.adopt(opened, engine: engine)
            if let previous, previous !== opened {
                let engineToClose = engine
                Task { @MainActor in
                    await engineToClose.closeTab(previous)
                }
            }
            hasAppliedInitialURL = true
            lastAppliedInitialURL = url
            startupError = nil
            if let deferredURL = pendingDeepLinkURL {
                pendingDeepLinkURL = nil
                opened.navigate(to: deferredURL)
            }
        } catch is CancellationError {
            return
        } catch {
            guard openGeneration == generation else { return }
            let description = error.localizedDescription
            FyreLoggers.navigation.error("Failed to open tab: \(description, privacy: .public)")
            startupError = description
        }
    }

    private func updateViewport(for session: FyreTabSession, size: CGSize) {
        let rawWidth = Double(size.width)
        let rawHeight = Double(size.height)
        guard rawWidth.isFinite, rawHeight.isFinite else { return }

        let rawScale = Double(displayScale)
        let safeScale = (rawScale.isFinite && rawScale > 0) ? rawScale : 1.0
        let metrics = FyreViewportMetrics(
            width: max(0, rawWidth),
            height: max(0, rawHeight),
            scaleFactor: safeScale,
            refreshRateHz: FyreDisplayMetrics.currentRefreshRateHz()
        )
        session.setViewport(metrics)
    }

    private func syncCSSEnv(for session: FyreTabSession, safeArea: EdgeInsets) {
        func safeNonNegative(_ value: CGFloat) -> Double {
            let d = Double(value)
            return d.isFinite ? max(0, d) : 0
        }
        let env = FyreCSSEnv(
            safeAreaTop: safeNonNegative(safeArea.top),
            safeAreaBottom: safeNonNegative(safeArea.bottom),
            safeAreaLeading: safeNonNegative(safeArea.leading),
            safeAreaTrailing: safeNonNegative(safeArea.trailing),
            keyboardInsetBottom: max(0, keyboardInsetBottom),
            preferredTextScale: FyreDynamicTypeScale.scaleFactor(for: dynamicTypeSize)
        )
        session.setCSSEnv(env)
    }

    #if os(iOS)
    private static func keyboardBottomInset(from notification: Notification) -> Double {
        guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return 0
        }
        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        let screenHeight = activeScene?.screen.bounds.height ?? 0
        guard screenHeight > 0 else { return 0 }
        let overlap = Double(screenHeight - endFrame.origin.y)
        return overlap.isFinite ? max(0, overlap) : 0
    }
    #endif

    // MARK: - Preferences

    private func syncPreferences() {
        let mappedScheme: FyreColorScheme = (colorScheme == .dark) ? .dark : .light
        let preferences = FyreUserPreferences(
            colorScheme: mappedScheme,
            reducedMotion: accessibilityReduceMotion,
            highContrast: colorSchemeContrast == .increased
        )
        engine.setPreferences(preferences)
    }
}

// MARK: - Isolated Child Views & Presenters

/// Synchronizes live SwiftUI environment traits (orientation, size classes, color scheme,
/// contrast, reduced motion/transparency, Dynamic Type, bold text, locale, RTL direction,
/// timezone, calendar, and visionOS spatial mode) into `engine.setClientProfile(_:)` so the
/// RFC 9110 `Accept: text/swiftui+vml; ...` header updates in real time.
@MainActor
private struct FyreClientProfileSyncModifier: ViewModifier {
    let engine: FyreEngine
    let viewportSize: CGSize

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.displayScale) private var displayScale
    @Environment(\.fyreSpatialMode) private var fyreSpatialMode
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif

    private var computedProfile: FyreClientProfile {
        var profile = FyreClientProfile.currentSystemDefault(
            spatial: fyreSpatialMode,
            locale: locale,
            timeZone: timeZone
        )

        if viewportSize.width.isFinite, viewportSize.height.isFinite,
           viewportSize.width > 0, viewportSize.height > 0 {
            profile.orientation = viewportSize.width >= viewportSize.height ? .landscape : .portrait
        }

        #if !os(macOS)
        if let horizontalSizeClass {
            profile.horizontalSizeClass = horizontalSizeClass == .compact ? .compact : .regular
        }
        if let verticalSizeClass {
            profile.verticalSizeClass = verticalSizeClass == .compact ? .compact : .regular
        }
        #endif

        let rawScale = Double(displayScale)
        if rawScale.isFinite && rawScale > 0 {
            profile.displayScale = rawScale
        }

        profile.colorScheme = (colorScheme == .dark) ? .dark : .light
        profile.contrast = (colorSchemeContrast == .increased) ? .increased : .standard
        profile.reducedMotion = reduceMotion
        profile.reducedTransparency = reduceTransparency
        profile.dynamicType = Self.dynamicTypeToken(for: dynamicTypeSize)
        profile.boldText = (legibilityWeight == .bold)
        profile.layoutDirection = (layoutDirection == .rightToLeft) ? .rtl : .ltr
        profile.calendar = FyreClientProfile.canonicalCalendarName(calendar.identifier)

        return profile
    }

    func body(content: Content) -> some View {
        let profile = computedProfile
        content
            .onAppear {
                engine.setClientProfile(profile)
            }
            .onChange(of: profile) { _, updated in
                engine.setClientProfile(updated)
            }
    }

    private static func dynamicTypeToken(for size: DynamicTypeSize) -> String {
        switch size {
        case .xSmall: return "xSmall"
        case .small: return "small"
        case .medium: return "medium"
        case .large: return "large"
        case .xLarge: return "xLarge"
        case .xxLarge: return "xxLarge"
        case .xxxLarge: return "xxxLarge"
        case .accessibility1: return "accessibility1"
        case .accessibility2: return "accessibility2"
        case .accessibility3: return "accessibility3"
        case .accessibility4: return "accessibility4"
        case .accessibility5: return "accessibility5"
        @unknown default: return "large"
        }
    }
}

/// Bridges DOM focus (`session.store.focusedNodeID`) bidirectionally with SwiftUI's
/// `@AccessibilityFocusState` from frame 1 without flipping view-tree structural identity.
@MainActor
private struct FyreVoiceOverFocusSyncModifier: ViewModifier {
    let session: FyreTabSession
    let isContentVisible: Bool

    @AccessibilityFocusState private var accessibilityFocusedNodeID: FyreNodeID?

    private var hasModalOverlay: Bool {
        session.navigation.activeSheet != nil
            || session.navigation.activeFullScreenCover != nil
            || session.activeDialog != nil
    }

    func body(content: Content) -> some View {
        content
            .environment(\.fyreAccessibilityFocus, $accessibilityFocusedNodeID)
            .onAppear {
                if !hasModalOverlay, accessibilityFocusedNodeID != session.store.focusedNodeID {
                    accessibilityFocusedNodeID = session.store.focusedNodeID
                }
            }
            .onChange(of: session.store.focusedNodeID) { _, newFocus in
                guard !hasModalOverlay else { return }
                if accessibilityFocusedNodeID != newFocus {
                    accessibilityFocusedNodeID = newFocus
                }
            }
            .onChange(of: accessibilityFocusedNodeID) { _, newA11yFocus in
                guard isContentVisible, !hasModalOverlay else { return }
                if newA11yFocus != session.pendingFocusNodeID && newA11yFocus != session.store.focusedNodeID {
                    session.setFocus(newA11yFocus)
                }
            }
            .onChange(of: hasModalOverlay) { _, modalActive in
                if modalActive {
                    if accessibilityFocusedNodeID != nil {
                        accessibilityFocusedNodeID = nil
                    }
                } else if accessibilityFocusedNodeID != session.store.focusedNodeID {
                    accessibilityFocusedNodeID = session.store.focusedNodeID
                }
            }
    }
}

/// Conditionally attaches `.onOpenURL` deep-link routing only when a
/// ``FyreDeepLinkConfiguration`` is supplied to ``FyreView``.
@MainActor
private struct FyreOptionalDeepLinkModifier: ViewModifier {
    let configuration: FyreDeepLinkConfiguration?
    let activeSession: FyreTabSession?
    let onDeferredURL: @MainActor (URL) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if let configuration {
            content.fyreHandleDeepLinks(configuration: configuration) { resolvedURL in
                if let activeSession {
                    activeSession.navigate(to: resolvedURL)
                } else {
                    onDeferredURL(resolvedURL)
                }
            }
        } else {
            content
        }
    }
}

/// Isolates cold-start lifecycle template observation (`engine.lifecycleTemplates.revision`)
/// and startup fallback UI while `FyreView` has not yet opened a ``FyreTabSession``.
@MainActor
private struct FyreStartupLifecycleContentView: View {
    let engine: FyreEngine
    let initialURL: URL?
    let startupError: String?
    let showLoadingIndicator: Bool
    let isOpening: Bool
    let reachability: FyreReachabilityMonitor?
    let autoReloadOnReconnect: Bool
    let onRetry: @MainActor () -> Void

    private var startupOrigin: String? {
        FyreLifecycleTemplateStore.originKey(for: initialURL)
    }

    private func resolveStartupTemplate() -> FyreLifecycleTemplate? {
        let _ = engine.lifecycleTemplates.revision
        let origin = startupOrigin
        if startupError != nil {
            let kind: FyreLifecycleTemplateKind = (reachability?.isConnected == false)
                ? .disconnected
                : .error
            return engine.lifecycleTemplates.template(for: kind, origin: origin)
        }
        if isOpening {
            return engine.lifecycleTemplates.template(for: .connecting, origin: origin)
                ?? engine.lifecycleTemplates.template(for: .launch, origin: origin)
        }
        return engine.lifecycleTemplates.template(for: .launch, origin: origin)
    }

    @ViewBuilder
    private var startupFallbackView: some View {
        if let startupError {
            SwiftUI.ContentUnavailableView {
                SwiftUI.Label("Unable to Load Page", systemImage: "exclamationmark.triangle")
            } description: {
                SwiftUI.Text(startupError)
            } actions: {
                SwiftUI.Button("Retry") {
                    onRetry()
                }
                .accessibilityIdentifier("fyre.startup.retry")
                .disabled(isOpening)
                .background {
                    SwiftUI.GeometryReader { proxy in
                        SwiftUI.Color.clear.preference(
                            key: FyreStartupRetryFramePreferenceKey.self,
                            value: proxy.frame(in: .global)
                        )
                    }
                }
            }
        } else if showLoadingIndicator {
            SwiftUI.ProgressView()
        } else {
            SwiftUI.Color.clear
        }
    }

    var body: some View {
        let startupTemplate = resolveStartupTemplate()
        let suppressOfflinePill = startupTemplate?.kind == .disconnected

        SwiftUI.Group {
            if let startupTemplate {
                FyreLifecycleTemplateView(
                    template: startupTemplate,
                    engine: engine,
                    session: nil,
                    hasRenderedBody: false,
                    context: FyreLifecycleRenderContext(
                        errorMessage: startupError,
                        statusCode: nil,
                        url: initialURL
                    ),
                    onAction: { action in
                        switch action {
                        case .retry, .reload:
                            onRetry()
                        case .back:
                            break
                        }
                    }
                )
            } else {
                startupFallbackView
            }
        }
        .overlay(alignment: .top) {
            if let reachability {
                FyreStartupOfflineBannerView(
                    engine: engine,
                    reachability: reachability,
                    hasStartupError: startupError != nil,
                    autoReloadOnReconnect: autoReloadOnReconnect,
                    suppressBanner: suppressOfflinePill,
                    onRetry: onRetry
                )
            }
        }
    }
}

/// Renders the live document root (or empty-root lifecycle / navigation error view) without
/// forcing `FyreView.body` to re-evaluate when the DOM root, lifecycle templates, or
/// connection/navigation errors update.
@MainActor
private struct FyreRootDocumentView: View {
    let session: FyreTabSession
    let reachability: FyreReachabilityMonitor?
    let autoReloadOnReconnect: Bool

    private var lifecycleContext: FyreLifecycleRenderContext {
        let errorMessage: String?
        if let failureMessage = session.lastNavigationFailure?.message {
            errorMessage = failureMessage
        } else if let navError = session.lastNavigationError {
            errorMessage = navError
        } else if case let .disconnected(reason) = session.connectionState {
            errorMessage = reason
        } else {
            errorMessage = nil
        }
        return FyreLifecycleRenderContext(
            errorMessage: errorMessage,
            statusCode: session.lastNavigationFailure?.statusCode,
            url: session.lastNavigationFailure?.url ?? session.lastFailedNavigationURL
        )
    }

    private func handleLifecycleAction(_ action: FyreLifecycleLocalAction) {
        switch action {
        case .retry:
            FyreReconnectPolicy.retry(session)
        case .reload:
            session.reload()
        case .back:
            if session.hasRenderedBody,
               session.lastNavigationFailure != nil
                || session.lastNavigationError != nil
                || session.connectionState != .connected
            {
                session.clearNavigationError()
            } else {
                session.goBack()
            }
        }
    }

    private func resolveActiveBodyLifecycleTemplate() -> FyreLifecycleTemplate? {
        let _ = session.engine.lifecycleTemplates.revision
        guard let lifecycleKind = session.connectionState.lifecycleTemplateKind else {
            return nil
        }
        return session.engine.lifecycleTemplates.template(
            for: lifecycleKind,
            origin: session.activeOrigin
        )
    }

    private func resolveColdStartLifecycleTemplate() -> FyreLifecycleTemplate? {
        let _ = session.engine.lifecycleTemplates.revision
        let kind = session.connectionState.lifecycleTemplateKind ?? .connecting
        if kind == .connecting {
            return session.engine.lifecycleTemplates.template(
                for: .connecting,
                origin: session.activeOrigin
            ) ?? session.engine.lifecycleTemplates.template(
                for: .launch,
                origin: session.activeOrigin
            )
        }
        return session.engine.lifecycleTemplates.template(
            for: kind,
            origin: session.activeOrigin
        )
    }

    @ViewBuilder
    private var documentBody: some View {
        if session.hasRenderedBody, let root = session.store.root {
            NodeView(node: root)
        } else if let template = resolveColdStartLifecycleTemplate() {
            FyreLifecycleTemplateView(
                template: template,
                engine: session.engine,
                session: session,
                hasRenderedBody: false,
                context: lifecycleContext,
                onAction: handleLifecycleAction
            )
        } else if let error = session.lastNavigationError {
            SwiftUI.ContentUnavailableView {
                SwiftUI.Label("Unable to Load Page", systemImage: "wifi.exclamationmark")
            } description: {
                SwiftUI.Text(error)
            } actions: {
                SwiftUI.Button("Retry") {
                    FyreReconnectPolicy.retry(session)
                }
                if !session.navigation.path.isEmpty {
                    SwiftUI.Button("Go Back") {
                        session.goBack()
                    }
                }
            }
        } else if session.connectionState == .connecting {
            SwiftUI.ProgressView()
        } else {
            SwiftUI.Color.clear
        }
    }

    var body: some View {
        let activeBodyTemplate = session.hasRenderedBody ? resolveActiveBodyLifecycleTemplate() : nil

        documentBody
            .overlay {
                if let template = activeBodyTemplate, template.presentation == .replace {
                    FyreLifecycleTemplateView(
                        template: template,
                        engine: session.engine,
                        session: session,
                        hasRenderedBody: true,
                        context: lifecycleContext,
                        onAction: handleLifecycleAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                    .contentShape(SwiftUI.Rectangle())
                }
            }
            .overlay(alignment: .top) {
                SwiftUI.VStack(spacing: 0) {
                    if let reachability {
                        FyreOfflineBannerView(
                            session: session,
                            reachability: reachability,
                            autoReloadOnReconnect: autoReloadOnReconnect
                        )
                    }
                    if session.hasRenderedBody {
                        if let template = activeBodyTemplate, template.presentation != .replace {
                            FyreLifecycleTemplateView(
                                template: template,
                                engine: session.engine,
                                session: session,
                                hasRenderedBody: true,
                                context: lifecycleContext,
                                onAction: handleLifecycleAction
                            )
                        } else if activeBodyTemplate == nil {
                            FyreNavigationErrorOverlay(session: session)
                        }
                    }
                }
            }
    }
}

/// Non-blocking inline navigation error banner that isolates `lastNavigationError` observation.
@MainActor
private struct FyreNavigationErrorOverlay: View {
    let session: FyreTabSession

    var body: some View {
        if let error = session.lastNavigationError {
            SwiftUI.HStack(spacing: 10) {
                SwiftUI.Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                SwiftUI.Text(error)
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                SwiftUI.Spacer(minLength: 8)
                SwiftUI.Button("Retry") {
                    if let failedURL = session.lastFailedNavigationURL {
                        session.navigate(to: failedURL)
                    } else {
                        session.reload()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                SwiftUI.Button {
                    session.clearNavigationError()
                } label: {
                    SwiftUI.Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss navigation error")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: SwiftUI.RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(radius: 4)
            .padding(.top, 10)
            .padding(.horizontal, 14)
        }
    }
}

/// Presents native alert/confirm/prompt dialogs for `session.activeDialog` in an isolated
/// modifier scope so dialog changes do not invalidate `FyreView.body`.
///
/// Keying every response and dismissal by `request.id` guarantees that a late SwiftUI
/// alert dismissal callback for a previous dialog can never dismiss a newly promoted dialog.
@MainActor
struct FyreDialogPresenter: ViewModifier {
    let session: FyreTabSession
    let isActiveHost: Bool

    @State private var promptInputText: String = ""
    @State private var presentedDialogID: UInt64?

    init(session: FyreTabSession, isActiveHost: Bool = true) {
        self.session = session
        self.isActiveHost = isActiveHost
    }

    private var presentedDialog: FyreDialogRequest? {
        isActiveHost ? session.activeDialog : nil
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: presentedDialog, initial: true) { _, newDialog in
                presentedDialogID = newDialog?.id
                if case .prompt(_, let defaultText) = newDialog?.kind {
                    promptInputText = defaultText
                } else {
                    promptInputText = ""
                }
            }
            .alert(
                dialogTitle(for: presentedDialog),
                isPresented: dialogPresentedBinding,
                presenting: presentedDialog
            ) { request in
                dialogActions(for: request)
            } message: { request in
                SwiftUI.Text(dialogMessage(for: request))
            }
    }

    private var dialogPresentedBinding: Binding<Bool> {
        let boundRequestID = presentedDialog?.id ?? presentedDialogID
        return Binding(
            get: { presentedDialog != nil },
            set: { isPresented in
                if !isPresented, let requestID = boundRequestID {
                    session.respondToDialog(requestID: requestID, response: .dismissed)
                }
            }
        )
    }

    private func dialogTitle(for request: FyreDialogRequest?) -> String {
        guard let request else { return "" }
        switch request.kind {
        case .alert:
            return "Alert"
        case .confirm:
            return "Confirm"
        case .prompt:
            return "Prompt"
        }
    }

    private func dialogMessage(for request: FyreDialogRequest) -> String {
        switch request.kind {
        case .alert(let message),
             .confirm(let message),
             .prompt(let message, _):
            return message
        }
    }

    @ViewBuilder
    private func dialogActions(for request: FyreDialogRequest) -> some View {
        switch request.kind {
        case .alert:
            SwiftUI.Button("OK") {
                session.respondToDialog(requestID: request.id, response: .accepted(text: nil))
            }

        case .confirm:
            SwiftUI.Button("Cancel", role: .cancel) {
                session.respondToDialog(requestID: request.id, response: .dismissed)
            }
            SwiftUI.Button("OK") {
                session.respondToDialog(requestID: request.id, response: .accepted(text: nil))
            }

        case .prompt:
            SwiftUI.TextField("", text: $promptInputText)
            SwiftUI.Button("Cancel", role: .cancel) {
                session.respondToDialog(requestID: request.id, response: .dismissed)
            }
            SwiftUI.Button("OK") {
                session.respondToDialog(requestID: request.id, response: .accepted(text: promptInputText))
            }
        }
    }
}

#if DEBUG
/// Renders a non-hit-testing Chrome DevTools-style bounding box and dimension callout
/// for `session.highlightedNodeID` using the live `GeometrySnapshot`.
@MainActor
private struct FyreNodeHighlightOverlay: View {
    let session: FyreTabSession

    var body: some View {
        // Observe revision so geometry changes while highlighted redraw the box immediately.
        let _ = session.geometryRevision
        if let nodeID = session.highlightedNodeID,
           let frame = session.geometry.layoutBox(for: nodeID),
           frame.width > 0 || frame.height > 0
        {
            let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            let labelText = resolvedLabel(for: nodeID, rect: rect)
            let viewport = session.geometry.viewport()
            let calloutY = rect.minY >= 28 ? rect.minY - 14 : rect.maxY + 14
            let calloutX = clampedCalloutX(for: rect, viewportWidth: viewport.width)

            SwiftUI.ZStack(alignment: .topLeading) {
                SwiftUI.Rectangle()
                    .fill(SwiftUI.Color.blue.opacity(0.20))
                    .overlay(
                        SwiftUI.Rectangle()
                            .strokeBorder(
                                SwiftUI.Color.blue.opacity(0.90),
                                style: StrokeStyle(lineWidth: 1.5, dash: [4, 2])
                            )
                    )
                    .frame(width: max(2, rect.width), height: max(2, rect.height))
                    .offset(x: rect.minX, y: rect.minY)

                SwiftUI.Text(labelText)
                    .font(.caption2.monospaced().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(SwiftUI.Color.blue.opacity(0.92), in: SwiftUI.RoundedRectangle(cornerRadius: 4))
                    .position(x: calloutX, y: max(12, calloutY))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func resolvedLabel(for nodeID: FyreNodeID, rect: CGRect) -> String {
        let dims = "\(Int(rect.width.rounded()))×\(Int(rect.height.rounded()))"
        if let custom = session.highlightLabel, !custom.isEmpty {
            return "\(custom) \(dims)"
        }
        if let node = session.store.node(for: nodeID) {
            return "\(FyreDiagnostics.describe(node)) \(dims)"
        }
        return "#\(nodeID) \(dims)"
    }

    private func clampedCalloutX(for rect: CGRect, viewportWidth: Double) -> CGFloat {
        let mid = rect.midX
        guard viewportWidth > 120 else { return max(60, mid) }
        return min(max(60, mid), CGFloat(viewportWidth) - 60)
    }
}

/// Isolated debug diagnostics pill and filterable detail drawer so diagnostic emissions
/// never re-evaluate `FyreView.body`. Compiled out completely in Release builds.
@MainActor
private struct FyreDiagnosticsOverlay: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case errors = "Errors"
        case markup = "VML"
        case navigation = "Nav"
        case runtime = "Console"

        var id: String { rawValue }

        func matches(_ diag: FyreDebugDiagnostic) -> Bool {
            switch self {
            case .all:
                return true
            case .errors:
                return diag.severity == .error
            case .markup:
                return ["view", "tag", "modifier", "attribute"].contains(diag.category)
            case .navigation:
                return ["navigation", "presentation"].contains(diag.category)
            case .runtime:
                return ["console", "network", "bridge", "commit", "event", "media"].contains(diag.category)
            }
        }
    }

    let session: FyreTabSession

    @State private var showDiagnosticsDrawer: Bool = false
    @State private var selectedFilter: Filter = .all
    @State private var dismissedSessionRevision: UInt64?
    @State private var dismissedConsoleRevision: UInt64?

    private var combinedDiagnostics: [FyreDebugDiagnostic] {
        let sessionDiags = session.debugDiagnostics
        let consoleDiags = session.engine.consoleDiagnostics
        if consoleDiags.isEmpty {
            return sessionDiags
        }
        if sessionDiags.isEmpty {
            return consoleDiags
        }
        return (sessionDiags + consoleDiags).sorted { $0.timestamp < $1.timestamp }
    }

    private var filteredDiagnostics: [FyreDebugDiagnostic] {
        combinedDiagnostics.filter { selectedFilter.matches($0) }
    }

    private var isDismissedForCurrentRevision: Bool {
        dismissedSessionRevision == session.diagnosticsRevision
            && dismissedConsoleRevision == session.engine.consoleDiagnosticsRevision
    }

    var body: some View {
        let items = combinedDiagnostics
        if !items.isEmpty, !isDismissedForCurrentRevision {
            diagnosticPill(items: items)
                .padding(.bottom, 12)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func diagnosticPill(items: [FyreDebugDiagnostic]) -> some View {
        let latest = items.last
        let errorCount = items.reduce(into: 0) { count, item in
            if item.severity == .error { count += 1 }
        }
        let warningCount = items.count - errorCount
        let hasError = errorCount > 0

        SwiftUI.HStack(spacing: 8) {
            SwiftUI.Button {
                showDiagnosticsDrawer.toggle()
            } label: {
                SwiftUI.HStack(spacing: 8) {
                    SwiftUI.Image(
                        systemName: hasError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(hasError ? .red : .yellow)
                    SwiftUI.Text(
                        latest.map { "[\($0.code ?? $0.category)] \($0.message)" }
                            ?? "\(items.count) diagnostics"
                    )
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                    SwiftUI.HStack(spacing: 4) {
                        if errorCount > 0 {
                            SwiftUI.Text("\(errorCount)E")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.red)
                        }
                        if warningCount > 0 {
                            SwiftUI.Text("\(warningCount)W")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            #if os(tvOS) || os(watchOS)
            .sheet(isPresented: $showDiagnosticsDrawer) {
                diagnosticListDrawer(items: items)
            }
            #else
            .popover(isPresented: $showDiagnosticsDrawer) {
                diagnosticListDrawer(items: items)
            }
            #endif

            SwiftUI.Button {
                showDiagnosticsDrawer = false
                dismissedSessionRevision = session.diagnosticsRevision
                dismissedConsoleRevision = session.engine.consoleDiagnosticsRevision
            } label: {
                SwiftUI.Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss diagnostics")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: SwiftUI.Capsule())
        .shadow(radius: 4)
    }

    @ViewBuilder
    private func diagnosticListDrawer(items: [FyreDebugDiagnostic]) -> some View {
        let filtered = filteredDiagnostics
        SwiftUI.VStack(alignment: .leading, spacing: 0) {
            SwiftUI.HStack {
                SwiftUI.Text("Fyre Diagnostics (\(items.count))")
                    .font(.headline)
                SwiftUI.Spacer()
                SwiftUI.Button("Clear") {
                    showDiagnosticsDrawer = false
                    dismissedSessionRevision = nil
                    dismissedConsoleRevision = nil
                    session.clearDiagnostics()
                    session.engine.clearConsoleDiagnostics()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)

            if let devTools = session.engine.activeDevToolsInfo {
                devToolsStatusRow(devTools)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            SwiftUI.ScrollView(.horizontal, showsIndicators: false) {
                SwiftUI.HStack(spacing: 6) {
                    ForEach(Filter.allCases) { filter in
                        let isSelected = selectedFilter == filter
                        SwiftUI.Button(filter.rawValue) {
                            selectedFilter = filter
                        }
                        .font(.caption2.weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isSelected ? SwiftUI.Color.accentColor.opacity(0.22) : SwiftUI.Color.secondary.opacity(0.12),
                            in: SwiftUI.Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            SwiftUI.Divider()

            SwiftUI.ScrollView {
                if filtered.isEmpty {
                    SwiftUI.Text("No diagnostics in '\(selectedFilter.rawValue)'.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(20)
                } else {
                    SwiftUI.VStack(alignment: .leading, spacing: 10) {
                        ForEach(filtered.reversed()) { diag in
                            SwiftUI.VStack(alignment: .leading, spacing: 4) {
                                SwiftUI.HStack(spacing: 6) {
                                    SwiftUI.Image(
                                        systemName: diag.severity == .error
                                            ? "xmark.octagon.fill"
                                            : "exclamationmark.triangle.fill"
                                    )
                                    .foregroundStyle(diag.severity == .error ? .red : .orange)
                                    SwiftUI.Text(diag.code ?? diag.category.uppercased())
                                        .font(.caption.monospaced().bold())
                                    SwiftUI.Text(diag.category)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                SwiftUI.Text(diag.message)
                                    .font(.caption)
                                    #if os(iOS) || os(macOS) || os(visionOS)
                                    .textSelection(.enabled)
                                    #endif
                                if let hint = diag.hint, !hint.isEmpty {
                                    SwiftUI.Text("Hint: \(hint)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        #if os(iOS) || os(macOS) || os(visionOS)
                                        .textSelection(.enabled)
                                        #endif
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(.quinary, in: SwiftUI.RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(12)
                }
            }
        }
        #if !os(watchOS)
        .frame(minWidth: 400, maxWidth: 500, minHeight: 240, maxHeight: 420)
        #endif
    }

    @ViewBuilder
    private func devToolsStatusRow(_ info: FyreDevToolsInfo) -> some View {
        SwiftUI.HStack(spacing: 6) {
            SwiftUI.Circle()
                .fill(SwiftUI.Color.green)
                .frame(width: 7, height: 7)
            SwiftUI.Text(
                info.inspectorURL?.absoluteString ?? "DevTools port \(info.port)"
            )
            .font(.caption2.monospaced())
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(.secondary)
            #if os(iOS) || os(macOS) || os(visionOS)
            .textSelection(.enabled)
            #endif
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quinary, in: SwiftUI.RoundedRectangle(cornerRadius: 6))
    }
}
#endif

/// Hosts coordinator-driven modal sheets and full-screen covers at the `FyreView`
/// level whenever no pushed `NavigationStack` destination is mounted — supporting
/// root screens, pages without a `<NavigationStack>`, and full-screen covers
/// stacked cleanly on top of an active sheet across all Apple platforms.
@MainActor
private struct FyreSessionModalHost<Content: View>: View {
    let session: FyreTabSession
    @Bindable var navigation: NavigationCoordinator
    let namespace: Namespace.ID
    let content: Content

    init(
        session: FyreTabSession,
        navigation: NavigationCoordinator,
        namespace: Namespace.ID,
        @ViewBuilder content: () -> Content
    ) {
        self.session = session
        self.navigation = navigation
        self.namespace = namespace
        self.content = content()
    }

    /// Presents modals at the `FyreView` host whenever no `NavigationDestinationContentView`
    /// is mounted to own them (including root screens AND non-`NavigationStack` multi-page flows).
    private var shouldPresentAtRoot: Bool {
        !session.hasMountedDestination
    }

    private var rootSheetBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: { shouldPresentAtRoot ? navigation.activeSheet : nil },
            set: { newValue in
                if shouldPresentAtRoot {
                    navigation.activeSheet = newValue
                }
            }
        )
    }

    /// Presents a cover directly on root content only when no sheet is active.
    private var directCoverBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: {
                (shouldPresentAtRoot && navigation.activeSheet == nil)
                    ? navigation.activeFullScreenCover
                    : nil
            },
            set: { newValue in
                if shouldPresentAtRoot && navigation.activeSheet == nil {
                    navigation.activeFullScreenCover = newValue
                }
            }
        )
    }

    /// Presents a cover nested INSIDE the active sheet so presenting a cover over
    /// a sheet never collides on UIKit or AppKit.
    private var nestedCoverBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: {
                (shouldPresentAtRoot && navigation.activeSheet != nil)
                    ? navigation.activeFullScreenCover
                    : nil
            },
            set: { newValue in
                if shouldPresentAtRoot && navigation.activeSheet != nil {
                    navigation.activeFullScreenCover = newValue
                }
            }
        )
    }

    var body: some View {
        // Read observable properties synchronously so SwiftUI tracks changes across macOS/iOS.
        let _ = session.hasMountedDestination
        let _ = navigation.activeSheet
        let _ = navigation.activeFullScreenCover

        #if os(macOS)
        content
            .sheet(item: rootSheetBinding) { entry in
                FyreNavigationModalContentView(
                    entry: entry,
                    isTop: navigation.activeFullScreenCover == nil
                )
                .fyreSessionEnvironment(session, namespace: namespace)
                .environment(\.fyreZOrder, 1_800_000_000)
                .modifier(
                    FyreDialogPresenter(
                        session: session,
                        isActiveHost: navigation.activeFullScreenCover == nil
                    )
                )
                .sheet(item: nestedCoverBinding) { coverEntry in
                    FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                        .fyreSessionEnvironment(session, namespace: namespace)
                        .environment(\.fyreZOrder, 1_950_000_000)
                        .modifier(FyreDialogPresenter(session: session, isActiveHost: true))
                }
            }
            .background(
                SwiftUI.Color.clear
                    .sheet(item: directCoverBinding) { entry in
                        FyreNavigationModalContentView(entry: entry, isTop: true)
                            .fyreSessionEnvironment(session, namespace: namespace)
                            .environment(\.fyreZOrder, 1_800_000_000)
                            .modifier(FyreDialogPresenter(session: session, isActiveHost: true))
                    }
            )
        #else
        content
            .sheet(item: rootSheetBinding) { entry in
                FyreNavigationModalContentView(
                    entry: entry,
                    isTop: navigation.activeFullScreenCover == nil
                )
                .fyreSessionEnvironment(session, namespace: namespace)
                .environment(\.fyreZOrder, 1_800_000_000)
                .modifier(
                    FyreDialogPresenter(
                        session: session,
                        isActiveHost: navigation.activeFullScreenCover == nil
                    )
                )
                .fullScreenCover(item: nestedCoverBinding) { coverEntry in
                    FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                        .fyreSessionEnvironment(session, namespace: namespace)
                        .environment(\.fyreZOrder, 1_950_000_000)
                        .modifier(FyreDialogPresenter(session: session, isActiveHost: true))
                }
            }
            .fullScreenCover(item: directCoverBinding) { entry in
                FyreNavigationModalContentView(entry: entry, isTop: true)
                    .fyreSessionEnvironment(session, namespace: namespace)
                    .environment(\.fyreZOrder, 1_800_000_000)
                    .modifier(FyreDialogPresenter(session: session, isActiveHost: true))
            }
        #endif
    }
}
