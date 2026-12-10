import Foundation
import Observation
import os
import SwiftUI
import Synchronization
import FyreBridge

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
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "FyreView")

    private struct OpenTaskID: Hashable {
        let url: URL?
        let retryNonce: UInt64
    }

    private let engine: FyreEngine
    private let initialURL: URL?
    private let externalSession: FyreTabSession?

    @State private var ownedSessionBox = OwnedSessionBox()
    @State private var startupError: String?
    @State private var openGeneration: UInt64 = 0
    @State private var activeOpenGeneration: UInt64?
    @State private var retryNonce: UInt64 = 0
    @State private var lastAppliedInitialURL: URL?
    @State private var hasAppliedInitialURL: Bool = false
    @State private var lastViewportSize: CGSize = .zero
    @State private var isContentVisible: Bool = false

    @Namespace private var fyreNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale

    /// Creates a `FyreView` that opens and manages its own ``FyreTabSession`` on `engine`.
    public init(url: URL?, engine: FyreEngine) {
        self.engine = engine
        self.initialURL = url
        self.externalSession = nil
    }

    /// Creates a `FyreView` bound to an existing, caller-managed ``FyreTabSession``.
    public init(session: FyreTabSession) {
        self.engine = session.engine
        self.initialURL = nil
        self.externalSession = session
    }

    private var activeSession: FyreTabSession? {
        externalSession ?? ownedSessionBox.session
    }

    public var body: some View {
        SwiftUI.Group {
            if let session = activeSession {
                sessionContent(for: session)
                    .id(session.id)
            } else if let startupError {
                SwiftUI.ContentUnavailableView {
                    SwiftUI.Label("Unable to Load Page", systemImage: "exclamationmark.triangle")
                } description: {
                    SwiftUI.Text(startupError)
                } actions: {
                    SwiftUI.Button("Retry") {
                        retryNonce &+= 1
                    }
                    .accessibilityIdentifier("fyre.startup.retry")
                    .disabled(activeOpenGeneration != nil)
                    .background {
                        SwiftUI.GeometryReader { proxy in
                            SwiftUI.Color.clear.preference(
                                key: FyreStartupRetryFramePreferenceKey.self,
                                value: proxy.frame(in: .global)
                            )
                        }
                    }
                }
            } else {
                SwiftUI.ProgressView()
            }
        }
        .task(id: OpenTaskID(url: initialURL, retryNonce: retryNonce)) {
            guard externalSession == nil else { return }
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
            FyreRootDocumentView(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            lastViewportSize = newSize
            updateViewport(for: session, size: newSize)
        }
        .onChange(of: displayScale) { _, _ in
            if lastViewportSize.width > 0 || lastViewportSize.height > 0 {
                updateViewport(for: session, size: lastViewportSize)
            }
        }
        .onAppear {
            isContentVisible = true
            syncPreferences()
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
        }
        .modifier(
            FyreDialogPresenter(
                session: session,
                isActiveHost: session.navigation.activeSheet == nil
                    && session.navigation.activeFullScreenCover == nil
            )
        )
        #if DEBUG
        .overlay(alignment: .bottom) {
            FyreDiagnosticsOverlay(session: session)
        }
        #endif
    }

    private func openOwnedTab(for url: URL?) async {
        openGeneration &+= 1
        let generation = openGeneration
        activeOpenGeneration = generation
        startupError = nil

        defer {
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
        } catch is CancellationError {
            return
        } catch {
            guard openGeneration == generation else { return }
            let description = error.localizedDescription
            Self.logger.error("Failed to open tab: \(description, privacy: .public)")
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
            refreshRateHz: 60
        )
        session.setViewport(metrics)
    }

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

/// Renders the live document root (or empty-root navigation error view) without
/// forcing `FyreView.body` to re-evaluate when the DOM root or navigation errors update.
@MainActor
private struct FyreRootDocumentView: View {
    let session: FyreTabSession

    var body: some View {
        if let root = session.store.root {
            NodeView(node: root)
                .overlay(alignment: .top) {
                    FyreNavigationErrorOverlay(session: session)
                }
        } else if let error = session.lastNavigationError {
            SwiftUI.ContentUnavailableView {
                SwiftUI.Label("Unable to Load Page", systemImage: "wifi.exclamationmark")
            } description: {
                SwiftUI.Text(error)
            } actions: {
                SwiftUI.Button("Retry") {
                    if let failedURL = session.lastFailedNavigationURL {
                        session.navigate(to: failedURL)
                    } else {
                        session.reload()
                    }
                }
                if !session.navigation.path.isEmpty {
                    SwiftUI.Button("Go Back") {
                        session.goBack()
                    }
                }
            }
        } else {
            SwiftUI.Color.clear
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
/// Isolated debug diagnostics pill and detail popover so diagnostic emissions
/// never re-evaluate `FyreView.body`.
@MainActor
private struct FyreDiagnosticsOverlay: View {
    let session: FyreTabSession
    @State private var showDiagnosticsPopover: Bool = false

    var body: some View {
        if !session.debugDiagnostics.isEmpty {
            diagnosticPill
                .padding(.bottom, 12)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var diagnosticPill: some View {
        let latest = session.debugDiagnostics.last
        let hasError = session.debugDiagnostics.contains { $0.severity == .error }
        SwiftUI.HStack(spacing: 8) {
            SwiftUI.Button {
                showDiagnosticsPopover.toggle()
            } label: {
                SwiftUI.HStack(spacing: 8) {
                    SwiftUI.Image(
                        systemName: hasError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(hasError ? .red : .yellow)
                    SwiftUI.Text(
                        latest.map { "[\($0.code ?? $0.category)] \($0.message)" }
                            ?? "\(session.debugDiagnostics.count) diagnostics"
                    )
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                    if session.debugDiagnostics.count > 1 {
                        SwiftUI.Text("(\(session.debugDiagnostics.count))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            #if os(tvOS) || os(watchOS)
            .sheet(isPresented: $showDiagnosticsPopover) {
                diagnosticListPopover
            }
            #else
            .popover(isPresented: $showDiagnosticsPopover) {
                diagnosticListPopover
            }
            #endif

            SwiftUI.Button {
                showDiagnosticsPopover = false
                session.clearDiagnostics()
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
    private var diagnosticListPopover: some View {
        SwiftUI.VStack(alignment: .leading, spacing: 0) {
            SwiftUI.HStack {
                SwiftUI.Text("Fyre Diagnostics (\(session.debugDiagnostics.count))")
                    .font(.headline)
                SwiftUI.Spacer()
                SwiftUI.Button("Clear") {
                    showDiagnosticsPopover = false
                    session.clearDiagnostics()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)

            SwiftUI.Divider()

            SwiftUI.ScrollView {
                SwiftUI.VStack(alignment: .leading, spacing: 10) {
                    ForEach(session.debugDiagnostics.reversed()) { diag in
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
        #if !os(watchOS)
        .frame(minWidth: 380, maxWidth: 480, minHeight: 220, maxHeight: 380)
        #endif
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
