import Foundation
import os
import SwiftUI
import FyreBridge

/// Embeds a live Fyre tab session inside a SwiftUI view hierarchy, synchronizing
/// viewport geometry, system appearance/accessibility preferences, scene visibility,
/// and native modal dialogs with the engine.
@MainActor
public struct FyreView: View {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "FyreView")

    private let engine: FyreEngine
    private let initialURL: URL?
    private let externalSession: FyreTabSession?

    @State private var ownedSession: FyreTabSession?
    @State private var startupError: String?
    @State private var promptInputText: String = ""
    #if DEBUG
    @State private var showDiagnosticsPopover: Bool = false
    #endif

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
        externalSession ?? ownedSession
    }

    public var body: some View {
        SwiftUI.Group {
            if let session = activeSession {
                sessionContent(for: session)
            } else if let startupError {
                SwiftUI.ContentUnavailableView {
                    SwiftUI.Label("Unable to Load Page", systemImage: "exclamationmark.triangle")
                } description: {
                    SwiftUI.Text(startupError)
                } actions: {
                    SwiftUI.Button("Retry") {
                        Task {
                            await openOwnedTab()
                        }
                    }
                }
            } else {
                SwiftUI.ProgressView()
            }
        }
        .task {
            guard externalSession == nil, ownedSession == nil else { return }
            await openOwnedTab()
        }
        .onDisappear {
            guard externalSession == nil, let sessionToClose = ownedSession else { return }
            ownedSession = nil
            Task {
                await engine.closeTab(sessionToClose)
            }
        }
    }

    @ViewBuilder
    private func sessionContent(for session: FyreTabSession) -> some View {
        FyreSessionModalHost(
            session: session,
            navigation: session.navigation,
            namespace: fyreNamespace
        ) {
            rootDocumentView(for: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                let metrics = FyreViewportMetrics(
                    width: Double(newFrame.size.width),
                    height: Double(newFrame.size.height),
                    scaleFactor: Double(displayScale),
                    refreshRateHz: 60
                )
                session.geometry.updateViewport(metrics)
                session.setViewport(metrics)
            }
            .onAppear {
                syncPreferences()
                session.noteFyreViewMounted(true)
                session.setVisibility(scenePhase == .active)
            }
            .onDisappear {
                session.noteFyreViewMounted(false)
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
                session.setVisibility(newPhase == .active)
            }
            .onChange(of: session.activeDialog) { _, newDialog in
                if case .prompt(_, let defaultText) = newDialog?.kind {
                    promptInputText = defaultText
                } else {
                    promptInputText = ""
                }
            }
            .alert(
                dialogTitle(for: session.activeDialog),
                isPresented: dialogPresentedBinding(for: session),
                presenting: session.activeDialog
            ) { request in
                dialogActions(for: request, session: session)
            } message: { request in
                SwiftUI.Text(dialogMessage(for: request))
            }
            #if DEBUG
            .overlay(alignment: .bottom) {
                if !session.debugDiagnostics.isEmpty {
                    diagnosticPill(for: session)
                        .padding(.bottom, 12)
                        .padding(.horizontal, 16)
                }
            }
            #endif
    }

    private func openOwnedTab() async {
        do {
            let opened = try await engine.openTab(url: initialURL)
            ownedSession = opened
            startupError = nil
        } catch {
            let description = error.localizedDescription
            Self.logger.error("Failed to open tab: \(description, privacy: .public)")
            startupError = description
        }
    }

    @ViewBuilder
    private func rootDocumentView(for session: FyreTabSession) -> some View {
        if let root = session.store.root {
            NodeView(node: root)
                .overlay(alignment: .top) {
                    if let error = session.lastNavigationError {
                        navigationErrorBanner(error: error, session: session)
                            .padding(.top, 10)
                            .padding(.horizontal, 14)
                    }
                }
        } else if let error = session.lastNavigationError {
            SwiftUI.ContentUnavailableView {
                SwiftUI.Label("Unable to Load Page", systemImage: "wifi.exclamationmark")
            } description: {
                SwiftUI.Text(error)
            } actions: {
                SwiftUI.Button("Retry") {
                    session.reload()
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

    @ViewBuilder
    private func navigationErrorBanner(error: String, session: FyreTabSession) -> some View {
        SwiftUI.HStack(spacing: 10) {
            SwiftUI.Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            SwiftUI.Text(error)
                .font(.caption)
                .lineLimit(2)
                .foregroundStyle(.primary)
            SwiftUI.Spacer(minLength: 8)
            SwiftUI.Button("Retry") {
                session.reload()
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

    // MARK: - Native Dialog Presentation

    private func dialogPresentedBinding(for session: FyreTabSession) -> Binding<Bool> {
        Binding(
            get: { session.activeDialog != nil },
            set: { isPresented in
                if !isPresented, session.activeDialog != nil {
                    session.respondToDialog(.dismissed)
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
    private func dialogActions(
        for request: FyreDialogRequest,
        session: FyreTabSession
    ) -> some View {
        switch request.kind {
        case .alert:
            SwiftUI.Button("OK") {
                session.respondToDialog(.accepted(text: nil))
            }

        case .confirm:
            SwiftUI.Button("Cancel", role: .cancel) {
                session.respondToDialog(.dismissed)
            }
            SwiftUI.Button("OK") {
                session.respondToDialog(.accepted(text: nil))
            }

        case .prompt:
            SwiftUI.TextField("", text: $promptInputText)
            SwiftUI.Button("Cancel", role: .cancel) {
                session.respondToDialog(.dismissed)
            }
            SwiftUI.Button("OK") {
                session.respondToDialog(.accepted(text: promptInputText))
            }
        }
    }

    // MARK: - Debug Diagnostics Pill

    #if DEBUG
    @ViewBuilder
    private func diagnosticPill(for session: FyreTabSession) -> some View {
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
                diagnosticListPopover(for: session)
            }
            #else
            .popover(isPresented: $showDiagnosticsPopover) {
                diagnosticListPopover(for: session)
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
    private func diagnosticListPopover(for session: FyreTabSession) -> some View {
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
    #endif
}

/// Hosts coordinator-driven modal sheets and full-screen covers at the `FyreView`
/// level (outside any inner `NavigationStack`) so modal presentation works
/// identically from root, pushed `NavigationStack` destinations, and pages without
/// a `<NavigationStack>` across macOS and iOS.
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

    private var rootSheetBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: { navigation.path.isEmpty ? navigation.activeSheet : nil },
            set: { newValue in
                if navigation.path.isEmpty {
                    navigation.activeSheet = newValue
                }
            }
        )
    }

    private var rootCoverBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: { navigation.path.isEmpty ? navigation.activeFullScreenCover : nil },
            set: { newValue in
                if navigation.path.isEmpty {
                    navigation.activeFullScreenCover = newValue
                }
            }
        )
    }

    var body: some View {
        // Read observable properties synchronously so SwiftUI tracks changes across macOS/iOS.
        let _ = navigation.path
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
            }
            .background(
                SwiftUI.Color.clear
                    .sheet(item: rootCoverBinding) { entry in
                        FyreNavigationModalContentView(entry: entry, isTop: true)
                            .fyreSessionEnvironment(session, namespace: namespace)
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
            }
            .fullScreenCover(item: rootCoverBinding) { entry in
                FyreNavigationModalContentView(entry: entry, isTop: true)
                    .fyreSessionEnvironment(session, namespace: namespace)
            }
        #endif
    }
}
