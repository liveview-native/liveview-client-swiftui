import Foundation
import Observation
import os
import SwiftUI
import FyreBridge
import FyreSwiftUI

/// Deliberate view builder error thrown by `<SimulatedCrashView>` in the Resiliency & Diagnostics Lab.
private struct SimulatedShowcaseViewError: LocalizedError {
    var errorDescription: String? {
        "SimulatedCrashView intentionally threw an error to demonstrate FyreSwiftUI fault isolation."
    }
}

/// Shared observable controller powering both `FyrePreviewApp` (SwiftPM CLI) and
/// the multiplatform `FyreShowcase` Xcode app (iPhone, iPad, macOS).
@Observable
@MainActor
public final class ShowcaseController {
    private static let logger = Logger(subsystem: "dev.fyre.showcase", category: "app")
    private static let maxCommitWaitYields = 500
    private static let maxBenchmarkSamples = 200

    public let host: LocalVMLMockHost
    public let engine: FyreEngine

    public var selectedRoute: ShowcaseRoute = .counter
    public var sessionsByRoute: [ShowcaseRoute: FyreTabSession] = [:]
    public var startupError: String?

    /// Latest measured commit-to-apply latency in milliseconds across all tabs.
    public var latestCommitLatencyMs: Double?

    /// Recorded 200-op benchmark burst latencies in milliseconds.
    public var benchmarkSamplesMs: [Double] = []
    public var benchmarkBurstCount: Int = 0
    public var isRunningBenchmark: Bool = false

    /// Dynamic VML source overrides for screens that regenerate full VML (Collections filter, Resiliency Lab).
    @ObservationIgnored
    private var liveVMLOverrides: [ShowcaseRoute: String] = [:]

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

    // Images & Media state
    @ObservationIgnored private var mediaVarPercent: Double = 65
    @ObservationIgnored private var asyncImageLoaded: Bool = false

    // Dialog ID counter
    @ObservationIgnored private var nextDialogID: UInt64 = 1

    @ObservationIgnored private var isStarting: Bool = false

    public init() {
        let localHost = LocalVMLMockHost()
        ShowcaseFixtures.registerAllRoutes(on: localHost)

        let registry = FyreElementRegistry.standard()
        registry.registerThrowingView("SimulatedCrashView") { _ -> AnyView in
            throw SimulatedShowcaseViewError()
        }

        self.host = localHost
        self.engine = FyreEngine(host: localHost, registry: registry)

        if let initialRoute = Self.routeFromLaunchArguments() {
            self.selectedRoute = initialRoute
        }

        localHost.onInput { [weak self] _, tabID, event in
            Task { @MainActor [weak self] in
                await self?.handleInput(tabID: tabID, event: event)
            }
        }
    }

    public static func routeFromLaunchArguments() -> ShowcaseRoute? {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "--route"), args.indices.contains(idx + 1) else {
            return nil
        }
        let raw = args[idx + 1]
        let normalized = raw.hasPrefix("/") ? raw : "/\(raw)"
        return ShowcaseRoute(rawValue: normalized)
    }

    public var activeSession: FyreTabSession? {
        sessionsByRoute[selectedRoute]
    }

    public var benchmarkP50Ms: Double? {
        ShowcaseFixtures.percentile(0.50, in: benchmarkSamplesMs)
    }

    public var benchmarkP95Ms: Double? {
        ShowcaseFixtures.percentile(0.95, in: benchmarkSamplesMs)
    }

    /// Returns the live VML source displayed by the VML Source Inspector for `route`.
    public func vmlSource(for route: ShowcaseRoute) -> String {
        if let override = liveVMLOverrides[route] {
            return override
        }
        let session = sessionsByRoute[route]
        let activeURL = session?.navigation.activeSheet?.url
            ?? session?.navigation.path.last?.url
            ?? session?.navigation.rootEntry?.url
        return ShowcaseFixtures.vmlSource(for: activeURL, fallback: route)
    }

    // MARK: - Engine & Session Lifecycle

    public func ensureStartedAndOpenAll() async {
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
        // the remaining local VML showcase tabs and warm ModifierParser's cache
        // so switching across all 12 demos is instantaneous.
        await ensureSession(for: selectedRoute)
        for route in ShowcaseRoute.allCases where route != selectedRoute {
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

    public func ensureStartedAndOpen(_ route: ShowcaseRoute) async {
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

    public func ensureSession(for route: ShowcaseRoute) async {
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

    public func reloadActiveRoute() {
        guard let session = activeSession else { return }
        liveVMLOverrides.removeValue(forKey: selectedRoute)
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
        case .imagesAndSymbols:
            mediaVarPercent = 65
            asyncImageLoaded = false
        case .benchmark:
            benchmarkSamplesMs.removeAll()
            benchmarkBurstCount = 0
        case .typography, .forms, .layoutAndGrids, .navigation, .resiliencyLab:
            break
        }

        session.reload()
    }

    public func goBackActiveRoute() {
        activeSession?.goBack()
    }

    public func shutdown() async {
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
            guard let element = ShowcaseFixtures.findNode(withID: nodeID, in: root) else {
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
            guard let element = ShowcaseFixtures.findNode(withID: nodeID, in: root),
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
        // MARK: Screen 1 — Counter
        case "btn-counter-sub-ten":
            counterValue -= 10
            counterInteractionCount += 1
            appendCounterHistory("-10 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-decrement":
            counterValue -= 1
            counterInteractionCount += 1
            appendCounterHistory("-1 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-increment":
            counterValue += 1
            counterInteractionCount += 1
            appendCounterHistory("+1 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-add-ten":
            counterValue += 10
            counterInteractionCount += 1
            appendCounterHistory("+10 -> \(counterValue)")
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        case "btn-counter-reset":
            counterValue = 0
            counterInteractionCount = 0
            counterHistoryEntries = ["0"]
            await emitCounterUpdate(tabID: tabID, session: session, root: root)

        // MARK: Screen 3 — Buttons, Menus & Links
        case "btn-demo-automatic":
            await updateText(elementID: "buttons-last-action", text: "Tapped .automatic button", tabID: tabID, session: session, root: root)
        case "btn-demo-bordered":
            await updateText(elementID: "buttons-last-action", text: "Tapped .bordered button", tabID: tabID, session: session, root: root)
        case "btn-demo-prominent":
            await updateText(elementID: "buttons-last-action", text: "Tapped .borderedProminent button", tabID: tabID, session: session, root: root)
        case "btn-demo-borderless":
            await updateText(elementID: "buttons-last-action", text: "Tapped .borderless button", tabID: tabID, session: session, root: root)
        case "btn-demo-plain":
            await updateText(elementID: "buttons-last-action", text: "Tapped .plain button", tabID: tabID, session: session, root: root)
        case "btn-role-cancel":
            await updateText(elementID: "buttons-last-action", text: "Tapped role=\"cancel\" button", tabID: tabID, session: session, root: root)
        case "btn-role-destructive":
            await updateText(elementID: "buttons-last-action", text: "Tapped role=\"destructive\" button", tabID: tabID, session: session, root: root)
        case "btn-size-mini":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.mini)", tabID: tabID, session: session, root: root)
        case "btn-size-small":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.small)", tabID: tabID, session: session, root: root)
        case "btn-size-regular":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.regular)", tabID: tabID, session: session, root: root)
        case "btn-size-large":
            await updateText(elementID: "buttons-last-action", text: "Tapped controlSize(.large)", tabID: tabID, session: session, root: root)
        case "btn-shape-capsule":
            await updateText(elementID: "buttons-last-action", text: "Tapped buttonBorderShape(.capsule)", tabID: tabID, session: session, root: root)
        case "btn-shape-rounded":
            await updateText(elementID: "buttons-last-action", text: "Tapped buttonBorderShape(.roundedRectangle)", tabID: tabID, session: session, root: root)
        case "btn-disabled-target":
            await updateText(elementID: "buttons-last-action", text: "Disabled-demo target tapped (enabled)", tabID: tabID, session: session, root: root)

        case "btn-cg-bold":
            await toggleFormattingControl("Bold", tabID: tabID, session: session, root: root)
        case "btn-cg-italic":
            await toggleFormattingControl("Italic", tabID: tabID, session: session, root: root)
        case "btn-cg-underline":
            await toggleFormattingControl("Underline", tabID: tabID, session: session, root: root)

        case "btn-menu-share":
            await updateMenuAction("Share selected", tabID: tabID, session: session, root: root)
        case "btn-menu-duplicate":
            await updateMenuAction("Duplicate selected", tabID: tabID, session: session, root: root)
        case "btn-menu-archive":
            await updateMenuAction("Archive selected", tabID: tabID, session: session, root: root)
        case "btn-menu-delete":
            await updateMenuAction("Delete selected (destructive)", tabID: tabID, session: session, root: root)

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
            await emitProgressUpdate(tabID: tabID, session: session, root: root)

        case "btn-prog-plus":
            progressValue = min(1.0, progressValue + 0.15)
            await emitProgressUpdate(tabID: tabID, session: session, root: root)

        case "btn-prog-complete":
            progressValue = 1.0
            await emitProgressUpdate(tabID: tabID, session: session, root: root)

        case "btn-ind-retry":
            indicatorsRetryCount += 1
            let plural = indicatorsRetryCount == 1 ? "retry" : "retries"
            await updateText(
                elementID: "ind-retry-status",
                text: "Attempted \(indicatorsRetryCount) \(plural) - still offline",
                tabID: tabID,
                session: session,
                root: root
            )

        // MARK: Screen 7 — Lists, Disclosures & Table
        case "btn-col-filter-all":
            await applyCollectionsFilter("all", tabID: tabID, session: session)

        case "btn-col-filter-shipped":
            await applyCollectionsFilter("shipped", tabID: tabID, session: session)

        case "btn-col-filter-next":
            await applyCollectionsFilter("next", tabID: tabID, session: session)

        // MARK: Screen 8 — Shapes, Colors & Effects
        case "btn-tv-trim-minus":
            gfxTrimPercent = max(0, gfxTrimPercent - 15)
            await emitTrimUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-trim-plus":
            gfxTrimPercent = min(100, gfxTrimPercent + 15)
            await emitTrimUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-rot-minus":
            gfxRotationDegrees = max(-180, gfxRotationDegrees - 30)
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-rot-plus":
            gfxRotationDegrees = min(180, gfxRotationDegrees + 30)
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-opacity-cycle":
            if gfxOpacityPercent >= 95 {
                gfxOpacityPercent = 70
            } else if gfxOpacityPercent >= 60 {
                gfxOpacityPercent = 40
            } else {
                gfxOpacityPercent = 100
            }
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-blur-cycle":
            if gfxBlurRadius < 1 {
                gfxBlurRadius = 3
            } else if gfxBlurRadius < 6 {
                gfxBlurRadius = 7
            } else {
                gfxBlurRadius = 0
            }
            await emitGraphicsEffectsUpdate(tabID: tabID, session: session, root: root)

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
            await emitMediaVariableUpdate(tabID: tabID, session: session, root: root)

        case "btn-tv-var-plus":
            mediaVarPercent = min(100, mediaVarPercent + 20)
            await emitMediaVariableUpdate(tabID: tabID, session: session, root: root)

        case "btn-media-load-async":
            asyncImageLoaded.toggle()
            let nextURL = asyncImageLoaded
                ? "https://picsum.photos/seed/fyre-swiftui/320/200"
                : ""
            if let op = ShowcaseFixtures.attributeUpdateOp(
                elementID: "media-async-live",
                name: "url",
                value: nextURL,
                in: root
            ) {
                _ = await emitAndMeasureOps([op], tabID: tabID, session: session, signpostBenchmark: false)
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
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .alert(message: "Hello from LocalVMLMockHost alert()!")
                )
            )
            await updateText(elementID: "nav-dialog-status", text: "alert() #\(requestID)", tabID: tabID, session: session, root: root)

        case "btn-dialog-confirm":
            let requestID = allocateDialogID()
            host.emitDialog(
                FyreDialogRequest(
                    id: requestID,
                    tabID: tabID,
                    kind: .confirm(message: "Confirm native dialog action from VML?")
                )
            )
            await updateText(elementID: "nav-dialog-status", text: "confirm() #\(requestID)", tabID: tabID, session: session, root: root)

        case "btn-dialog-prompt":
            let requestID = allocateDialogID()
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
            await updateText(elementID: "nav-dialog-status", text: "prompt() #\(requestID)", tabID: tabID, session: session, root: root)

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
        // MARK: Screen 3 — Buttons disabled toggle
        case ("toggle-buttons-disabled", .checked(let isDisabled)):
            let style = "buttonStyle(.borderedProminent).disabled(\(isDisabled ? "true" : "false"))"
            if let op = ShowcaseFixtures.attributeUpdateOp(
                elementID: "btn-disabled-target",
                name: "style",
                value: style,
                in: root
            ) {
                ops.append(op)
            }
            if let statusOp = ShowcaseFixtures.textUpdateOp(
                elementID: "buttons-last-action",
                text: isDisabled ? "Target button disabled" : "Target button enabled",
                in: root
            ) {
                ops.append(statusOp)
            }

        // MARK: Screen 4 — Form Controls
        case ("form-textfield", .text(let value, _, _)):
            let display = value.isEmpty ? "(empty)" : value
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-textfield", text: display, in: root) {
                ops.append(op)
            }

        case ("form-securefield", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-securefield", text: display, in: root) {
                ops.append(op)
            }

        case ("form-texteditor", .text(let value, _, _)):
            let display = "\(value.count) chars"
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-texteditor", text: display, in: root) {
                ops.append(op)
            }

        case ("form-toggle", .checked(let isOn)):
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-toggle", text: isOn ? "true" : "false", in: root) {
                ops.append(op)
            }

        case ("form-slider", .numeric(let value, _, _, _)):
            let formatted = String(format: "%.0f", value)
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-slider", text: formatted, in: root) {
                ops.append(op)
            }

        case ("form-stepper", .numeric(let value, _, _, _)):
            let intValue = Int(value.rounded())
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-stepper", text: "\(intValue)", in: root) {
                ops.append(op)
            }
            if let labelOp = ShowcaseFixtures.textUpdateOp(
                elementID: "form-stepper-label",
                text: "Batch Size: \(intValue)",
                in: root
            ) {
                ops.append(labelOp)
            }

        case ("form-picker", .selection(let values)):
            let display = values.first ?? "(none)"
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-picker", text: display, in: root) {
                ops.append(op)
            }

        case ("form-picker-segmented", .selection(let values)):
            let display = values.first ?? "(none)"
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-picker-segmented", text: display, in: root) {
                ops.append(op)
            }

        case ("form-datepicker", .date(let iso8601)):
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-datepicker", text: iso8601, in: root) {
                ops.append(op)
            }

        case ("form-colorpicker", .color(let cssValue)):
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "sync-colorpicker", text: cssValue, in: root) {
                ops.append(op)
            }

        // MARK: Screen 5 — Indicators Gauge Slider
        case ("ind-gauge-slider", .numeric(let value, _, _, _)):
            let clamped = min(max(value, 0), 100)
            let intText = "\(Int(clamped.rounded()))"
            let rawValue = String(format: "%.0f", clamped)
            for gaugeID in ["ind-gauge-linear", "ind-gauge-circular", "ind-gauge-capacity"] {
                if let op = ShowcaseFixtures.attributeUpdateOp(elementID: gaugeID, name: "value", value: rawValue, in: root) {
                    ops.append(op)
                }
            }
            for labelID in ["ind-gauge-val-1", "ind-gauge-val-2", "ind-gauge-val-3"] {
                if let op = ShowcaseFixtures.textUpdateOp(elementID: labelID, text: intText, in: root) {
                    ops.append(op)
                }
            }

        // MARK: Screen 7 — Collections Table Selection
        case ("col-table", .selection(let values)):
            collectionsSelectedRow = values.first
            let label = values.first.map { "Selected: \($0)" } ?? "Selected: None"
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "col-table-selection", text: label, in: root) {
                ops.append(op)
            }

        // MARK: Screen 8 — Graphics & Effects Sliders
        case ("gfx-trim-slider", .numeric(let value, _, _, _)):
            gfxTrimPercent = min(max(value, 0), 100)
            await emitTrimUpdate(tabID: tabID, session: session, root: root)
            return

        case ("gfx-rotation-slider", .numeric(let value, _, _, _)):
            gfxRotationDegrees = min(max(value, -180), 180)
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-rotation-val", text: "\(Int(gfxRotationDegrees.rounded()))°", in: root) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(in: root) {
                ops.append(op)
            }

        case ("gfx-opacity-slider", .numeric(let value, _, _, _)):
            gfxOpacityPercent = min(max(value, 10), 100)
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-opacity-val", text: "\(Int(gfxOpacityPercent.rounded()))%", in: root) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(in: root) {
                ops.append(op)
            }

        case ("gfx-blur-slider", .numeric(let value, _, _, _)):
            gfxBlurRadius = min(max(value, 0), 12)
            if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-blur-val", text: String(format: "%.1f pt", gfxBlurRadius), in: root) {
                ops.append(op)
            }
            if let op = buildGraphicsEffectCardStyleOp(in: root) {
                ops.append(op)
            }

        // MARK: Screen 9 — Images Variable Value Slider
        case ("media-var-slider", .numeric(let value, _, _, _)):
            mediaVarPercent = min(max(value, 0), 100)
            await emitMediaVariableUpdate(tabID: tabID, session: session, root: root)
            return

        default:
            return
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
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []
        if let valueOp = ShowcaseFixtures.textUpdateOp(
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
        if let statusOp = ShowcaseFixtures.textUpdateOp(
            elementID: "counter-status",
            text: statusText,
            in: root
        ) {
            ops.append(statusOp)
        }
        if let historyOp = ShowcaseFixtures.textUpdateOp(
            elementID: "counter-history",
            text: counterHistoryEntries.joined(separator: "  ·  "),
            in: root
        ) {
            ops.append(historyOp)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func toggleFormattingControl(
        _ name: String,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        if activeFormattingControls.contains(name) {
            activeFormattingControls.remove(name)
        } else {
            activeFormattingControls.insert(name)
        }
        let ordered = ["Bold", "Italic", "Underline"].filter { activeFormattingControls.contains($0) }
        let status = ordered.isEmpty ? "None" : ordered.joined(separator: ", ")
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "buttons-cg-status", text: status, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "buttons-last-action", text: "ControlGroup: \(status)", in: root) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func updateMenuAction(
        _ text: String,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "buttons-menu-status", text: text, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "buttons-last-action", text: "Menu: \(text)", in: root) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitProgressUpdate(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        let percent = Int((progressValue * 100.0).rounded())
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.attributeUpdateOp(
            elementID: "ind-progress",
            name: "value",
            value: String(format: "%.2f", progressValue),
            in: root
        ) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(
            elementID: "ind-progress-label",
            text: "\(percent)%",
            in: root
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
        let vml = ShowcaseFixtures.activeCollectionsVML(filter: filter, selectedRow: collectionsSelectedRow)
        liveVMLOverrides[.collections] = vml
        await loadAndMeasureVML(
            vml,
            into: tabID,
            session: session,
            url: ShowcaseRoute.collections.url,
            presentationHint: .replace
        )
    }

    private func emitTrimUpdate(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        let fraction = String(format: "%.2f", gfxTrimPercent / 100.0)
        #if os(watchOS)
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 8).rotationEffect(.degrees(-90)).frame(width: 78, height: 78)"
        #elseif os(tvOS)
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 16).rotationEffect(.degrees(-90)).frame(width: 160, height: 160)"
        #else
        let ringStyle = "trim(from: 0, to: \(fraction)).stroke(.blue, lineWidth: 10).rotationEffect(.degrees(-90)).frame(width: 110, height: 110)"
        #endif
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.attributeUpdateOp(elementID: "gfx-trim-ring", name: "style", value: ringStyle, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-trim-label", text: "\(Int(gfxTrimPercent.rounded()))%", in: root) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitGraphicsEffectsUpdate(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-rotation-val", text: "\(Int(gfxRotationDegrees.rounded()))°", in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-opacity-val", text: "\(Int(gfxOpacityPercent.rounded()))%", in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "gfx-blur-val", text: String(format: "%.1f pt", gfxBlurRadius), in: root) {
            ops.append(op)
        }
        if let op = buildGraphicsEffectCardStyleOp(in: root) {
            ops.append(op)
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func emitMediaVariableUpdate(
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        let fraction = String(format: "%.2f", mediaVarPercent / 100.0)
        var ops: [RenderOp] = []
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "media-var-label", text: "\(Int(mediaVarPercent.rounded()))%", in: root) {
            ops.append(op)
        }
        for symID in ["media-sym-wifi", "media-sym-speaker", "media-sym-chart", "media-sym-cellular"] {
            if let op = ShowcaseFixtures.attributeUpdateOp(elementID: symID, name: "variableValue", value: fraction, in: root) {
                ops.append(op)
            }
        }
        guard !ops.isEmpty else { return }
        _ = await emitAndMeasureOps(ops, tabID: tabID, session: session, signpostBenchmark: false)
    }

    private func buildGraphicsEffectCardStyleOp(in root: FyreSubtreeNode) -> RenderOp? {
        let opacity = String(format: "%.2f", gfxOpacityPercent / 100.0)
        let degrees = String(format: "%.0f", gfxRotationDegrees)
        let blur = String(format: "%.1f", gfxBlurRadius)
        #if os(watchOS)
        let style = "padding(12).frame(maxWidth: .infinity).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 14)).foregroundStyle(.white).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #elseif os(tvOS)
        let style = "padding(28).frame(maxWidth: 380).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 24)).foregroundStyle(.white).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #else
        let style = "padding(18).frame(maxWidth: 240).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18)).foregroundStyle(.white).shadow(radius: 8, y: 4).rotationEffect(.degrees(\(degrees))).opacity(\(opacity)).blur(radius: \(blur))"
        #endif
        return ShowcaseFixtures.attributeUpdateOp(
            elementID: "gfx-fx-card",
            name: "style",
            value: style,
            in: root
        )
    }

    private func loadResiliencyScenario(
        _ scenario: String,
        tabID: FyreTabID,
        session: FyreTabSession
    ) async {
        session.clearDiagnostics()
        let vml = ShowcaseFixtures.activeResiliencyLabVML(scenario: scenario)
        liveVMLOverrides[.resiliencyLab] = (scenario == "clean") ? nil : vml
        await loadAndMeasureVML(
            vml,
            into: tabID,
            session: session,
            url: ShowcaseRoute.resiliencyLab.url,
            presentationHint: .replace
        )
    }

    private func updateText(
        elementID: String,
        text: String,
        tabID: FyreTabID,
        session: FyreTabSession,
        root: FyreSubtreeNode
    ) async {
        guard let op = ShowcaseFixtures.textUpdateOp(elementID: elementID, text: text, in: root) else {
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
            let ops = ShowcaseFixtures.buildBenchmarkBurstOps(burstIndex: benchmarkBurstCount, in: root)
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
            ShowcaseFixtures.activeBenchmarkVML,
            into: tabID,
            session: session,
            url: ShowcaseRoute.benchmark.url,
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

        if let op = ShowcaseFixtures.textUpdateOp(elementID: "bench-hud-last", text: lastText, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "bench-hud-p50", text: p50Text, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "bench-hud-p95", text: p95Text, in: root) {
            ops.append(op)
        }
        if let op = ShowcaseFixtures.textUpdateOp(elementID: "bench-hud-runs", text: "\(benchmarkBurstCount)", in: root) {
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
