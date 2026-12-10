import Foundation
import Observation
import os
import SwiftUI
#if os(macOS)
import AppKit
#endif
import FyreBridge
import FyreSwiftUI

#if os(macOS)
private final class FyrePreviewAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }
}
#endif

/// Local macOS/iOS preview application exercising `FyreEngine`, `FyreView`, and `LocalVMLMockHost`
/// across Counter, Form Controls, Navigation & Sheets, and Live Burst Benchmark scenarios.
@main
struct FyrePreviewApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(FyrePreviewAppDelegate.self) private var appDelegate
    #endif
    @State private var controller = PreviewController()

    var body: some Scene {
        WindowGroup("Fyre SwiftUI Preview") {
            PreviewRootView(controller: controller)
                .environment(controller.engine)
                .environment(controller.engine.modifierParser)
                .environment(\.fyreContext, FyreRenderContext(session: nil, engine: controller.engine))
                #if os(macOS)
                .frame(minWidth: 840, minHeight: 560)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1120, height: 760)
        #endif
    }
}

// MARK: - Shared Preview Controller

@Observable
@MainActor
final class PreviewController {
    private static let logger = Logger(subsystem: "dev.fyre.preview", category: "app")
    private static let maxCommitWaitYields = 500
    private static let maxBenchmarkSamples = 200

    let host: LocalVMLMockHost
    let engine: FyreEngine

    var selectedRoute: PreviewRoute = .counter
    var sessionsByRoute: [PreviewRoute: FyreTabSession] = [:]
    var startupError: String?

    /// Latest measured commit-to-apply latency in milliseconds across all tabs.
    var latestCommitLatencyMs: Double?

    /// Recorded 200-op benchmark burst latencies in milliseconds.
    var benchmarkSamplesMs: [Double] = []
    var benchmarkBurstCount: Int = 0
    var isRunningBenchmark: Bool = false

    @ObservationIgnored
    private let signposter = OSSignposter(subsystem: "dev.fyre.preview", category: "benchmark")

    @ObservationIgnored
    private var counterValue: Int = 0

    @ObservationIgnored
    private var counterInteractionCount: Int = 0

    @ObservationIgnored
    private var nextDialogID: UInt64 = 1

    @ObservationIgnored
    private var isStarting: Bool = false

    init() {
        let localHost = LocalVMLMockHost()
        VMLFixtures.registerAllRoutes(on: localHost)

        self.host = localHost
        self.engine = FyreEngine(host: localHost, registry: .standard())

        localHost.onInput { [weak self] _, tabID, event in
            Task { @MainActor [weak self] in
                await self?.handleInput(tabID: tabID, event: event)
            }
        }
    }

    var activeSession: FyreTabSession? {
        sessionsByRoute[selectedRoute]
    }

    var benchmarkP50Ms: Double? {
        VMLFixtures.percentile(0.50, in: benchmarkSamplesMs)
    }

    var benchmarkP95Ms: Double? {
        VMLFixtures.percentile(0.95, in: benchmarkSamplesMs)
    }

    // MARK: - Engine & Session Lifecycle

    func ensureStartedAndOpenAll() async {
        if !engine.isStarted && !isStarting {
            isStarting = true
            defer { isStarting = false }

            do {
                try await engine.start()
                startupError = nil
            } catch {
                let message = error.localizedDescription
                Self.logger.error("Failed to start FyreEngine: \(message, privacy: .public)")
                startupError = message
                return
            }
        }

        // Open active route first so frame 1 paints immediately, then pre-open
        // the remaining local VML preview tabs and warm ModifierParser's cache
        // so sidebar switching is instant with zero loading spinner.
        await ensureSession(for: selectedRoute)
        for route in PreviewRoute.allCases where route != selectedRoute {
            await ensureSession(for: route)
        }
        prewarmModifierCache()
    }

    private func prewarmModifierCache() {
        for session in sessionsByRoute.values {
            if let root = session.store.root {
                prewarmStyles(in: root)
            }
        }
    }

    private func prewarmStyles(in node: FyreNode) {
        if let style = node.style, !style.isEmpty {
            _ = engine.modifierParser.parse(style)
        }
        for child in node.children {
            prewarmStyles(in: child)
        }
    }

    func ensureStartedAndOpen(_ route: PreviewRoute) async {
        if !engine.isStarted && !isStarting {
            isStarting = true
            defer { isStarting = false }

            do {
                try await engine.start()
                startupError = nil
            } catch {
                let message = error.localizedDescription
                Self.logger.error("Failed to start FyreEngine: \(message, privacy: .public)")
                startupError = message
                return
            }
        }

        await ensureSession(for: route)
    }

    func ensureSession(for route: PreviewRoute) async {
        if sessionsByRoute[route] != nil {
            return
        }

        let startNanos = DispatchTime.now().uptimeNanoseconds
        do {
            let session = try await engine.openTab(url: route.url)
            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- startNanos) / 1_000_000.0
            sessionsByRoute[route] = session
            latestCommitLatencyMs = elapsedMs
            startupError = nil
        } catch {
            let message = error.localizedDescription
            Self.logger.error("Failed to open tab for \(route.rawValue, privacy: .public): \(message, privacy: .public)")
            startupError = message
        }
    }

    func reloadActiveRoute() {
        guard let session = activeSession else { return }
        if selectedRoute == .counter {
            counterValue = 0
            counterInteractionCount = 0
        }
        session.reload()
    }

    func goBackActiveRoute() {
        activeSession?.goBack()
    }

    func shutdown() async {
        sessionsByRoute.removeAll()
        await engine.shutdown()
    }

    // MARK: - Interactive Host Input Routing

    private func handleInput(tabID: FyreTabID, event: FyreInputEvent) async {
        guard let session = engine.session(for: tabID),
              let root = host.currentRoot(for: tabID)
        else {
            return
        }

        switch event {
        case let .activate(nodeID):
            guard let element = VMLFixtures.findNode(withID: nodeID, in: root) else {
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
            guard let elementID = element.attributes["id"] else {
                return
            }
            await handleActivation(elementID: elementID, tabID: tabID, session: session, root: root)

        case let .editControl(nodeID, controlState):
            guard let element = VMLFixtures.findNode(withID: nodeID, in: root),
                  let elementID = element.attributes["id"]
            else {
                return
            }
            await handleControlEdit(
                elementID: elementID,
                controlState: controlState,
                tabID: tabID,
                session: session,
                root: root
            )

        case .key, .ime, .focus, .hover, .customEvent, .attributeMutation:
            break
        }
    }

    private func handleActivation(
        elementID: String,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        switch elementID {
        // Counter screen
        case "btn-counter-increment":
            counterValue += 1
            counterInteractionCount += 1
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-decrement":
            counterValue -= 1
            counterInteractionCount += 1
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-add-ten":
            counterValue += 10
            counterInteractionCount += 1
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-reset":
            counterValue = 0
            counterInteractionCount = 0
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        // Forms screen
        case "btn-forms-reset":
            await loadAndMeasureVML(
                VMLFixtures.formsVML,
                into: tabID,
                session: session,
                url: PreviewRoute.forms.url,
                presentationHint: .replace
            )

        // Navigation & Sheets screen
        case "btn-nav-detail-1":
            await loadAndMeasureVML(
                VMLFixtures.detail1VML,
                into: tabID,
                session: session,
                url: VMLFixtures.detail1URL,
                presentationHint: .push
            )

        case "btn-nav-detail-2":
            await loadAndMeasureVML(
                VMLFixtures.detail2VML,
                into: tabID,
                session: session,
                url: VMLFixtures.detail2URL,
                presentationHint: .push
            )

        case "btn-nav-sheet":
            await loadAndMeasureVML(
                VMLFixtures.navigationSheetVML,
                into: tabID,
                session: session,
                url: VMLFixtures.navigationSheetURL,
                presentationHint: .sheet
            )

        case "btn-nav-back", "btn-nav-dismiss-sheet":
            session.goBack()

        case "btn-nav-pop-root":
            await loadAndMeasureVML(
                VMLFixtures.navigationRootVML,
                into: tabID,
                session: session,
                url: PreviewRoute.navigation.url,
                presentationHint: .popToRoot
            )

        case "btn-dialog-alert":
            let requestID = allocateDialogID()
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .alert(message: "Hello from LocalVMLMockHost alert()!")
                )
            )
            await updateDialogStatus("alert() #\(requestID)", tabID: tabID, session: session, root: root)

        case "btn-dialog-confirm":
            let requestID = allocateDialogID()
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .confirm(message: "Confirm native dialog action from VML?")
                )
            )
            await updateDialogStatus("confirm() #\(requestID)", tabID: tabID, session: session, root: root)

        case "btn-dialog-prompt":
            let requestID = allocateDialogID()
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .prompt(
                        message: "Enter a custom tag for this preview tab:",
                        defaultText: "Fyre SwiftUI"
                    )
                )
            )
            await updateDialogStatus("prompt() #\(requestID)", tabID: tabID, session: session, root: root)

        // Benchmark screen
        case "btn-benchmark-burst":
            await runBenchmarkBursts(count: 1, tabID: tabID, session: session)

        case "btn-benchmark-series":
            await runBenchmarkBursts(count: 10, tabID: tabID, session: session)

        case "btn-benchmark-reset":
            await resetBenchmark(tabID: tabID, session: session)

        default:
            break
        }
    }

    private func handleControlEdit(
        elementID: String,
        controlState: FyreControlState,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []

        switch (elementID, controlState) {
        case ("form-textfield", .text(let value, _, _)):
            let display = value.isEmpty ? "(empty)" : value
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-textfield", text: display, in: root) {
                ops.append(op)
            }

        case ("form-securefield", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-securefield", text: display, in: root) {
                ops.append(op)
            }

        case ("form-texteditor", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-texteditor", text: display, in: root) {
                ops.append(op)
            }

        case ("form-toggle", .checked(let isOn)):
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-toggle", text: isOn ? "true" : "false", in: root) {
                ops.append(op)
            }

        case ("form-slider", .numeric(let value, _, _, _)):
            let formatted = String(format: "%.0f", value)
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-slider", text: formatted, in: root) {
                ops.append(op)
            }

        case ("form-stepper", .numeric(let value, _, _, _)):
            let intValue = Int(value.rounded())
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-stepper", text: "\(intValue)", in: root) {
                ops.append(op)
            }
            if let labelOp = VMLFixtures.textUpdateOp(
                elementID: "form-stepper-label",
                text: "Batch Size: \(intValue)",
                in: root
            ) {
                ops.append(labelOp)
            }

        case ("form-picker", .selection(let values)):
            let display = values.first ?? "(none)"
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-picker", text: display, in: root) {
                ops.append(op)
            }

        case ("form-datepicker", .date(let iso8601)):
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-datepicker", text: iso8601, in: root) {
                ops.append(op)
            }

        case ("form-colorpicker", .color(let cssValue)):
            if let op = VMLFixtures.textUpdateOp(elementID: "sync-colorpicker", text: cssValue, in: root) {
                ops.append(op)
            }

        default:
            return
        }

        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    // MARK: - Counter, Dialog, and Benchmark Mutations

    private func emitCounterUpdate(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []
        if let valueOp = VMLFixtures.textUpdateOp(
            elementID: "counter-value",
            text: "\(counterValue)",
            in: root
        ) {
            ops.append(valueOp)
        }
        let interactionWord = counterInteractionCount == 1 ? "interaction" : "interactions"
        let statusText = counterInteractionCount == 0
            ? "Ready - 0 interactions"
            : "Synced via RenderCommit - \(counterInteractionCount) \(interactionWord)"
        if let statusOp = VMLFixtures.textUpdateOp(
            elementID: "counter-status",
            text: statusText,
            in: root
        ) {
            ops.append(statusOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func updateDialogStatus(
        _ status: String,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        guard let op = VMLFixtures.textUpdateOp(elementID: "nav-dialog-status", text: status, in: root) else {
            return
        }
        _ = await emitAndMeasureOps([op], tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func allocateDialogID() -> UInt64 {
        let id = nextDialogID
        nextDialogID &+= 1
        return id
    }

    /// Triggers `count` sequential 200-op `RenderCommit` bursts timed with `OSSignposter`.
    func runBenchmarkBursts(count: Int, tabID: FyreTabID, session: FyreTabSession) async {
        guard !isRunningBenchmark else { return }
        isRunningBenchmark = true
        defer { isRunningBenchmark = false }

        for _ in 0..<count {
            guard !Task.isCancelled,
                  engine.session(for: tabID) === session,
                  let root = host.currentRoot(for: tabID)
            else {
                break
            }

            benchmarkBurstCount += 1
            let ops = VMLFixtures.buildBenchmarkBurstOps(burstIndex: benchmarkBurstCount, in: root)
            guard !ops.isEmpty else { break }

            if let latencyMs = await emitAndMeasureOps(
                ops,
                tabID: tabID,
                session: session,
                signpostBenchmark: true
            ) {
                benchmarkSamplesMs.append(latencyMs)
                if benchmarkSamplesMs.count > Self.maxBenchmarkSamples {
                    benchmarkSamplesMs.removeFirst(benchmarkSamplesMs.count - Self.maxBenchmarkSamples)
                }
            }
        }

        if let updatedRoot = host.currentRoot(for: tabID) {
            await syncBenchmarkHUDNodes(tabID: tabID, session: session, root: updatedRoot)
        }
    }

    private func resetBenchmark(tabID: FyreTabID, session: FyreTabSession) async {
        guard !isRunningBenchmark else { return }
        benchmarkSamplesMs.removeAll()
        benchmarkBurstCount = 0
        await loadAndMeasureVML(
            VMLFixtures.benchmarkVML,
            into: tabID,
            session: session,
            url: PreviewRoute.benchmark.url,
            presentationHint: .replace
        )
    }

    private func syncBenchmarkHUDNodes(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []
        let lastText = benchmarkSamplesMs.last.map { String(format: "%.2f ms", $0) } ?? "-- ms"
        let p50Text = benchmarkP50Ms.map { String(format: "%.2f ms", $0) } ?? "-- ms"
        let p95Text = benchmarkP95Ms.map { String(format: "%.2f ms", $0) } ?? "-- ms"

        if let op = VMLFixtures.textUpdateOp(elementID: "bench-hud-last", text: lastText, in: root) {
            ops.append(op)
        }
        if let op = VMLFixtures.textUpdateOp(elementID: "bench-hud-p50", text: p50Text, in: root) {
            ops.append(op)
        }
        if let op = VMLFixtures.textUpdateOp(elementID: "bench-hud-p95", text: p95Text, in: root) {
            ops.append(op)
        }
        if let op = VMLFixtures.textUpdateOp(elementID: "bench-hud-runs", text: "\(benchmarkBurstCount)", in: root) {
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

    private func loadAndMeasureVML(
        _ vml: String,
        into tabID: FyreTabID,
        session: FyreTabSession,
        url: URL,
        presentationHint: FyrePresentationHint?
    ) async {
        let startNanos = DispatchTime.now().uptimeNanoseconds
        guard let commit = host.loadVML(
            vml,
            into: tabID,
            url: url,
            presentationHint: presentationHint
        ) else {
            return
        }

        let applied = await waitUntilApplied(sequence: commit.sequence, in: session, tabID: tabID)
        if applied {
            let endNanos = DispatchTime.now().uptimeNanoseconds
            latestCommitLatencyMs = Double(endNanos &- startNanos) / 1_000_000.0
        }
    }

    private func waitUntilApplied(
        sequence targetSequence: UInt64,
        in session: FyreTabSession,
        tabID: FyreTabID
    ) async -> Bool {
        var yields = 0
        while session.store.lastSequence < targetSequence {
            if Task.isCancelled || engine.session(for: tabID) !== session || yields >= Self.maxCommitWaitYields {
                return false
            }
            yields += 1
            await Task.yield()
        }
        return true
    }
}

// MARK: - Root Shell View (macOS Sidebar + Native VML Inspector + iOS Tab Picker)

private struct PreviewRootView: View {
    @Bindable var controller: PreviewController
    @State private var showVMLInspector: Bool = false

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            sidebarContent
        } detail: {
            PreviewRouteDetailView(
                route: controller.selectedRoute,
                controller: controller,
                showVMLInspector: $showVMLInspector
            )
        }
        .inspector(isPresented: $showVMLInspector) {
            VMLSourceInspectorView(
                route: controller.selectedRoute,
                session: controller.sessionsByRoute[controller.selectedRoute]
            )
            .inspectorColumnWidth(min: 320, ideal: 400, max: 560)
        }
        .task {
            await controller.ensureStartedAndOpenAll()
        }
        .onChange(of: controller.selectedRoute) { _, newRoute in
            if controller.sessionsByRoute[newRoute] == nil {
                Task {
                    await controller.ensureStartedAndOpen(newRoute)
                }
            }
        }
        #else
        TabView(selection: $controller.selectedRoute) {
            Tab(PreviewRoute.counter.title, systemImage: PreviewRoute.counter.systemImage, value: PreviewRoute.counter) {
                PreviewRouteDetailView(route: .counter, controller: controller, showVMLInspector: $showVMLInspector)
            }
            Tab(PreviewRoute.forms.title, systemImage: PreviewRoute.forms.systemImage, value: PreviewRoute.forms) {
                PreviewRouteDetailView(route: .forms, controller: controller, showVMLInspector: $showVMLInspector)
            }
            Tab(PreviewRoute.navigation.title, systemImage: PreviewRoute.navigation.systemImage, value: PreviewRoute.navigation) {
                PreviewRouteDetailView(route: .navigation, controller: controller, showVMLInspector: $showVMLInspector)
            }
            Tab(PreviewRoute.benchmark.title, systemImage: PreviewRoute.benchmark.systemImage, value: PreviewRoute.benchmark) {
                PreviewRouteDetailView(route: .benchmark, controller: controller, showVMLInspector: $showVMLInspector)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $showVMLInspector) {
            VMLSourceInspectorView(
                route: controller.selectedRoute,
                session: controller.sessionsByRoute[controller.selectedRoute]
            )
        }
        .task {
            await controller.ensureStartedAndOpenAll()
        }
        .onChange(of: controller.selectedRoute) { _, newRoute in
            if controller.sessionsByRoute[newRoute] == nil {
                Task {
                    await controller.ensureStartedAndOpen(newRoute)
                }
            }
        }
        #endif
    }

    #if os(macOS)
    private var sidebarSelection: Binding<PreviewRoute?> {
        Binding(
            get: { controller.selectedRoute },
            set: { newRoute in
                if let newRoute {
                    controller.selectedRoute = newRoute
                }
            }
        )
    }

    private func iconTint(for route: PreviewRoute) -> Color {
        switch route {
        case .counter: return .blue
        case .forms: return .indigo
        case .navigation: return .teal
        case .benchmark: return .orange
        }
    }

    private var sidebarContent: some View {
        List(selection: sidebarSelection) {
            Section("VML Demos") {
                ForEach(PreviewRoute.allCases) { route in
                    Label {
                        Text(route.title)
                    } icon: {
                        Image(systemName: route.systemImage)
                            .foregroundStyle(iconTint(for: route))
                    }
                    .tag(route)
                }
            }

            Section("Runtime") {
                LabeledContent("Host") {
                    Text("LocalVMLMock")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Views") {
                    Text("\(controller.engine.registry.registeredViewCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Modifiers") {
                    Text("\(controller.engine.registry.registeredViewModifierNamesCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Fyre")
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
    }
    #endif
}

// MARK: - Detail Container, VML Inspector & Xcode-Style Status Bar

private struct PreviewRouteDetailView: View {
    let route: PreviewRoute
    let controller: PreviewController
    @Binding var showVMLInspector: Bool

    var body: some View {
        let session = controller.sessionsByRoute[route]

        VStack(spacing: 0) {
            contentArea(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                #if os(macOS)
                .background(Color(nsColor: .windowBackgroundColor))
                #endif

            Divider()

            LiveStatusBar(
                route: route,
                session: session,
                controller: controller
            )
        }
        .navigationTitle(route.title)
        #if os(macOS)
        .navigationSubtitle(session?.navigation.path.last?.url.path ?? route.rawValue)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                if let session, session.navigation.path.count > 0 {
                    Button {
                        session.goBack()
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }

            if route == .benchmark, let session {
                ToolbarItem(placement: .automatic) {
                    Button {
                        Task {
                            await controller.runBenchmarkBursts(
                                count: 1,
                                tabID: session.id,
                                session: session
                            )
                        }
                    } label: {
                        Label("Run Burst", systemImage: "bolt.fill")
                    }
                    .disabled(controller.isRunningBenchmark)
                }
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    controller.reloadActiveRoute()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .disabled(session == nil)
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    showVMLInspector.toggle()
                } label: {
                    Label("VML Source", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .help("Toggle live VML source inspector")
            }
        }
    }

    @ViewBuilder
    private func contentArea(session: FyreTabSession?) -> some View {
        if let session {
            FyreView(session: session)
                .id(session.id)
        } else if let error = controller.startupError {
            ContentUnavailableView(
                "Preview Engine Error",
                systemImage: "exclamationmark.triangle",
                description: Text(error)
            )
        } else {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading \(route.rawValue)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct VMLSourceInspectorView: View {
    let route: PreviewRoute
    let session: FyreTabSession?
    @State private var copied: Bool = false

    private var activeURL: URL? {
        session?.navigation.activeSheet?.url
            ?? session?.navigation.path.last?.url
            ?? session?.navigation.rootEntry?.url
    }

    private var sourceText: String {
        VMLFixtures.vmlSource(for: activeURL, fallback: route)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("VML Source")
                        .font(.headline)
                    Text(activeURL?.path ?? route.rawValue)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    copySource(sourceText)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView([.vertical, .horizontal]) {
                Text(sourceText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        }
    }

    private func copySource(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

private struct LiveStatusBar: View {
    let route: PreviewRoute
    let session: FyreTabSession?
    let controller: PreviewController

    @State private var trackedGeometryCount: Int = 0

    var body: some View {
        let lastSequence = session?.store.lastSequence ?? 0
        let nodeCount = session?.store.nodeCount ?? 0
        let navPathCount = session?.navigation.path.count ?? 0
        let hasActiveSheet = session?.navigation.activeSheet != nil

        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(session != nil ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text("fyre://preview\(session?.navigation.path.last?.url.path ?? route.rawValue)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 16)

            HStack(spacing: 12) {
                statusReadout(label: "nodes", value: "\(nodeCount)")
                statusDivider
                statusReadout(label: "boxes", value: "\(trackedGeometryCount)")

                if navPathCount > 0 || hasActiveSheet {
                    statusDivider
                    statusReadout(
                        label: "stack",
                        value: hasActiveSheet ? "\(navPathCount)+sheet" : "\(navPathCount)"
                    )
                }

                statusDivider
                statusReadout(label: "commit", value: formatMilliseconds(controller.latestCommitLatencyMs))

                if route == .benchmark || !controller.benchmarkSamplesMs.isEmpty {
                    statusDivider
                    statusReadout(label: "p50", value: formatMilliseconds(controller.benchmarkP50Ms))
                    statusReadout(label: "p95", value: formatMilliseconds(controller.benchmarkP95Ms))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
        .onChange(of: lastSequence) { _, _ in
            refreshGeometryCount()
        }
        .onChange(of: navPathCount) { _, _ in
            refreshGeometryCount()
        }
        .task(id: session?.id) {
            refreshGeometryCount()
            try? await Task.sleep(for: .milliseconds(80))
            refreshGeometryCount()
        }
    }

    private var statusDivider: some View {
        Divider()
            .frame(height: 11)
    }

    private func refreshGeometryCount() {
        trackedGeometryCount = session?.geometry.trackedNodeCount ?? 0
    }

    private func formatMilliseconds(_ ms: Double?) -> String {
        guard let ms else { return "--" }
        return String(format: "%.2f ms", ms)
    }

    private func statusReadout(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
