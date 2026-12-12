import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import Testing
import FyreBridge
import FyreShowcaseKit
@testable import FyreSwiftUI

@Suite("Fyre Showcase Fixtures & Controller")
@MainActor
struct ShowcaseFixturesTests {

    /// Declarative child directives and document-envelope tags consumed directly by parent
    /// container views or `NodeView` rather than rendered standalone through `FyreElementRegistry`.
    private static let containerChildTags: Set<String> = [
        "Tab",
        "TableColumn",
        "TableRow",
        "template",
        "vml",
        "head",
        "body",
        "link",
        "meta",
        "title",
        "style",
        "script",
    ]

    /// Shape tags that apply context-specific `RuntimeShapeModifier`s via `applyToShape`.
    private static let shapeTags: Set<String> = [
        "Rectangle",
        "RoundedRectangle",
        "Circle",
        "Capsule",
        "Ellipse",
        "UnevenRoundedRectangle",
    ]

    private struct ShowcaseDocumentSpec {
        let name: String
        let vml: String
        let validateOnCurrentPlatform: Bool
    }

    @Test("All clean showcase VML documents (iOS/macOS, watchOS, tvOS) parse strictly with registered tags, zero unresolved modifiers, and zero FYRE-MOD-003 ordering violations")
    func allCleanShowcaseDocumentsParseWithZeroModifierIssues() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            let registry = FyreElementRegistry.standard()
            let parser = ModifierParser(registry: registry)

            var mod003Events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                if event.code == "FYRE-MOD-003" {
                    mod003Events.append(event)
                }
            }
            defer {
                FyreDiagnostics.removeObserver(token)
            }

            #if os(iOS) || os(macOS) || os(visionOS)
            let validateDefaultDocs = true
            let validateWatchDocs = true
            let validateTVDocs = true
            #elseif os(tvOS)
            // Default iOS/macOS fixtures use `badge(...)` (unavailable on tvOS); watchOS fixtures target watchOS controls.
            let validateDefaultDocs = false
            let validateWatchDocs = false
            let validateTVDocs = true
            #elseif os(watchOS)
            // Default and tvOS fixtures use `badge(...)` / `pickerStyle(.menu)` / `pickerStyle(.segmented)` (unavailable on watchOS).
            let validateDefaultDocs = false
            let validateWatchDocs = true
            let validateTVDocs = false
            #else
            let validateDefaultDocs = true
            let validateWatchDocs = true
            let validateTVDocs = true
            #endif

            var documents: [ShowcaseDocumentSpec] = []
            for (name, vml) in ShowcaseFixtures.allCleanDocuments {
                documents.append(ShowcaseDocumentSpec(name: name, vml: vml, validateOnCurrentPlatform: validateDefaultDocs))
            }
            documents.append(ShowcaseDocumentSpec(
                name: "collections-shipped",
                vml: ShowcaseFixtures.collectionsVML(filter: "shipped", selectedRow: "row-table"),
                validateOnCurrentPlatform: validateDefaultDocs
            ))
            documents.append(ShowcaseDocumentSpec(
                name: "collections-next",
                vml: ShowcaseFixtures.collectionsVML(filter: "next", selectedRow: nil),
                validateOnCurrentPlatform: validateDefaultDocs
            ))

            for (name, vml) in ShowcaseFixtures.allCleanWatchDocuments {
                documents.append(ShowcaseDocumentSpec(name: "watch:\(name)", vml: vml, validateOnCurrentPlatform: validateWatchDocs))
            }
            documents.append(ShowcaseDocumentSpec(
                name: "watch:collections-shipped",
                vml: ShowcaseFixtures.watchCollectionsVML(filter: "shipped", selectedRow: nil),
                validateOnCurrentPlatform: validateWatchDocs
            ))
            documents.append(ShowcaseDocumentSpec(
                name: "watch:collections-next",
                vml: ShowcaseFixtures.watchCollectionsVML(filter: "next", selectedRow: nil),
                validateOnCurrentPlatform: validateWatchDocs
            ))

            for (name, vml) in ShowcaseFixtures.allCleanTVDocuments {
                documents.append(ShowcaseDocumentSpec(name: "tv:\(name)", vml: vml, validateOnCurrentPlatform: validateTVDocs))
            }
            documents.append(ShowcaseDocumentSpec(
                name: "tv:collections-shipped",
                vml: ShowcaseFixtures.tvCollectionsVML(filter: "shipped", selectedRow: "row-table"),
                validateOnCurrentPlatform: validateTVDocs
            ))
            documents.append(ShowcaseDocumentSpec(
                name: "tv:collections-next",
                vml: ShowcaseFixtures.tvCollectionsVML(filter: "next", selectedRow: nil),
                validateOnCurrentPlatform: validateTVDocs
            ))

            var exercisedTextCount = 0
            var exercisedImageCount = 0
            var exercisedShapeCount = 0

            for doc in documents {
                var nextID: FyreNodeID = 1
                let root = try LocalVMLParser.parse(doc.vml, startingNodeID: &nextID)
                var visitedElements = 0
                var visitedStyles = 0

                @MainActor
                func walk(_ node: FyreSubtreeNode) {
                    if node.kind == .element {
                        visitedElements += 1
                        if doc.validateOnCurrentPlatform && !Self.containerChildTags.contains(node.tagName) {
                            #expect(
                                registry.hasView(for: node.tagName),
                                "Document '\(doc.name)' uses unregistered tag <\(node.tagName)>"
                            )
                        }
                        if let style = node.attributes["style"], !style.isEmpty {
                            visitedStyles += 1
                            if doc.validateOnCurrentPlatform {
                                let parsed = parser.parse(style)
                                #expect(
                                    parsed.issues.isEmpty,
                                    "Document '\(doc.name)' <\(node.tagName)> has modifier issues for style \"\(style)\": \(parsed.issues)"
                                )

                                // Exercise context-specific modifier application to catch FYRE-MOD-003 ordering violations.
                                switch node.tagName {
                                case "Text":
                                    exercisedTextCount += 1
                                    _ = parsed.applyToText(SwiftUI.Text(""))
                                case "Image", "AsyncImage":
                                    exercisedImageCount += 1
                                    _ = parsed.applyToImage(SwiftUI.Image(systemName: "star"))
                                case let tag where Self.shapeTags.contains(tag):
                                    exercisedShapeCount += 1
                                    _ = parsed.applyToShape(SwiftUI.Rectangle())
                                default:
                                    #expect(
                                        parsed.viewContextDropIssues.isEmpty,
                                        "Document '\(doc.name)' <\(node.tagName)> dropped context-only modifiers for style \"\(style)\": \(parsed.viewContextDropIssues)"
                                    )
                                    _ = parsed.allAsViewModifiers
                                }
                            }
                        }
                    }
                    for child in node.children {
                        walk(child)
                    }
                }

                walk(root)
                #expect(visitedElements > 0, "Document '\(doc.name)' had no element nodes")
                #expect(visitedStyles > 0, "Document '\(doc.name)' had no style attributes")
            }

            // Flush deferred MainActor FYRE-MOD-003 observer notifications.
            await Task.yield()
            await Task.yield()

            #expect(exercisedTextCount > 0)
            #expect(exercisedImageCount > 0)
            #expect(exercisedShapeCount > 0)
            #expect(
                mod003Events.isEmpty,
                "Clean showcase fixtures emitted FYRE-MOD-003 ordering/compatibility diagnostics: \(mod003Events.map(\.compactDescription))"
            )
        }
    }

    @Test("All showcase screens open, render in live hosting container, and emit zero diagnostics")
    func allShowcaseScreensRenderCleanly() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation {
                let controller = ShowcaseController()
                await controller.ensureStartedAndOpenAll()

                #expect(controller.startupError == nil)
                #expect(controller.sessionsByRoute.count == ShowcaseRoute.allCases.count)

                #if os(macOS)
                _ = NSApplication.shared
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 640, height: 820),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                defer { window.orderOut(nil) }
                #endif

                for route in ShowcaseRoute.allCases {
                    let session = try #require(controller.sessionsByRoute[route], "Missing session for \(route.rawValue)")
                    #expect(session.store.root != nil, "Missing root node for \(route.rawValue)")

                    let view = FyreView(session: session)
                        .environment(controller.engine)
                        .environment(controller.engine.modifierParser)
                        .environment(\.fyreContext, FyreRenderContext(session: session, engine: controller.engine))
                        .frame(width: 600, height: 780)

                    #if os(macOS)
                    let hosting = NSHostingView(rootView: view)
                    hosting.frame = NSRect(x: 0, y: 0, width: 600, height: 780)
                    window.contentView = hosting
                    window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(30))
                    #elseif canImport(UIKit)
                    let host = UIHostingController(rootView: view)
                    host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
                    host.view.setNeedsLayout()
                    host.view.layoutIfNeeded()
                    try await Task.sleep(for: .milliseconds(30))
                    #endif

                    await Task.yield()
                    #expect(
                        session.debugDiagnostics.isEmpty,
                        "Clean showcase route \(route.rawValue) emitted unexpected diagnostics: \(session.debugDiagnostics.map { "[\($0.code ?? $0.category)] \($0.message)" })"
                    )
                }

                await controller.shutdown()
            }
        }
    }

    @Test("Interactive showcase inputs update counter, indicators, graphics, media, resiliency lab, and benchmark")
    func interactiveShowcaseFlowsWorkEndToEnd() async throws {
        let controller = ShowcaseController()
        await controller.ensureStartedAndOpenAll()

        // 1. Counter +10 -> 10
        let counterSession = try #require(controller.sessionsByRoute[.counter])
        let counterRoot = try #require(controller.host.currentRoot(for: counterSession.id))
        let addTenBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-counter-add-ten", in: counterRoot))
        counterSession.activate(addTenBtn.id)
        try await waitUntil {
            counterSession.store.root.flatMap { Self.findText(elementID: "counter-value", in: $0) } == "10"
        }

        // 2. Graphics trim slider updates Circle style and label
        let gfxSession = try #require(controller.sessionsByRoute[.graphicsAndEffects])
        let gfxRoot = try #require(controller.host.currentRoot(for: gfxSession.id))
        let trimSlider = try #require(ShowcaseFixtures.findElement(withElementID: "gfx-trim-slider", in: gfxRoot))
        gfxSession.editControl(trimSlider.id, state: .numeric(value: 35, min: 0, max: 100, step: 1))
        try await waitUntil {
            gfxSession.store.root.flatMap { Self.findText(elementID: "gfx-trim-label", in: $0) } == "35%"
        }

        // 3. Images variableValue slider updates all 4 symbols
        let mediaSession = try #require(controller.sessionsByRoute[.imagesAndSymbols])
        let mediaRoot = try #require(controller.host.currentRoot(for: mediaSession.id))
        let varSlider = try #require(ShowcaseFixtures.findElement(withElementID: "media-var-slider", in: mediaRoot))
        mediaSession.editControl(varSlider.id, state: .numeric(value: 80, min: 0, max: 100, step: 1))
        try await waitUntil {
            mediaSession.store.root.flatMap { Self.findAttribute(elementID: "media-sym-wifi", attr: "variableValue", in: $0) } == "0.80"
        }

        // 4. Resiliency Lab triggers 404 navigation error without losing existing tree
        let labSession = try #require(controller.sessionsByRoute[.resiliencyLab])
        let labRoot = try #require(controller.host.currentRoot(for: labSession.id))
        let missingBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-lab-missing-route", in: labRoot))
        labSession.activate(missingBtn.id)
        try await waitUntil {
            labSession.lastNavigationError != nil
        }
        #expect(labSession.store.root != nil)

        // 5. Benchmark burst executes and populates cached p50/p95
        let benchSession = try #require(controller.sessionsByRoute[.benchmark])
        await controller.runBenchmarkBursts(count: 1, tabID: benchSession.id, session: benchSession)
        #expect(controller.benchmarkBurstCount == 1)
        #expect(controller.benchmarkP50Ms != nil)
        #expect(controller.benchmarkP95Ms != nil)

        await controller.shutdown()
    }

    @Test("Resiliency Lab btn-lab-nan emits FYRE-ATTR-001 and Retry reload clears stale VML override")
    func resiliencyLabNaNEmitsAttr001Diagnostic() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation {
                let controller = ShowcaseController()
                await controller.ensureStartedAndOpen(.resiliencyLab)

                let labSession = try #require(controller.sessionsByRoute[.resiliencyLab])
                let labRoot = try #require(controller.host.currentRoot(for: labSession.id))
                let nanBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-lab-nan", in: labRoot))
                labSession.activate(nanBtn.id)

                try await waitUntil {
                    labSession.store.root.flatMap { Self.findText(elementID: "lab-sandbox-scenario", in: $0) } == "scenario: nan"
                }
                #expect(controller.vmlSource(for: .resiliencyLab).contains("NaN"))

                try await renderSession(labSession, controller: controller)
                try await waitUntil {
                    labSession.debugDiagnostics.contains { $0.code == "FYRE-ATTR-001" }
                }
                #expect(
                    labSession.debugDiagnostics.contains { $0.code == "FYRE-ATTR-001" },
                    "Expected FYRE-ATTR-001 from btn-lab-nan, got: \(labSession.debugDiagnostics.map { "[\($0.code ?? $0.category)] \($0.message)" })"
                )

                // Simulating the 404 banner Retry button reloads the static clean route directly on the session;
                // vmlSource(for:) must drop the stale adversarial override once rootNodeID changes.
                labSession.reload()
                try await waitUntil {
                    labSession.store.root.flatMap { Self.findText(elementID: "lab-sandbox-scenario", in: $0) } == "scenario: clean"
                }
                #expect(!controller.vmlSource(for: .resiliencyLab).contains("lab-nan-slider"))
                #expect(controller.vmlSource(for: .resiliencyLab).contains("Clean Baseline"))

                await controller.shutdown()
            }
        }
    }

    @Test("Forms, Buttons/Menus, and Indicators controls synchronize state end-to-end")
    func formsButtonsAndIndicatorsWorkEndToEnd() async throws {
        let controller = ShowcaseController()
        await controller.ensureStartedAndOpen(.buttonsAndMenus)
        await controller.ensureStartedAndOpen(.forms)
        await controller.ensureStartedAndOpen(.indicators)

        // 1. Buttons & Menus
        let btnSession = try #require(controller.sessionsByRoute[.buttonsAndMenus])
        let btnRoot = try #require(controller.host.currentRoot(for: btnSession.id))

        let prominentBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-demo-prominent", in: btnRoot))
        btnSession.activate(prominentBtn.id)
        try await waitUntil {
            btnSession.store.root.flatMap { Self.findText(elementID: "buttons-last-action", in: $0) } == "Tapped .borderedProminent button"
        }

        let boldBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-cg-bold", in: btnRoot))
        let italicBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-cg-italic", in: btnRoot))
        btnSession.activate(boldBtn.id)
        btnSession.activate(italicBtn.id)
        try await waitUntil {
            btnSession.store.root.flatMap { Self.findText(elementID: "buttons-cg-status", in: $0) } == "Bold, Italic"
        }

        let shareMenuBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-menu-share", in: btnRoot))
        btnSession.activate(shareMenuBtn.id)
        try await waitUntil {
            btnSession.store.root.flatMap { Self.findText(elementID: "buttons-menu-status", in: $0) } == "Share selected"
        }

        let disableToggle = try #require(ShowcaseFixtures.findElement(withElementID: "toggle-buttons-disabled", in: btnRoot))
        btnSession.editControl(disableToggle.id, state: .checked(true))
        try await waitUntil {
            btnSession.store.root.flatMap { Self.findAttribute(elementID: "btn-disabled-target", attr: "style", in: $0) }?.contains(".disabled(true)") == true
        }

        // 2. Forms controls
        let formsSession = try #require(controller.sessionsByRoute[.forms])
        let formsRoot = try #require(controller.host.currentRoot(for: formsSession.id))

        let textField = try #require(ShowcaseFixtures.findElement(withElementID: "form-textfield", in: formsRoot))
        formsSession.editControl(textField.id, state: .text(value: "Alice", selectionStart: nil, selectionEnd: nil))
        let secureField = try #require(ShowcaseFixtures.findElement(withElementID: "form-securefield", in: formsRoot))
        formsSession.editControl(secureField.id, state: .text(value: "secret", selectionStart: nil, selectionEnd: nil))
        let textEditor = try #require(ShowcaseFixtures.findElement(withElementID: "form-texteditor", in: formsRoot))
        formsSession.editControl(textEditor.id, state: .text(value: "hello world", selectionStart: nil, selectionEnd: nil))
        let formToggle = try #require(ShowcaseFixtures.findElement(withElementID: "form-toggle", in: formsRoot))
        formsSession.editControl(formToggle.id, state: .checked(false))
        let formSlider = try #require(ShowcaseFixtures.findElement(withElementID: "form-slider", in: formsRoot))
        formsSession.editControl(formSlider.id, state: .numeric(value: 88, min: 0, max: 100, step: 1))
        let formStepper = try #require(ShowcaseFixtures.findElement(withElementID: "form-stepper", in: formsRoot))
        formsSession.editControl(formStepper.id, state: .numeric(value: 7, min: 0, max: 20, step: 1))
        let formPicker = try #require(ShowcaseFixtures.findElement(withElementID: "form-picker", in: formsRoot))
        formsSession.editControl(formPicker.id, state: .selection(values: ["metal"]))
        let formSegPicker = try #require(ShowcaseFixtures.findElement(withElementID: "form-picker-segmented", in: formsRoot))
        formsSession.editControl(formSegPicker.id, state: .selection(values: ["dark"]))
        let formDatePicker = try #require(ShowcaseFixtures.findElement(withElementID: "form-datepicker", in: formsRoot))
        formsSession.editControl(formDatePicker.id, state: .date(iso8601: "2027-01-15T00:00:00Z"))
        let formColorPicker = try #require(ShowcaseFixtures.findElement(withElementID: "form-colorpicker", in: formsRoot))
        formsSession.editControl(formColorPicker.id, state: .color(cssValue: "#FF00AA"))

        try await waitUntil {
            guard let root = formsSession.store.root else { return false }
            return Self.findText(elementID: "sync-textfield", in: root) == "Alice"
                && Self.findText(elementID: "sync-securefield", in: root) == "6 chars"
                && Self.findText(elementID: "sync-texteditor", in: root) == "11 chars"
                && Self.findText(elementID: "sync-toggle", in: root) == "false"
                && Self.findText(elementID: "sync-slider", in: root) == "88"
                && Self.findText(elementID: "sync-stepper", in: root) == "7"
                && Self.findText(elementID: "form-stepper-label", in: root) == "Batch Size: 7"
                && Self.findText(elementID: "sync-picker", in: root) == "metal"
                && Self.findText(elementID: "sync-picker-segmented", in: root) == "dark"
                && Self.findText(elementID: "sync-datepicker", in: root) == "2027-01-15T00:00:00Z"
                && Self.findText(elementID: "sync-colorpicker", in: root) == "#FF00AA"
        }

        // 3. Indicators
        let indSession = try #require(controller.sessionsByRoute[.indicators])
        let indRoot = try #require(controller.host.currentRoot(for: indSession.id))

        let progPlusBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-prog-plus", in: indRoot))
        indSession.activate(progPlusBtn.id)
        try await waitUntil {
            indSession.store.root.flatMap { Self.findText(elementID: "ind-progress-label", in: $0) } == "80%"
                && indSession.store.root.flatMap { Self.findAttribute(elementID: "ind-progress", attr: "value", in: $0) } == "0.80"
        }

        let progCompleteBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-prog-complete", in: indRoot))
        indSession.activate(progCompleteBtn.id)
        try await waitUntil {
            indSession.store.root.flatMap { Self.findText(elementID: "ind-progress-label", in: $0) } == "100%"
        }

        let retryBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-ind-retry", in: indRoot))
        indSession.activate(retryBtn.id)
        try await waitUntil {
            indSession.store.root.flatMap { Self.findText(elementID: "ind-retry-status", in: $0) } == "Attempted 1 retry - still offline"
        }

        let gaugeSlider = try #require(ShowcaseFixtures.findElement(withElementID: "ind-gauge-slider", in: indRoot))
        indSession.editControl(gaugeSlider.id, state: .numeric(value: 55, min: 0, max: 100, step: 1))
        try await waitUntil {
            indSession.store.root.flatMap { Self.findText(elementID: "ind-gauge-val-1", in: $0) } == "55"
                && indSession.store.root.flatMap { Self.findAttribute(elementID: "ind-gauge-linear", attr: "value", in: $0) } == "55"
        }

        await controller.shutdown()
    }

    @Test("Collections filter clears hidden selected row and TV catalog card selection updates live pill")
    func collectionsFilterAndTVCatalogSelectionWork() async throws {
        let controller = ShowcaseController()
        await controller.ensureStartedAndOpen(.collections)

        let colSession = try #require(controller.sessionsByRoute[.collections])
        let initialRoot = try #require(controller.host.currentRoot(for: colSession.id))

        // Select a shipped row in Table
        let table = try #require(ShowcaseFixtures.findElement(withElementID: "col-table", in: initialRoot))
        colSession.editControl(table.id, state: .selection(values: ["row-table"]))
        try await waitUntil {
            colSession.store.root.flatMap { Self.findText(elementID: "col-table-selection", in: $0) } == "Selected: row-table"
        }

        // Filtering to "shipped" keeps "row-table" selected because it remains visible
        let shippedBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-col-filter-shipped", in: initialRoot))
        colSession.activate(shippedBtn.id)
        try await waitUntil {
            colSession.store.root.flatMap { Self.findText(elementID: "col-filter-count", in: $0) } == "4 shown"
        }
        #expect(colSession.store.root.flatMap { Self.findText(elementID: "col-table-selection", in: $0) } == "Selected: row-table")

        // Filtering to "next" hides "row-table" and must clear the selection readout
        let shippedRoot = try #require(controller.host.currentRoot(for: colSession.id))
        let nextBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-col-filter-next", in: shippedRoot))
        colSession.activate(nextBtn.id)
        try await waitUntil {
            colSession.store.root.flatMap { Self.findText(elementID: "col-filter-count", in: $0) } == "2 shown"
        }
        #expect(colSession.store.root.flatMap { Self.findText(elementID: "col-table-selection", in: $0) } == "Selected: None")

        // TV catalog card selection (`btn-tv-col-select-*`) updates the live selection pill
        let tvCommit = try #require(
            controller.host.loadVML(
                ShowcaseFixtures.tvCollectionsVML,
                into: colSession.id,
                url: ShowcaseRoute.collections.url,
                presentationHint: .replace
            )
        )
        try await waitUntil {
            colSession.store.lastSequence >= tvCommit.sequence
        }

        let tvRoot = try #require(controller.host.currentRoot(for: colSession.id))
        let tvSelectBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-tv-col-select-row-table", in: tvRoot))
        colSession.activate(tvSelectBtn.id)
        try await waitUntil {
            colSession.store.root.flatMap { Self.findText(elementID: "col-table-selection", in: $0) } == "Selected: row-table"
        }

        // Switching to "next" clears the TV-selected shipped item as well
        let tvNextBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-col-filter-next", in: tvRoot))
        colSession.activate(tvNextBtn.id)
        try await waitUntil {
            colSession.store.root.flatMap { Self.findText(elementID: "col-filter-count", in: $0) } == "2 shown"
                && colSession.store.root.flatMap { Self.findText(elementID: "col-table-selection", in: $0) } == "Selected: None"
        }

        await controller.shutdown()
    }

    @Test("Navigation stack, modal sheet, and real dialog response callbacks update live status")
    func navigationAndDialogResponsesWorkEndToEnd() async throws {
        let controller = ShowcaseController()
        await controller.ensureStartedAndOpen(.navigation)

        let navSession = try #require(controller.sessionsByRoute[.navigation])

        // Push /detail/1 -> /detail/2 -> popToRoot
        let root0 = try #require(controller.host.currentRoot(for: navSession.id))
        let detail1Btn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-nav-detail-1", in: root0))
        navSession.activate(detail1Btn.id)
        try await waitUntil { navSession.navigation.path.count == 1 }

        let root1 = try #require(controller.host.currentRoot(for: navSession.id))
        let detail2Btn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-nav-detail-2", in: root1))
        navSession.activate(detail2Btn.id)
        try await waitUntil { navSession.navigation.path.count == 2 }

        let root2 = try #require(controller.host.currentRoot(for: navSession.id))
        let popRootBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-nav-pop-root", in: root2))
        navSession.activate(popRootBtn.id)
        try await waitUntil { navSession.navigation.path.isEmpty }

        // Present modal sheet and dismiss back to root
        let rootAfterPop = try #require(controller.host.currentRoot(for: navSession.id))
        let sheetBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-nav-sheet", in: rootAfterPop))
        navSession.activate(sheetBtn.id)
        try await waitUntil { navSession.navigation.activeSheet != nil }

        let sheetRoot = try #require(controller.host.currentRoot(for: navSession.id))
        let dismissBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-nav-dismiss-sheet", in: sheetRoot))
        navSession.activate(dismissBtn.id)
        try await waitUntil {
            navSession.navigation.activeSheet == nil
                && navSession.store.root.flatMap { Self.findNode(elementID: "btn-dialog-prompt", in: $0) } != nil
        }

        // Prompt dialog -> accepted with text
        let navRoot = try #require(controller.host.currentRoot(for: navSession.id))
        let promptBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-dialog-prompt", in: navRoot))
        navSession.activate(promptBtn.id)
        try await waitUntil { navSession.activeDialog != nil }
        navSession.respondToDialog(.accepted(text: "Rocket"))
        try await waitUntil {
            navSession.store.root.flatMap { Self.findText(elementID: "nav-dialog-status", in: $0) }?.contains("accepted: Rocket") == true
        }

        // Confirm dialog -> dismissed
        let confirmBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-dialog-confirm", in: navRoot))
        navSession.activate(confirmBtn.id)
        try await waitUntil { navSession.activeDialog != nil }
        navSession.respondToDialog(.dismissed)
        try await waitUntil {
            navSession.store.root.flatMap { Self.findText(elementID: "nav-dialog-status", in: $0) }?.contains("dismissed") == true
        }

        // Alert dialog -> accepted
        let alertBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-dialog-alert", in: navRoot))
        navSession.activate(alertBtn.id)
        try await waitUntil { navSession.activeDialog != nil }
        navSession.respondToDialog(.accepted(text: nil))
        try await waitUntil {
            navSession.store.root.flatMap { Self.findText(elementID: "nav-dialog-status", in: $0) }?.contains("accepted") == true
        }

        await controller.shutdown()
    }

    @Test("reloadActiveRoute cancels in-flight benchmark and resets route state cleanly")
    func reloadActiveRouteCancelsInFlightBenchmark() async throws {
        let controller = ShowcaseController()
        await controller.ensureStartedAndOpen(.benchmark)
        await controller.ensureStartedAndOpen(.counter)

        // Start a long benchmark series and cancel it mid-flight via reloadActiveRoute()
        controller.selectedRoute = .benchmark
        let benchSession = try #require(controller.sessionsByRoute[.benchmark])
        let benchmarkRunner = Task { @MainActor in
            await controller.runBenchmarkBursts(count: 200, tabID: benchSession.id, session: benchSession)
        }

        let preReloadRootID = benchSession.store.root?.id
        try await waitUntil { controller.isRunningBenchmark || controller.benchmarkBurstCount > 0 }
        controller.reloadActiveRoute()
        await benchmarkRunner.value

        #expect(controller.isRunningBenchmark == false)
        #expect(controller.benchmarkBurstCount == 0)
        #expect(controller.benchmarkSamplesMs.isEmpty)
        #expect(controller.benchmarkP50Ms == nil)
        #expect(controller.benchmarkP95Ms == nil)

        // Wait for reload commit to actually replace the benchmark document root before starting the next burst
        try await waitUntil {
            benchSession.store.root?.id != preReloadRootID
                && benchSession.store.root.flatMap { Self.findText(elementID: "bench-hud-runs", in: $0) } == "0"
        }
        await controller.runBenchmarkBursts(count: 1, tabID: benchSession.id, session: benchSession)
        #expect(controller.benchmarkBurstCount == 1)
        #expect(controller.benchmarkP50Ms != nil)

        let benchRoot = try #require(controller.host.currentRoot(for: benchSession.id))
        let resetBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-benchmark-reset", in: benchRoot))
        benchSession.activate(resetBtn.id)
        try await waitUntil {
            controller.benchmarkBurstCount == 0
                && controller.benchmarkSamplesMs.isEmpty
                && controller.benchmarkP50Ms == nil
                && controller.benchmarkP95Ms == nil
        }

        // Counter route reload resets state back to 0
        controller.selectedRoute = .counter
        let counterSession = try #require(controller.sessionsByRoute[.counter])
        let counterRoot = try #require(controller.host.currentRoot(for: counterSession.id))
        let incBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-counter-increment", in: counterRoot))
        counterSession.activate(incBtn.id)
        try await waitUntil {
            counterSession.store.root.flatMap { Self.findText(elementID: "counter-value", in: $0) } == "1"
        }
        controller.reloadActiveRoute()
        try await waitUntil {
            counterSession.store.root.flatMap { Self.findText(elementID: "counter-value", in: $0) } == "0"
        }

        await controller.shutdown()
    }

    @Test("Concurrent startup and route opening coalesce cleanly with zero duplicate tabs, and shutdown tears down everything")
    func concurrentStartupCoalescesAndShutdownCleansUp() async throws {
        let controller = ShowcaseController()

        async let openAll: Void = controller.ensureStartedAndOpenAll()
        async let openBenchmarkA: Void = controller.ensureStartedAndOpen(.benchmark)
        async let openBenchmarkB: Void = controller.ensureStartedAndOpen(.benchmark)
        async let openNavigation: Void = controller.ensureStartedAndOpen(.navigation)
        async let openCounter: Void = controller.ensureStartedAndOpen(.counter)
        _ = await (openAll, openBenchmarkA, openBenchmarkB, openNavigation, openCounter)

        #expect(controller.startupError == nil)
        #expect(controller.sessionsByRoute.count == ShowcaseRoute.allCases.count)

        let openedTabIDs = Set(controller.sessionsByRoute.values.map(\.id))
        let expectedTabIDs = Set(1...UInt64(ShowcaseRoute.allCases.count))
        #expect(
            openedTabIDs == expectedTabIDs,
            "Expected exactly 1 tab per route (IDs 1...\(ShowcaseRoute.allCases.count)), got \(openedTabIDs.sorted())"
        )
        #expect(controller.engine.session(for: UInt64(ShowcaseRoute.allCases.count) + 1) == nil)

        await controller.shutdown()

        #expect(controller.sessionsByRoute.isEmpty)
        #expect(controller.engine.isStarted == false)
        #expect(controller.isRunningBenchmark == false)
        for tabID in openedTabIDs {
            #expect(controller.engine.session(for: tabID) == nil)
            #expect(controller.host.currentRoot(for: tabID) == nil)
        }
    }

    @Test("ShowcaseController shutdown -> restart recovery re-registers input and dialog handlers cleanly (P0-16)")
    func showcaseControllerShutdownAndRestartRecovery() async throws {
        #expect(ShowcaseController.routeFromArguments(["FyrePreviewApp", "--route=/forms"]) == .forms)
        #expect(ShowcaseController.routeFromArguments(["FyrePreviewApp", "--route", "navigation"]) == .navigation)

        let controller = ShowcaseController()
        controller.selectedRoute = .counter
        await controller.ensureStartedAndOpenActive()

        // 1. Verify counter input works before shutdown.
        let initialCounterSession = try #require(controller.sessionsByRoute[.counter])
        let initialCounterRoot = try #require(controller.host.currentRoot(for: initialCounterSession.id))
        let incBtnBefore = try #require(ShowcaseFixtures.findElement(withElementID: "btn-counter-increment", in: initialCounterRoot))
        initialCounterSession.activate(incBtnBefore.id)
        try await waitUntil {
            initialCounterSession.store.root.flatMap { Self.findText(elementID: "counter-value", in: $0) } == "1"
        }

        // 2. Shut down the controller (clears LocalVMLMockHost inputHandlers and dialogResponseHandlers).
        await controller.shutdown()
        #expect(controller.engine.isStarted == false)
        #expect(controller.sessionsByRoute.isEmpty)

        // 3. Restart via ensureStartedAndOpenActive() and verify inputs still work!
        await controller.ensureStartedAndOpenActive()
        #expect(controller.startupError == nil)
        #expect(controller.engine.isStarted == true)

        let restartedCounterSession = try #require(controller.sessionsByRoute[.counter])
        let restartedCounterRoot = try #require(controller.host.currentRoot(for: restartedCounterSession.id))
        let addTenBtnAfter = try #require(ShowcaseFixtures.findElement(withElementID: "btn-counter-add-ten", in: restartedCounterRoot))
        restartedCounterSession.activate(addTenBtnAfter.id)
        try await waitUntil {
            let text = restartedCounterSession.store.root.flatMap { Self.findText(elementID: "counter-value", in: $0) }
            return text != nil && text != "0" && text != "1"
        }

        // 4. Open .navigation after restart and verify dialog responses STILL reach ShowcaseController!
        await controller.ensureStartedAndOpen(.navigation)
        let navSession = try #require(controller.sessionsByRoute[.navigation])
        let navRoot = try #require(controller.host.currentRoot(for: navSession.id))
        let promptBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-dialog-prompt", in: navRoot))
        navSession.activate(promptBtn.id)
        try await waitUntil { navSession.activeDialog != nil }
        navSession.respondToDialog(.accepted(text: "Restarted"))
        try await waitUntil {
            navSession.store.root.flatMap { Self.findText(elementID: "nav-dialog-status", in: $0) }?.contains("accepted: Restarted") == true
        }

        await controller.shutdown()
    }

    @Test("ShowcaseRootView mounts, renders active route cleanly, and switches routes without diagnostics (P3-16)")
    func showcaseRootViewSmokeRendering() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation {
                let controller = ShowcaseController()
                controller.selectedRoute = .counter
                await controller.ensureStartedAndOpenActive()

                let rootView = ShowcaseRootView(controller: controller)
                    .frame(width: 960, height: 700)

                #if os(macOS)
                let app = NSApplication.shared
                app.setActivationPolicy(.accessory)
                app.finishLaunching()
                let window = NSWindow(
                    contentRect: NSRect(x: -2000, y: -2000, width: 960, height: 700),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                let hosting = NSHostingView(rootView: rootView)
                hosting.frame = NSRect(x: 0, y: 0, width: 960, height: 700)
                window.contentView = hosting
                window.makeKeyAndOrderFront(nil)
                window.displayIfNeeded()
                hosting.layoutSubtreeIfNeeded()
                for _ in 0..<10 {
                    pumpMainRunLoop(seconds: 0.015)
                    try? await Task.sleep(for: .milliseconds(15))
                }
                #elseif canImport(UIKit)
                let host = UIHostingController(rootView: rootView)
                host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(50))
                #else
                let renderer = ImageRenderer(content: rootView)
                #expect(renderer.cgImage != nil)
                #endif

                let activeSession = try #require(controller.activeSession)
                #expect(controller.startupError == nil)
                #expect(activeSession.store.root != nil)
                // Only the active route opens at startup — never eagerly pre-open unvisited routes.
                #expect(controller.sessionsByRoute.count == 1)
                #expect(controller.displayedRoute == .counter)
                #expect(controller.displayedSession === activeSession)
                #expect(
                    activeSession.debugDiagnostics.isEmpty,
                    "ShowcaseRootView emitted diagnostics: \(activeSession.debugDiagnostics.map(\.message))"
                )

                // Switch active route on demand: displayedSession retains the previous session
                // synchronously (zero blank/spinner frame) until the new route commits.
                controller.selectRoute(.typography)
                #expect(controller.selectedRoute == .typography)
                #expect(controller.displayedSession === activeSession)
                #if os(macOS)
                for _ in 0..<12 {
                    pumpMainRunLoop(seconds: 0.015)
                    try? await Task.sleep(for: .milliseconds(15))
                }
                #endif
                try await waitUntil {
                    controller.sessionsByRoute[.typography]?.store.root != nil
                }
                #expect(controller.sessionsByRoute.count == 2)
                #expect(controller.displayedRoute == .typography)
                #expect(controller.displayedSession === controller.sessionsByRoute[.typography])
                #expect(controller.sessionsByRoute[.typography]?.debugDiagnostics.isEmpty == true)

                #if os(macOS)
                window.contentView = nil
                window.orderOut(nil)
                #endif
                await controller.shutdown()
            }
        }
    }

    @Test("Lifecycle & PWA showcase exercises Tier 1 remote <head>, offline PWA cache, HTTP 503, Tier 3 cold offline install, and auto-online restore")
    func lifecycleAndPWAShowcaseFlowWorksEndToEnd() async throws {
        let controller = ShowcaseController()
        defer {
            controller.clearLifecycleHeadCache()
        }

        // 1. Open .lifecycleAndPWA online -> extracts live <head> templates (Tier 1)
        controller.selectRoute(.lifecycleAndPWA)
        await controller.ensureStartedAndOpen(.lifecycleAndPWA)

        let session = try #require(controller.sessionsByRoute[.lifecycleAndPWA])
        try await waitUntil {
            session.hasRenderedBody
                && session.connectionState == .connected
                && controller.activeLifecycleTemplateTierLabel == "Remote <head> (Tier 1)"
        }
        #expect(controller.activeLifecycleTemplateTierLabel == "Remote <head> (Tier 1)")
        #expect(controller.activeLifecycleConnectionStateLabel == "Connected")

        // 2. Interactive counter increments via btn-lifecycle-increment
        let root = try #require(controller.host.currentRoot(for: session.id))
        let incBtn = try #require(ShowcaseFixtures.findElement(withElementID: "btn-lifecycle-increment", in: root))
        session.activate(incBtn.id)
        try await waitUntil {
            session.store.root.flatMap { Self.findText(elementID: "lifecycle-counter-value", in: $0) } == "1"
        }

        // 3. Toggle offline -> /lifecycle/cached stays .connected (PWA cache hit),
        //    /lifecycle/uncached transitions to .disconnected while preserving hasRenderedBody == true
        controller.setLifecycleOffline(true)
        #expect(controller.isLifecycleOfflineSimulated == true)
        #expect(controller.reachability.isConnected == false)
        #expect(controller.activeLifecycleConnectionStateLabel == "Connected (PWA Offline)")

        let cachedURL = ShowcaseFixtures.previewURL(path: ShowcaseFixtures.lifecycleCachedPath)
        session.navigate(to: cachedURL)
        try await waitUntil {
            session.navigation.path.last?.url.path == ShowcaseFixtures.lifecycleCachedPath
                || session.navigation.rootEntry?.url.path == ShowcaseFixtures.lifecycleCachedPath
        }
        #expect(session.connectionState == .connected)
        #expect(session.hasRenderedBody == true)

        let uncachedURL = ShowcaseFixtures.previewURL(path: ShowcaseFixtures.lifecycleUncachedPath)
        session.navigate(to: uncachedURL)
        try await waitUntil {
            if case .disconnected = session.connectionState {
                return true
            }
            return false
        }
        #expect(session.hasRenderedBody == true)
        #expect(controller.activeLifecycleConnectionStateLabel == "Disconnected")

        // 4. triggerLifecycleHTTPError() transitions to .error with statusCode == 503
        controller.triggerLifecycleHTTPError()
        try await waitUntil {
            if case let .error(failure) = session.connectionState {
                return failure.statusCode == 503
            }
            return false
        }
        if case let .error(failure) = session.connectionState {
            #expect(failure.statusCode == 503)
        } else {
            Issue.record("Expected .error with statusCode 503, got \(session.connectionState)")
        }
        #expect(controller.activeLifecycleConnectionStateLabel == "HTTP 503")

        // 5. restoreLifecycleConnected() recovers .connected while preserving rendered body
        await controller.restoreLifecycleConnected()
        try await waitUntil {
            session.connectionState == .connected && session.lastNavigationFailure == nil
        }
        #expect(controller.isLifecycleOfflineSimulated == false)
        #expect(session.hasRenderedBody == true)

        // 6. simulateLifecycleFreshOfflineInstall() clears cache, opens offline, resolves Tier 3 App-Bundled
        await controller.simulateLifecycleFreshOfflineInstall()
        let freshSession = try #require(controller.sessionsByRoute[.lifecycleAndPWA])
        #expect(freshSession.id != session.id)
        #expect(controller.isLifecycleOfflineSimulated == true)
        #expect(freshSession.hasRenderedBody == false)
        try await waitUntil {
            freshSession.lastNavigationFailure != nil && freshSession.connectionState != .launch
        }
        if case .disconnected = freshSession.connectionState {
            // Expected offline cold-start disconnected state.
        } else {
            Issue.record("Expected cold offline install to enter .disconnected, got \(freshSession.connectionState)")
        }
        #expect(controller.activeLifecycleTemplateTierLabel == "App-Bundled (Tier 3)")

        // 7. Switching away to .counter automatically restores online mode
        controller.selectRoute(.counter)
        #expect(controller.selectedRoute == .counter)
        #expect(controller.isLifecycleOfflineSimulated == false)
        #expect(controller.host.isSimulatedOffline == false)
        #expect(controller.reachability.isConnected == true)
        try await waitUntil {
            controller.sessionsByRoute[.counter]?.store.root != nil
        }

        controller.clearLifecycleHeadCache()
        await controller.engine.lifecycleTemplates.flushPersistence()
        await controller.shutdown()
    }

    @Test("View Style Sheets (VSS) showcase resolves real .vss stylesheets and applies incremental interned updates with zero diagnostics")
    func vssStylesheetsShowcaseWorksEndToEnd() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation {
                let controller = ShowcaseController()
                controller.selectRoute(.vssStylesheets)
                await controller.ensureStartedAndOpen(.vssStylesheets)

                let session = try #require(controller.sessionsByRoute[.vssStylesheets])
                let initialRoot = try #require(session.store.root)
                let initialRootID = initialRoot.id

                // Initial VSS resolution populates non-nil resolvedStyleStatements across styled nodes.
                let liveCard = try #require(Self.findNode(elementID: "vss-live-card", in: initialRoot))
                let initialCardStyles = try #require(liveCard.resolvedStyleStatements)
                #expect(initialCardStyles.contains("padding(16)"))
                #expect(initialCardStyles.contains { $0.contains("cornerRadius: 16") })
                #expect(initialCardStyles.contains { $0.contains("#4f46e5") })

                let headingNode = try #require(Self.findNode(elementID: "vss-live-heading", in: initialRoot))
                let headingStyles = try #require(headingNode.resolvedStyleStatements)
                #expect(headingStyles.contains { $0.contains("VSSEditorial") })
                #expect(headingStyles.contains { $0.contains("#4f46e5") })

                let inlineBadge = try #require(Self.findNode(elementID: "vss-inline-badge", in: initialRoot))
                let inlineBadgeStyles = try #require(inlineBadge.resolvedStyleStatements)
                #expect(inlineBadgeStyles.contains { $0.contains("#4f46e5") && $0.contains(".capsule") })

                let mergedDemo = try #require(Self.findNode(elementID: "vss-merged-demo", in: initialRoot))
                let mergedStyles = try #require(mergedDemo.resolvedStyleStatements)
                #expect(mergedStyles.contains("padding(10)"))
                #expect(mergedStyles.contains("bold()"))
                #expect(mergedStyles.contains("italic()"))

                let glassCard = try #require(Self.findNode(elementID: "vss-glass-card", in: initialRoot))
                let glassStyles = try #require(glassCard.resolvedStyleStatements)
                #expect(glassStyles.contains { $0.contains("glassEffect(") || $0.contains(".regularMaterial") })

                // Initial render emits zero warning/error diagnostics.
                try await renderSession(session, controller: controller)
                #expect(
                    session.debugDiagnostics.isEmpty,
                    "VSS showcase initial render emitted diagnostics: \(session.debugDiagnostics.map { "[\($0.code ?? $0.category)] \($0.message)" })"
                )

                let hostRoot = try #require(controller.host.currentRoot(for: session.id))
                let compactBtn = try #require(ShowcaseFixtures.findElement(withElementID: "vss-toggle-compact", in: hostRoot))
                let highlightBtn = try #require(ShowcaseFixtures.findElement(withElementID: "vss-toggle-highlight", in: hostRoot))
                let resetBtn = try #require(ShowcaseFixtures.findElement(withElementID: "vss-toggle-reset", in: hostRoot))
                let themeBtn = try #require(ShowcaseFixtures.findElement(withElementID: "vss-cycle-theme", in: hostRoot))
                let padBtn = try #require(ShowcaseFixtures.findElement(withElementID: "vss-cycle-pad", in: hostRoot))

                // 1. Toggle .compact -> padding(8) and cornerRadius: 10
                session.activate(compactBtn.id)
                try await waitUntil {
                    guard let styles = Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements else {
                        return false
                    }
                    return styles.contains("padding(8)") && styles.contains { $0.contains("cornerRadius: 10") }
                }
                #expect(session.store.root?.id == initialRootID)

                // 2. Toggle .highlighted -> adds overlay(...)
                session.activate(highlightBtn.id)
                try await waitUntil {
                    Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements?
                        .contains { $0.hasPrefix("overlay(") } == true
                }
                #expect(session.store.root?.id == initialRootID)

                // 3. Toggle .vss-unstyled -> @layer utilities reset; clears lower layers down to ["padding(10)"]
                session.activate(resetBtn.id)
                try await waitUntil {
                    Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements == ["padding(10)"]
                }
                #expect(session.store.root?.id == initialRootID)

                // 4. Cycle theme -> .ocean (#0ea5e9) updates card and inherited inline badge token
                session.activate(themeBtn.id)
                try await waitUntil {
                    let cardHasOcean = Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements?
                        .contains { $0.contains("#0ea5e9") } == true
                    let badgeHasOcean = Self.findNode(elementID: "vss-inline-badge", in: initialRoot)?.resolvedStyleStatements?
                        .contains { $0.contains("#0ea5e9") } == true
                    return cardHasOcean && badgeHasOcean
                }
                #expect(session.store.root?.id == initialRootID)

                // 5. Cycle data-pad -> 16 -> 24 -> 10 via live attr() reactivity
                session.activate(padBtn.id)
                try await waitUntil {
                    Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements?
                        .contains("padding(24)") == true
                }
                session.activate(padBtn.id)
                try await waitUntil {
                    Self.findNode(elementID: "vss-live-card", in: initialRoot)?.resolvedStyleStatements?
                        .contains("padding(10)") == true
                        && Self.findAttribute(elementID: "vss-live-card", attr: "data-pad", in: initialRoot) == "10"
                }
                #expect(session.store.root?.id == initialRootID)

                // Post-interaction render also emits zero diagnostics.
                try await renderSession(session, controller: controller)
                #expect(
                    session.debugDiagnostics.isEmpty,
                    "VSS showcase emitted diagnostics after interactive mutations: \(session.debugDiagnostics.map { "[\($0.code ?? $0.category)] \($0.message)" })"
                )

                // Verify shared stylesheet compiles with zero VSS diagnostics and adapts tokens for dark, watchOS, and tvOS.
                let compiled = LocalVSSEngine.compile(
                    sources: [
                        VSSStylesheetSource(
                            vss: ShowcaseFixtures.vssShowcaseStylesheet,
                            url: URL(string: ShowcaseFixtures.vssShowcaseStylesheetPath),
                            contentType: "text/swiftui+vss"
                        ),
                    ],
                    activeDialect: "swiftui",
                    importLoader: { url in
                        if url.path == ShowcaseFixtures.vssTokensStylesheetPath {
                            return .loaded(vss: ShowcaseFixtures.vssTokensStylesheet, contentType: "text/vss")
                        }
                        return .failed(message: "Unexpected import \(url.absoluteString)")
                    }
                )
                #expect(compiled.diagnostics.isEmpty, "Unexpected VSS compile diagnostics: \(compiled.diagnostics)")
                #expect(compiled.fontFaces.contains { $0.payload.descriptor.family == "VSSEditorial" })

                var tvNextID: FyreNodeID = 1
                let tvRoot = try LocalVMLParser.parse(ShowcaseFixtures.tvVSSStylesheetsVML, startingNodeID: &tvNextID)
                let tvResolution = LocalVSSEngine.resolve(
                    root: tvRoot,
                    compiled: compiled,
                    profile: FyreClientProfile(target: .tvos, osVersion: "18.0", colorScheme: .dark),
                    capabilities: controller.engine.registry.makeDialectCapabilities()
                )
                #expect(tvResolution.diagnostics.isEmpty, "Unexpected tvOS VSS resolution diagnostics: \(tvResolution.diagnostics)")
                let tvHeading = try #require(ShowcaseFixtures.findElement(withElementID: "vss-live-heading", in: tvRoot))
                let tvHeadingStyles = try #require(tvResolution.statementsByNodeID[tvHeading.id] ?? nil)
                #expect(tvHeadingStyles.contains { $0.contains("size: 34") && $0.contains("VSSEditorial") })
                #expect(tvHeadingStyles.contains { $0.contains("#818cf8") })

                var watchNextID: FyreNodeID = 1
                let watchRoot = try LocalVMLParser.parse(ShowcaseFixtures.watchVSSStylesheetsVML, startingNodeID: &watchNextID)
                let watchResolution = LocalVSSEngine.resolve(
                    root: watchRoot,
                    compiled: compiled,
                    profile: FyreClientProfile(target: .watchos, osVersion: "11.0", colorScheme: .dark),
                    capabilities: controller.engine.registry.makeDialectCapabilities()
                )
                #expect(watchResolution.diagnostics.isEmpty, "Unexpected watchOS VSS resolution diagnostics: \(watchResolution.diagnostics)")
                let watchHeading = try #require(ShowcaseFixtures.findElement(withElementID: "vss-live-heading", in: watchRoot))
                let watchHeadingStyles = try #require(watchResolution.statementsByNodeID[watchHeading.id] ?? nil)
                #expect(watchHeadingStyles.contains { $0.contains("size: 17") && $0.contains("VSSEditorial") })

                await controller.shutdown()
            }
        }
    }

    // MARK: - Helpers

    private func pumpMainRunLoop(seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
    }

    private func renderSession(_ session: FyreTabSession, controller: ShowcaseController) async throws {
        let view = FyreView(session: session)
            .environment(controller.engine)
            .environment(controller.engine.modifierParser)
            .environment(\.fyreContext, FyreRenderContext(session: session, engine: controller.engine))
            .frame(width: 600, height: 780)

        #if os(macOS)
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 820),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 600, height: 780)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(40))
        #elseif canImport(UIKit)
        let host = UIHostingController(rootView: view)
        host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(40))
        #endif

        await Task.yield()
    }

    private static func findNode(elementID: String, in node: FyreNode) -> FyreNode? {
        if node.attributes["id"] == elementID {
            return node
        }
        for child in node.children {
            if let match = findNode(elementID: elementID, in: child) {
                return match
            }
        }
        return nil
    }

    private static func findText(elementID: String, in root: FyreNode) -> String? {
        findNode(elementID: elementID, in: root)?.textContent
    }

    private static func findAttribute(elementID: String, attr: String, in root: FyreNode) -> String? {
        findNode(elementID: elementID, in: root)?.attributes[attr]
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now >= deadline {
                Issue.record("Timed out waiting for condition")
                return
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
