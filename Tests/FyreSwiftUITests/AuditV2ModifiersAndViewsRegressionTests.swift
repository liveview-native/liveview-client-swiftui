#if os(macOS)
import AppKit
#endif
import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Isolated Environment Probes

@MainActor
private final class DynamicListActionsRecorder {
    var captured: FyreDynamicListActions?
    var didRenderContent: Bool = false
}

private struct DynamicListActionsProbeView: View {
    let recorder: DynamicListActionsRecorder
    @Environment(\.fyreDynamicListActions) private var actions

    var body: some View {
        let _ = {
            recorder.captured = actions
            recorder.didRenderContent = true
        }()
        SwiftUI.Text("List Row Content")
    }
}

@MainActor
private final class NamespaceProbeRecorder {
    var envNamespace: Namespace.ID?
    var contextNamespace: Namespace.ID?
    var keyedNamespace: Namespace.ID?
}

private struct NamespaceProbeView: View {
    let key: String
    let recorder: NamespaceProbeRecorder

    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.namespaces) private var namespaces

    var body: some View {
        let _ = {
            recorder.envNamespace = fyreNamespace
            recorder.contextNamespace = fyreContext.namespace
            recorder.keyedNamespace = namespaces[key]
        }()
        SwiftUI.Color.clear.frame(width: 10, height: 10)
    }
}

// MARK: - V2 Audit Regression Suite

@Suite("Audit V2 Modifiers, Parser, Registry & Views Regression Tests")
@MainActor
struct AuditV2ModifiersAndViewsRegressionTests {

    private func makeStandardParser(maxCacheEntries: Int = ModifierParser.maxCacheEntries) -> ModifierParser {
        ModifierParser(registry: .standard(), maxCacheEntries: maxCacheEntries)
    }

    private func renderHostedView<V: View>(_ view: V, size: CGSize) async {
        #if os(macOS)
        await TestGlobalStateGate.withMainHostWindowIsolation {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: size.width, height: size.height),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            func spinOnce() {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            for _ in 0..<3 {
                spinOnce()
                await Task.yield()
            }
            window.contentView = nil
            window.orderOut(nil)
        }
        #else
        let renderer = ImageRenderer(content: view)
        #expect(renderer.cgImage != nil)
        #endif
    }

    private func captureDiagnostics(
        during body: @MainActor () throws -> Void
    ) async rethrows -> [FyreDiagnosticEvent] {
        try await TestGlobalStateGate.withDiagnosticsIsolation(
            minimumSeverity: .warning,
            resetDeduplication: true
        ) {
            var captured: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                captured.append(event)
            }
            defer { FyreDiagnostics.removeObserver(token) }
            try body()
            await Task.yield()
            await Task.yield()
            return captured
        }
    }

    /// Dynamically extracts every registered modifier base name (view, text, image, shape)
    /// from `FyreElementRegistry` using Swift reflection so fuzz tests automatically cover
    /// every built-in modifier registered on the current platform.
    private static func allRegisteredModifierNames(in registry: FyreElementRegistry) -> [String] {
        let tableLabels: Set<String> = [
            "viewModifiers",
            "textModifiers",
            "imageModifiers",
            "shapeModifiers",
        ]
        var names: Set<String> = []
        for property in Mirror(reflecting: registry).children {
            guard let label = property.label, tableLabels.contains(label) else { continue }
            for entry in Mirror(reflecting: property.value).children {
                if let key = Mirror(reflecting: entry.value).children.first?.value as? String {
                    names.insert(key)
                }
            }
        }
        return names.sorted()
    }

    // MARK: - P0-1: Lexer Termination on Keycap Emoji & Combining Marks

    @Test("P0-1: Lexer terminates immediately on keycap emoji and digit+combining-mark inputs with clean failure")
    func p0_1_lexerTerminatesImmediatelyOnCombiningDigits() {
        let parser = makeStandardParser()
        let adversarialInputs = [
            "padding(1️⃣)",
            "padding(0\u{0301})",
            "padding(5\u{FE0F})",
            "padding(0o1\u{0301})",
        ]

        let clock = ContinuousClock()
        for input in adversarialInputs {
            let start = clock.now
            let result = ModifierSyntaxParser.parseChains(from: input)
            let parsed = parser.parse(input)
            let elapsed = start.duration(to: clock.now)

            #expect(elapsed < .milliseconds(500), "Lexer stalled on '\(input)' (\(elapsed))")
            #expect(result.calls.isEmpty, "Combining-mark numeric argument must not succeed for '\(input)'")
            #expect(result.issues.contains { $0.code == "FYRE-MOD-004" }, "Expected FYRE-MOD-004 for '\(input)'")
            #expect(parsed.hasIssues, "Expected parse issues for '\(input)'")
            #expect(parsed.allAsViewModifiers.modifiers.isEmpty, "Expected no resolved view modifier for '\(input)'")
        }
    }

    // MARK: - P0-2: O(n) Linear Lexing on Repeated '#' Runs

    @Test("P0-2: 32,768 repeated '#' characters parse in linear time (< 500ms)")
    func p0_2_repeatedHashRunParsesInLinearTime() {
        let parser = makeStandardParser()
        let input = String(repeating: "#", count: 32_768)

        let clock = ContinuousClock()
        let start = clock.now
        let chains = ModifierSyntaxParser.parseChains(from: input)
        let parsed = parser.parse(input)
        let elapsed = start.duration(to: clock.now)

        #expect(elapsed < .milliseconds(500), "Repeated '#' lexing regressed to quadratic time (\(elapsed))")
        #expect(chains.calls.isEmpty)
        #expect(chains.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(parsed.modifiers.isEmpty)
        #expect(parsed.hasIssues)
    }

    // MARK: - P0-11: FyreTextDraftState Server Rollbacks & Pending Focus Guard

    @Test("P0-11: FyreTextDraftState accepts server rollbacks and clears after >32 rapid local edits")
    func p0_11_textDraftStateAcceptsServerRollbacksAfterManyLocalEdits() {
        var state = FyreTextDraftState()
        state.syncFromAuthoritative("", serverSyncRevision: 0)

        // Simulate 48 rapid local edits (> 32) with synchronous optimistic controlState mirroring
        // at unchanged serverSyncRevision = 0.
        var previous = ""
        for i in 1...48 {
            let next = "edit-\(i)"
            let shouldDispatch = state.applyLocalEdit(
                next,
                authoritative: previous,
                isDisabled: false,
                hasSession: true
            )
            #expect(shouldDispatch == true)
            // Optimistic mirror from FyreTabSession.editControl does not advance serverSyncRevision.
            state.handleAuthoritativeChange(next, isFocused: true, serverSyncRevision: 0)
            #expect(state.displayedText(authoritative: next) == next)
            previous = next
        }
        #expect(state.pendingLocalEdits == 48)

        // Server clears the input on form submit (serverSyncRevision advances to 1) -> MUST override local draft.
        state.handleAuthoritativeChange("", isFocused: true, serverSyncRevision: 1)
        #expect(state.displayedText(authoritative: "") == "")
        #expect(state.pendingLocalEdits == 0)

        // Server validation rollback: user types "hello1", server acknowledges (rev 2),
        // user types "hello1!", server rejects "!" and rolls back to "hello1" (rev 3).
        #expect(state.applyLocalEdit("hello1", authoritative: "", isDisabled: false, hasSession: true) == true)
        state.handleAuthoritativeChange("hello1", isFocused: true, serverSyncRevision: 1)
        state.handleAuthoritativeChange("hello1", isFocused: true, serverSyncRevision: 2)
        #expect(state.pendingLocalEdits == 0)

        #expect(state.applyLocalEdit("hello1!", authoritative: "hello1", isDisabled: false, hasSession: true) == true)
        state.handleAuthoritativeChange("hello1!", isFocused: true, serverSyncRevision: 2)
        #expect(state.displayedText(authoritative: "hello1!") == "hello1!")

        // Server rejects invalid character and rolls back to "hello1" at revision 3.
        state.handleAuthoritativeChange("hello1", isFocused: true, serverSyncRevision: 3)
        #expect(state.displayedText(authoritative: "hello1") == "hello1")
        #expect(state.pendingLocalEdits == 0)

        // Blur reconciles unconditionally with authoritative text and revision.
        #expect(state.applyLocalEdit("unsynced", authoritative: "hello1", isDisabled: false, hasSession: true) == true)
        state.handleBlur(authoritative: "server-final", serverSyncRevision: 4)
        #expect(state.displayedText(authoritative: "server-final") == "server-final")
        #expect(state.pendingLocalEdits == 0)
    }

    @Test("P0-11: Tabbing between fields guards blur race synchronously via pendingFocusNodeID")
    func p0_11_tabFocusBlurRaceGuardedByPendingFocusNodeID() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let fieldA = FyreSubtreeNode(id: 10, kind: .element, tagName: "TextField", attributes: ["value": "A"])
        let fieldB = FyreSubtreeNode(id: 11, kind: .element, tagName: "TextField", attributes: ["value": "B"])
        let root = FyreSubtreeNode(id: 1, kind: .element, tagName: "VStack", children: [fieldA, fieldB])
        host.emitCommit(RenderCommit(tabID: session.id, sequence: 1, ops: [.resetDocument(root: root)]))
        for _ in 0..<20 where session.store.root == nil {
            await Task.yield()
        }

        // Field A gains focus.
        session.setFocus(10)
        #expect(session.pendingFocusNodeID == 10)

        // Tab from Field A -> Field B:
        // 1. Field A blurs and schedules deferred blur check (mirrors TextField.onChange(of: isFocused)).
        let blurTask = Task { @MainActor in
            if session.pendingFocusNodeID == 10 {
                session.setFocus(nil)
            }
        }
        // 2. Field B synchronously calls setFocus(11) before host echoes Field A's focus.
        session.setFocus(11)
        #expect(session.pendingFocusNodeID == 11)

        // 3. Deferred blur check runs and sees pendingFocusNodeID == 11 != 10, so it MUST NOT send setFocus(nil).
        await blurTask.value
        #expect(session.pendingFocusNodeID == 11)

        // Shutdown deterministically drains FyreTabSession's outbound pump to the host.
        await engine.shutdown()

        let focusEvents = host.recordedInputs.compactMap { recorded -> FyreNodeID?? in
            if case .focus(let nodeID) = recorded.event {
                return .some(nodeID)
            }
            return nil
        }
        #expect(focusEvents.last == .some(11))
        #expect(!focusEvents.contains { $0 == nil })
    }

    // MARK: - P0-12: Unsafe URL Schemes Rejected Across URL(syntax:), Link, ShareLink & AsyncImage

    @Test("P0-12: Dangerous URL schemes and fileURLWithPath rejected in URL(syntax:), Link, ShareLink, and AsyncImage")
    func p0_12_unsafeURLSchemesRejectedAndShareLinkPlainTextPreserved() async throws {
        let dangerousURLs = [
            "file:///etc/passwd",
            "file:///System/Applications/Calculator.app",
            "javascript:alert(1)",
            "data:text/html,hi",
        ]

        // 1. URL(syntax:)
        for raw in dangerousURLs {
            let literalExpr = try #require(ModifierSyntaxParser.parseExpression("\"\(raw)\""))
            #expect(URL(syntax: literalExpr) == nil, "URL(syntax:) must reject string literal '\(raw)'")

            let initExpr = try #require(ModifierSyntaxParser.parseExpression("URL(string: \"\(raw)\")"))
            #expect(URL(syntax: initExpr) == nil, "URL(syntax:) must reject URL(string: \"\(raw)\")")
        }
        let filePathExpr = try #require(
            ModifierSyntaxParser.parseExpression(#"URL(fileURLWithPath: "/etc/passwd")"#)
        )
        #expect(URL(syntax: filePathExpr) == nil)

        let validURLExpr = try #require(
            ModifierSyntaxParser.parseExpression(#"URL(string: "https://fyre.dev/docs")"#)
        )
        #expect(URL(syntax: validURLExpr)?.absoluteString == "https://fyre.dev/docs")

        // 2. Link (safeLinkURL + diagnostic emission)
        let linkEvents = await captureDiagnostics {
            for (index, raw) in dangerousURLs.enumerated() {
                let node = FyreNode(
                    id: FyreNodeID(92_000 + index),
                    kind: .element,
                    tagName: "Link",
                    attributes: ["destination": raw]
                )
                #expect(node.safeLinkURL(for: "destination") == nil, "<Link> must reject '\(raw)'")
            }
        }
        #expect(linkEvents.filter { $0.code == "FYRE-ATTR-001" }.count == dangerousURLs.count)

        let safeLinkNode = FyreNode(
            id: 92_010,
            kind: .element,
            tagName: "Link",
            attributes: ["destination": "https://fyre.dev/guide"]
        )
        #expect(safeLinkNode.safeLinkURL(for: "destination")?.absoluteString == "https://fyre.dev/guide")

        // 3. ShareLink rejects dangerous schemes while preserving "Meeting:10am" as plain String item
        for raw in dangerousURLs {
            #expect(ShareLink.parsedShareURL(from: raw) == nil, "<ShareLink> must reject URL '\(raw)'")
            #expect(ShareLink.hasDisallowedURLScheme(raw) == true, "<ShareLink> must flag disallowed scheme '\(raw)'")
        }
        #expect(ShareLink.parsedShareURL(from: "Meeting:10am") == nil)
        #expect(ShareLink.hasDisallowedURLScheme("Meeting:10am") == false)
        #expect(ShareLink.parsedShareURL(from: "https://fyre.dev")?.absoluteString == "https://fyre.dev")

        // 4. AsyncImage rejects dangerous schemes as .invalid
        let baseURL = try #require(URL(string: "https://fyre.dev/app"))
        for (index, raw) in dangerousURLs.enumerated() {
            let imgNode = FyreNode(
                id: FyreNodeID(92_020 + index),
                kind: .element,
                tagName: "AsyncImage",
                attributes: ["url": raw]
            )
            #expect(
                AsyncImage.resolveURL(for: imgNode, baseURL: baseURL) == .invalid(raw: raw),
                "<AsyncImage> must reject '\(raw)'"
            )
        }
    }

    // MARK: - P0-13: Non-Finite Values, CGPoint/UnitPoint, Shader Overflow, AnyInsettableShape & Slider Step Cap

    @Test("P0-13: CGPoint, AccessibilityActivationPoint, Shader, AnyInsettableShape, numeric modifiers & Slider step cap")
    func p0_13_nonFiniteValuesPointTypesShaderInsettableShapeAndSliderStep() async throws {
        let parser = makeStandardParser()

        // CGPoint rejects UnitPoint(...) and non-finite coordinates
        let unitPointExpr = try #require(ModifierSyntaxParser.parseExpression("UnitPoint(x: 0.5, y: 0.5)"))
        #expect(CGPoint(syntax: unitPointExpr) == nil)

        let infPointX = try #require(ModifierSyntaxParser.parseExpression("CGPoint(x: .infinity, y: 0)"))
        let infPointY = try #require(ModifierSyntaxParser.parseExpression("CGPoint(x: 0, y: -.infinity)"))
        #expect(CGPoint(syntax: infPointX) == nil)
        #expect(CGPoint(syntax: infPointY) == nil)

        let validPoint = try #require(ModifierSyntaxParser.parseExpression("CGPoint(x: 10, y: 20)"))
        #expect(CGPoint(syntax: validPoint) == CGPoint(x: 10, y: 20))

        // AccessibilityActivationPointModifier parses UnitPoint(x: 0.5, y: 0.5) as UnitPoint (not CGPoint)
        let activationParsed = parser.parse("accessibilityActivationPoint(UnitPoint(x: 0.5, y: 0.5))")
        #expect(!activationParsed.hasIssues)
        let activationMod = try #require(
            activationParsed.modifiers.first?.viewModifier?.modifier as? AccessibilityActivationPointModifier
        )
        if case let .accessibilityActivationPointWithSwiftUICoreUnitPoint(unitPoint) = activationMod {
            #expect(unitPoint == UnitPoint(x: 0.5, y: 0.5))
        } else {
            Issue.record("Expected AccessibilityActivationPointModifier UnitPoint case, got \(activationMod)")
        }

        // Shader rejects 1e100 Float overflow
        let overflowFloatExpr = try #require(ModifierSyntaxParser.parseExpression("1e100"))
        #expect(Float(syntax: overflowFloatExpr) == nil)
        #if !os(watchOS)
        let overflowShaderExpr = try #require(
            ModifierSyntaxParser.parseExpression("ShaderLibrary.ripple(.float(1e100))")
        )
        #expect(Shader(syntax: overflowShaderExpr) == nil)

        let validShaderExpr = try #require(
            ModifierSyntaxParser.parseExpression("ShaderLibrary.ripple(.float(1.5), .color(.red))")
        )
        #expect(Shader(syntax: validShaderExpr) != nil)
        #endif

        // AnyInsettableShape parses .rect(bottomLeadingRadius: 12) and rejects negative/non-finite radii
        let unevenRectExpr = try #require(
            ModifierSyntaxParser.parseExpression(".rect(bottomLeadingRadius: 12)")
        )
        #expect(AnyInsettableShape(syntax: unevenRectExpr) != nil)

        let invalidInsettableExprs = [
            ".rect(cornerRadius: -5)",
            ".rect(cornerRadius: .infinity)",
            ".rect(bottomLeadingRadius: -1)",
            ".rect(bottomLeadingRadius: .infinity)",
            ".rect(topTrailingRadius: -.infinity)",
        ]
        for raw in invalidInsettableExprs {
            let expr = try #require(ModifierSyntaxParser.parseExpression(raw))
            #expect(AnyInsettableShape(syntax: expr) == nil, "AnyInsettableShape must reject '\(raw)'")
        }

        // Non-finite ±.infinity rejected across numeric modifiers while frame(maxWidth: .infinity) still succeeds
        let nonFiniteModifierCalls = [
            "position(x: .infinity, y: 0)",
            "position(x: 0, y: -.infinity)",
            "zIndex(.infinity)",
            "zIndex(-.infinity)",
            "safeAreaPadding(.infinity)",
            "safeAreaPadding(.top, -.infinity)",
            "saturation(.infinity)",
            "saturation(-.infinity)",
            "brightness(.infinity)",
            "brightness(-.infinity)",
            "contrast(.infinity)",
            "contrast(-.infinity)",
            "grayscale(.infinity)",
            "grayscale(-.infinity)",
            "layoutPriority(.infinity)",
            "layoutPriority(-.infinity)",
            "lineSpacing(.infinity)",
            "lineSpacing(-.infinity)",
            "accessibilitySortPriority(.infinity)",
        ]
        for call in nonFiniteModifierCalls {
            let parsed = parser.parse(call)
            #expect(parsed.modifiers.first?.viewModifier == nil, "Expected non-finite rejection for '\(call)'")
            #expect(parsed.modifiers.first?.issue?.code == "FYRE-MOD-002", "Expected FYRE-MOD-002 for '\(call)'")
        }

        let infiniteFrame = parser.parse("frame(maxWidth: .infinity)")
        #expect(!infiniteFrame.hasIssues)
        #expect(infiniteFrame.modifiers.first?.viewModifier?.modifier is FrameModifier)

        // Slider min="0" max="1e20" step="1" falls back to continuous slider with FYRE-ATTR-001
        let hugeStepSlider = FyreNode(
            id: 92_100,
            kind: .element,
            tagName: "Slider",
            attributes: ["min": "0", "max": "1e20", "step": "1"]
        )
        var resolvedStep: Double? = -1
        let sliderEvents = await captureDiagnostics {
            let bounds = Slider.resolveBounds(for: hugeStepSlider, session: nil)
            #expect(bounds == 0.0...1e20)
            resolvedStep = Slider.resolveStep(for: hugeStepSlider, in: bounds, session: nil)
        }
        #expect(resolvedStep == nil)
        #expect(sliderEvents.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("Slider step") })
    }

    // MARK: - P0-14: EventModifiers, OnDelete/OnMove/OnInsert Composition & Presentation Modifiers

    @Test("P0-14: EventModifiers, FyreDynamicListActions composition, and presentation modifier propagation")
    func p0_14_eventModifiersDynamicListActionsAndPresentationModifiers() async throws {
        let parser = makeStandardParser()

        // 1. EventModifiers & keyboardShortcut
        #if os(iOS) || os(macOS)
        let emptyModifiersExpr = try #require(ModifierSyntaxParser.parseExpression("[]"))
        #expect(EventModifiers(syntax: emptyModifiersExpr) == EventModifiers())

        let commandExpr = try #require(ModifierSyntaxParser.parseExpression(".command"))
        #expect(EventModifiers(syntax: commandExpr) == .command)

        let multiModifiersExpr = try #require(ModifierSyntaxParser.parseExpression("[.command, .shift]"))
        #expect(EventModifiers(syntax: multiModifiersExpr) == [.command, .shift])

        let nestedModifiersExpr = try #require(ModifierSyntaxParser.parseExpression("[[.command]]"))
        #expect(EventModifiers(syntax: nestedModifiersExpr) == nil)

        let redoShortcut = parser.parse(#"keyboardShortcut("z", modifiers: [.command, .shift])"#)
        #expect(!redoShortcut.hasIssues)
        let redoMod = try #require(redoShortcut.modifiers.first?.viewModifier?.modifier as? KeyboardShortcutModifier)
        if case let .keyAndModifiers(key, modifiers) = redoMod {
            #expect(key == KeyEquivalent("z"))
            #expect(modifiers == [.command, .shift])
        } else {
            Issue.record("Expected KeyboardShortcutModifier.keyAndModifiers for Cmd+Shift+Z")
        }

        let plainFindShortcut = parser.parse(#"keyboardShortcut("f", modifiers: [])"#)
        #expect(!plainFindShortcut.hasIssues)
        let findMod = try #require(plainFindShortcut.modifiers.first?.viewModifier?.modifier as? KeyboardShortcutModifier)
        if case let .keyAndModifiers(key, modifiers) = findMod {
            #expect(key == KeyEquivalent("f"))
            #expect(modifiers == [])
        } else {
            Issue.record("Expected KeyboardShortcutModifier.keyAndModifiers with empty modifiers")
        }
        #endif

        // 2. onDelete + onMove + onInsert compose via FyreDynamicListActions without discarding content
        let listActionsStyle = "onDelete(perform: d).onMove(perform: m).onInsert(of: [.plainText], perform: i)"
        let parsedListActions = parser.parse(listActionsStyle)
        #expect(!parsedListActions.hasIssues)
        #expect(parsedListActions.modifiers.map(\.name) == ["onDelete", "onMove", "onInsert"])
        #expect(parsedListActions.allAsViewModifiers.modifiers.count == 3)

        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let ownerNode = FyreNode(id: 92_200, kind: .element, tagName: "List", attributes: ["style": listActionsStyle])
        let recorder = DynamicListActionsRecorder()
        let probeRenderer = ImageRenderer(
            content: DynamicListActionsProbeView(recorder: recorder)
                .modifier(parsedListActions.allAsViewModifiers)
                .environment(ownerNode)
                .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: ownerNode))
                .frame(width: 240, height: 80)
        )
        #expect(probeRenderer.cgImage != nil)
        #expect(recorder.didRenderContent == true)
        #expect(recorder.captured?.onDelete == FyreDynamicListActions.DeleteAction(ownerNodeID: 92_200, eventName: "d"))
        #expect(recorder.captured?.onMove == FyreDynamicListActions.MoveAction(ownerNodeID: 92_200, eventName: "m"))
        #expect(
            recorder.captured?.onInsert == FyreDynamicListActions.InsertAction(
                ownerNodeID: 92_200,
                contentTypes: [.plainText],
                eventName: "i"
            )
        )

        // Render cleanly inside <List>, <Section>, and <Group>
        let listTree = FyreNode(
            id: 92_210,
            kind: .element,
            tagName: "List",
            attributes: ["style": listActionsStyle],
            children: [
                FyreNode(
                    id: 92_211,
                    kind: .element,
                    tagName: "Section",
                    attributes: ["style": listActionsStyle],
                    children: [
                        FyreNode(
                            id: 92_212,
                            kind: .element,
                            tagName: "Group",
                            attributes: ["style": listActionsStyle],
                            children: [
                                FyreNode(id: 92_213, kind: .element, tagName: "Text", attributes: ["verbatim": "Item 1"]),
                            ]
                        )
                    ]
                )
            ]
        )
        await renderHostedView(
            NodeView(node: listTree)
                .environment(engine)
                .environment(engine.modifierParser)
                .environment(session)
                .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: listTree))
                .frame(width: 300, height: 220),
            size: CGSize(width: 300, height: 220)
        )

        // 3. Presentation modifiers (contextMenu, inspector, sheet, popover, fullScreenCover) parse & render cleanly
        // inside a VStack (where fyreStackAxis is .vertical) with session/node environment propagated.
        var presentationStyles = [
            "sheet(isPresented: $showSheet, content: slotContent)",
            "popover(isPresented: $showPopover, content: slotContent)",
            "fullScreenCover(isPresented: $showCover, content: slotContent)",
        ]
        #if !os(watchOS)
        presentationStyles.append("contextMenu(menuItems: slotContent)")
        #endif
        #if os(iOS) || os(macOS)
        presentationStyles.append("inspector(isPresented: $showInspector, content: slotContent)")
        #endif

        for (idx, style) in presentationStyles.enumerated() {
            let parsed = parser.parse(style)
            #expect(!parsed.hasIssues, "Expected presentation modifier '\(style)' to parse without issues")
            #expect(parsed.allAsViewModifiers.modifiers.count == 1)

            let target = FyreNode(
                id: FyreNodeID(92_250 + idx),
                kind: .element,
                tagName: "VStack",
                attributes: [
                    "style": style,
                    "showSheet": "false",
                    "showPopover": "false",
                    "showCover": "false",
                    "showInspector": "false",
                ],
                children: [
                    FyreNode(id: FyreNodeID(92_300 + idx), kind: .element, tagName: "Text", attributes: ["verbatim": "Host"]),
                    FyreNode(
                        id: FyreNodeID(92_350 + idx),
                        kind: .element,
                        tagName: "Text",
                        attributes: ["template": "slotContent", "verbatim": "Presented"]
                    ),
                ]
            )
            await renderHostedView(
                NodeView(node: target)
                    .environment(engine)
                    .environment(engine.modifierParser)
                    .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: target))
                    .environment(\.fyreStackAxis, .vertical)
                    .frame(width: 240, height: 120),
                size: CGSize(width: 240, height: 120)
            )

            // Verify fyreContext-only fallback (no direct @Environment(FyreNode/FyreTabSession)) also renders cleanly.
            await renderHostedView(
                SwiftUI.Text("Context-Only Host")
                    .modifier(parsed.allAsViewModifiers)
                    .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: target))
                    .environment(\.fyreStackAxis, .vertical)
                    .frame(width: 240, height: 80),
                size: CGSize(width: 240, height: 80)
            )
        }

        await engine.shutdown()
    }

    // MARK: - P1-1..P1-5: Parser & Lexer Hardening

    @Test("P1-1..P1-5: Malformed args/arrays, depth/node budget, statement bypass, raw/multiline strings, numeric/backtick/range/comment edges")
    func p1_1_through_p1_5_parserAndLexerHardening() throws {
        let parser = makeStandardParser()

        // P1-1: Malformed arguments and arrays rejected cleanly with FYRE-MOD-004
        let malformedCases = [
            "frame(width: 100 * 2)",
            "frame(width: 100 height: 50)",
            "opacity(0.2",
            "foregroundStyle([.red, ???, .blue])",
        ]
        for input in malformedCases {
            let chains = ModifierSyntaxParser.parseChains(from: input)
            #expect(chains.calls.isEmpty, "Malformed syntax '\(input)' must not produce a valid call")
            #expect(chains.issues.contains { $0.code == "FYRE-MOD-004" }, "Expected FYRE-MOD-004 for '\(input)'")
        }
        #expect(ModifierSyntaxParser.parseExpression("[.red, ???, .blue]") == nil)

        // P1-2: 64x nesting bypass capped by AST depth/node budget (e.g. nested calls with postfix chains)
        var nestedBypass = "a"
        for _ in 0..<25 {
            let postfix = (0..<10).map { ".m\($0)()" }.joined()
            nestedBypass = "f(\(nestedBypass)\(postfix))"
        }
        let budgetResult = ModifierSyntaxParser.parseChains(from: "padding(\(nestedBypass))")
        #expect(budgetResult.calls.isEmpty)
        #expect(budgetResult.issues.contains { $0.code == "FYRE-MOD-004" })

        // P1-3: Statement, declaration, @attribute, Allman brace, and trailing-closure bypass rejected
        let bypassAttempts = [
            "public func hack() {\n padding(10)\n}",
            "@MainActor func f() { opacity(0) }",
            "if false\n{\n opacity(0)\n}",
            #"padding(8) { Text("x") } opacity(0.5)"#,
        ]
        for attempt in bypassAttempts {
            let result = ModifierSyntaxParser.parseChains(from: attempt)
            #expect(result.calls.isEmpty, "Statement/closure bypass executed hidden calls in '\(attempt)': \(result.calls)")
            #expect(result.issues.contains { $0.code == "FYRE-MOD-004" }, "Expected FYRE-MOD-004 for '\(attempt)'")
        }

        // P1-4: Raw strings with quotes (#"""# -> ", #""""# -> "") and multiline indentation stripping
        let singleQuoteRaw = try #require(ModifierSyntaxParser.parseExpression(##"#"""#"##))
        #expect(String(syntax: singleQuoteRaw) == "\"")

        let doubleQuoteRaw = try #require(ModifierSyntaxParser.parseExpression(##"#""""#"##))
        #expect(String(syntax: doubleQuoteRaw) == "\"\"")

        let indentedMultiline = try #require(
            ModifierSyntaxParser.parseExpression("\"\"\"\n    Hello\n      World\n    \"\"\"")
        )
        #expect(String(syntax: indentedMultiline) == "Hello\n  World")

        // P1-5: Numeric edge cases (0xFF.bold(), 0x_FF, 1e_2, -0x8000000000000000)
        let hexMemberCall = try #require(ModifierSyntaxParser.parseExpression("0xFF.bold()"))
        #expect(
            hexMemberCall == .call(
                ModifierCall(
                    callee: .member(base: .integer(255, raw: "0xFF"), name: "bold"),
                    arguments: []
                )
            )
        )
        #expect(ModifierSyntaxParser.parseExpression("0x_FF") == nil)
        #expect(ModifierSyntaxParser.parseExpression("1e_2") == nil)
        // Without a mandatory 'p'/'P' exponent, 0x1.8 must NOT silently parse as Double 1.5.
        if let hexDotExpr = ModifierSyntaxParser.parseExpression("0x1.8") {
            #expect(Double(syntax: hexDotExpr) == nil)
            if case .float = hexDotExpr {
                Issue.record("0x1.8 without p/P exponent must not lex as a floating-point literal")
            }
        }

        let hexIntMinExpr = try #require(ModifierSyntaxParser.parseExpression("-0x8000000000000000"))
        #expect(Int(syntax: hexIntMinExpr) == Int.min)

        // P3-3: Backtick-escaped identifiers (`true` != Bool, `if`() != statement), prefix ..<5, and --//comment
        #expect(ModifierSyntaxParser.parseExpression("`true`") == .identifier("true"))
        #expect(ModifierSyntaxParser.parseExpression("`false`") == .identifier("false"))
        #expect(ModifierSyntaxParser.parseExpression("`nil`") == .identifier("nil"))

        let escapedIfCall = ModifierSyntaxParser.parseChains(from: "`if`()")
        #expect(escapedIfCall.issues.isEmpty)
        #expect(escapedIfCall.calls.map(\.name) == ["if"])

        let prefixHalfOpen = try #require(ModifierSyntaxParser.parseExpression("..<5"))
        #expect(prefixHalfOpen == .prefix(op: "..<", operand: .integer(5)))

        let operatorBeforeLineComment = ModifierSyntaxParser.parseChains(from: "padding(8) --//comment\nopacity(0.5)")
        #expect(operatorBeforeLineComment.calls.map(\.name) == ["padding", "opacity"])
        #expect(operatorBeforeLineComment.issues.first?.rawSyntax == "--")

        let operatorBeforeBlockComment = ModifierSyntaxParser.parseChains(from: "padding(8) --/*comment*/; opacity(0.5)")
        #expect(operatorBeforeBlockComment.calls.map(\.name) == ["padding", "opacity"])

        // Sanity check parser handles valid chain right after
        #expect(!parser.parse("padding(8).opacity(0.5)").hasIssues)
    }

    // MARK: - P1-8: Frozen Navigation Snapshot Suppresses Lifecycle & Interactive Event Dispatches

    @Test("P1-8: Frozen navigation snapshot suppresses onAppear, task, and interactive event dispatches")
    func p1_8_frozenSnapshotSuppressesLifecycleAndInteractiveDispatches() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let node = FyreNode(
            id: 92_400,
            kind: .element,
            tagName: "VStack",
            attributes: ["style": "onAppear(perform: appeared).task(action: loadTask)"],
            children: [
                FyreNode(id: 92_401, kind: .element, tagName: "Text", attributes: ["verbatim": "Frozen Page"])
            ]
        )

        // 1. Direct interactive helper dispatches are suppressed when frozen via flag OR fyreContext.
        let liveContext = FyreRenderContext(session: session, engine: engine, node: node, isFrozenSnapshot: false)
        let frozenContext = liveContext.withFrozenSnapshot(true)

        FyreControlHelpers.activate(node, session: session, fyreContext: liveContext, isFrozenSnapshot: true)
        FyreControlHelpers.editControl(node, state: .checked(true), session: session, fyreContext: liveContext, isFrozenSnapshot: true)
        FyreControlHelpers.dispatchCustomEvent(node, name: "tap", detail: [:], session: session, fyreContext: liveContext, isFrozenSnapshot: true)
        FyreControlHelpers.updateBinding(node, attributeName: "isOn", value: "true", eventName: "isOnChanged", session: session, fyreContext: liveContext, isFrozenSnapshot: true)
        FyreControlHelpers.navigate(node, to: URL(string: "https://fyre.dev/next")!, session: session, fyreContext: liveContext, isFrozenSnapshot: true)

        FyreControlHelpers.activate(node, session: session, fyreContext: frozenContext, isFrozenSnapshot: false)
        FyreControlHelpers.dispatchCustomEvent(node, name: "tap", detail: [:], session: session, fyreContext: frozenContext, isFrozenSnapshot: false)

        for _ in 0..<10 {
            await Task.yield()
        }
        #expect(host.recordedInputs.isEmpty)
        #expect(host.recordedNavigations.isEmpty)

        // 2. Live macOS NSHostingView mount proves onAppear & task fire when live and are suppressed when frozen.
        #if os(macOS)
        await TestGlobalStateGate.withMainHostWindowIsolation {
            @MainActor
            func mountAndPump(isFrozen: Bool) async {
                let hosting = NSHostingView(
                    rootView: NodeView(node: node)
                        .environment(engine)
                        .environment(engine.modifierParser)
                        .environment(session)
                        .environment(\.fyreContext, isFrozen ? frozenContext : liveContext)
                        .environment(\.fyreIsFrozenSnapshot, isFrozen)
                        .frame(width: 200, height: 120)
                )
                let window = NSWindow(
                    contentRect: NSRect(x: -2000, y: -2000, width: 200, height: 120),
                    styleMask: [.titled],
                    backing: .buffered,
                    defer: false
                )
                window.contentView = hosting
                window.makeKeyAndOrderFront(nil)
                window.displayIfNeeded()
                hosting.layoutSubtreeIfNeeded()
                func spinOnce() {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                }
                for _ in 0..<15 {
                    spinOnce()
                    await Task.yield()
                }
                window.orderOut(nil)
                window.contentView = nil
            }

            await mountAndPump(isFrozen: true)
            #expect(host.recordedInputs.isEmpty, "Frozen snapshot must suppress onAppear/task dispatches")

            await mountAndPump(isFrozen: false)
            let customEventNames = host.recordedInputs.compactMap { recorded -> String? in
                if case .customEvent(_, let name, _) = recorded.event {
                    return name
                }
                return nil
            }
            #expect(customEventNames.contains("appeared"))
            #expect(customEventNames.contains("loadTask"))
        }
        #endif

        await engine.shutdown()
    }

    // MARK: - P1-23..P1-29, P3-1, P3-2, P3-11: SyntaxConvertible & Modifier Semantics

    @Test("P1-23: Color.secondary, HierarchicalShapeStyle.secondary, and Color.red.opacity(0.5) resolve accurately")
    func p1_23_colorSecondaryHierarchicalAndChainedOpacity() throws {
        let parser = makeStandardParser()

        let colorSecondaryExpr = try #require(ModifierSyntaxParser.parseExpression("Color.secondary"))
        #expect(Color(syntax: colorSecondaryExpr) == .secondary)
        #expect(AnyShapeStyle(syntax: colorSecondaryExpr) != nil)

        let hierarchicalSecondaryExpr = try #require(
            ModifierSyntaxParser.parseExpression("HierarchicalShapeStyle.secondary")
        )
        #expect(AnyShapeStyle(syntax: hierarchicalSecondaryExpr) != nil)

        let colorOpacityExpr = try #require(ModifierSyntaxParser.parseExpression("Color.red.opacity(0.5)"))
        #expect(Color(syntax: colorOpacityExpr) == Color.red.opacity(0.5))
        #expect(AnyShapeStyle(syntax: colorOpacityExpr) != nil)

        #expect(!parser.parse("foregroundStyle(Color.secondary)").hasIssues)
        #expect(!parser.parse("foregroundStyle(HierarchicalShapeStyle.secondary)").hasIssues)
        #expect(!parser.parse("foregroundStyle(Color.red.opacity(0.5))").hasIssues)
        #expect(!parser.parse("foregroundColor(Color.red.opacity(0.5))").hasIssues)
    }

    @Test("P1-24: All 12 OptionSet SyntaxConvertible types support flat array literals, [], and reject nested arrays")
    func p1_24_allOptionSetsSupportFlatArraysEmptyAndRejectNested() throws {
        func parse(_ raw: String) throws -> ModifierExpr {
            try #require(ModifierSyntaxParser.parseExpression(raw))
        }

        // 1. Edge.Set
        #expect(Edge.Set(syntax: try parse("[.top, .bottom]")) == [.top, .bottom])
        #expect(Edge.Set(syntax: try parse("[]")) == Edge.Set())
        #expect(Edge.Set(syntax: try parse("[[.top]]")) == nil)

        // 2. Axis.Set
        #expect(Axis.Set(syntax: try parse("[.horizontal, .vertical]")) == [.horizontal, .vertical])
        #expect(Axis.Set(syntax: try parse("[]")) == Axis.Set())
        #expect(Axis.Set(syntax: try parse("[[.horizontal]]")) == nil)

        // 3. VerticalEdge.Set
        #expect(VerticalEdge.Set(syntax: try parse("[.top, .bottom]")) == [.top, .bottom])
        #expect(VerticalEdge.Set(syntax: try parse("[]")) == VerticalEdge.Set())
        #expect(VerticalEdge.Set(syntax: try parse("[[.top]]")) == nil)

        // 4. AccessibilityTraits
        #expect(AccessibilityTraits(syntax: try parse("[.isButton, .isHeader]")) == [.isButton, .isHeader])
        #expect(AccessibilityTraits(syntax: try parse("[]")) == AccessibilityTraits())
        #expect(AccessibilityTraits(syntax: try parse("[[.isButton]]")) == nil)

        // 5. AccessibilityDirectTouchOptions
        #expect(
            AccessibilityDirectTouchOptions(syntax: try parse("[.silentOnTouch, .requiresActivation]"))
                == [.silentOnTouch, .requiresActivation]
        )
        #expect(AccessibilityDirectTouchOptions(syntax: try parse("[]")) == AccessibilityDirectTouchOptions())
        #expect(AccessibilityDirectTouchOptions(syntax: try parse("[[.silentOnTouch]]")) == nil)

        // 6. ContentShapeKinds
        #expect(
            ContentShapeKinds(syntax: try parse("[.interaction, .accessibility]"))
                == [.interaction, .accessibility]
        )
        #expect(ContentShapeKinds(syntax: try parse("[]")) == ContentShapeKinds())
        #expect(ContentShapeKinds(syntax: try parse("[[.interaction]]")) == nil)

        // 7. RedactionReasons
        #expect(RedactionReasons(syntax: try parse("[.placeholder, .privacy]")) == [.placeholder, .privacy])
        #expect(RedactionReasons(syntax: try parse("[]")) == RedactionReasons())
        #expect(RedactionReasons(syntax: try parse("[[.placeholder]]")) == nil)

        // 8. SafeAreaRegions
        #expect(SafeAreaRegions(syntax: try parse("[.container, .keyboard]")) == [.container, .keyboard])
        #expect(SafeAreaRegions(syntax: try parse("[]")) == SafeAreaRegions())
        #expect(SafeAreaRegions(syntax: try parse("[[.container]]")) == nil)

        // 9. GestureMask
        #expect(GestureMask(syntax: try parse("[.gesture, .subviews]")) == [.gesture, .subviews])
        #expect(GestureMask(syntax: try parse("[]")) == GestureMask())
        #expect(GestureMask(syntax: try parse("[[.gesture]]")) == nil)

        // 10. MatchedGeometryProperties
        #expect(
            MatchedGeometryProperties(syntax: try parse("[.position, .size]"))
                == [.position, .size]
        )
        #expect(MatchedGeometryProperties(syntax: try parse("[]")) == MatchedGeometryProperties())
        #expect(MatchedGeometryProperties(syntax: try parse("[[.frame]]")) == nil)

        // 11. FileDialogBrowserOptions (macOS)
        #if os(macOS)
        #expect(
            FileDialogBrowserOptions(syntax: try parse("[.enumeratePackages, .includeHiddenFiles]"))
                == [.enumeratePackages, .includeHiddenFiles]
        )
        #expect(FileDialogBrowserOptions(syntax: try parse("[]")) == FileDialogBrowserOptions())
        #expect(FileDialogBrowserOptions(syntax: try parse("[[.enumeratePackages]]")) == nil)
        #endif

        // 12. SquareAzimuth.Set (visionOS)
        #if os(visionOS)
        #expect(SquareAzimuth.Set(syntax: try parse("[.front, .back]")) == [.front, .back])
        #expect(SquareAzimuth.Set(syntax: try parse("[]")) == SquareAzimuth.Set())
        #expect(SquareAzimuth.Set(syntax: try parse("[[.front]]")) == nil)
        #endif
    }

    @Test("P1-27, P1-29, P3-1, P3-2, P3-11: IndexViewStyle, SymbolEffect, Font nil args, ViewReference, base checks, Padding, Position, Rotation3D, Gestures, Tag & Animation")
    func p1_27_p1_29_p3_modifiersAndSyntaxConvertibleRegressions() throws {
        let parser = makeStandardParser()

        // AnyIndexViewStyle .page(backgroundDisplayMode: .always)
        #if os(iOS) || os(tvOS) || os(visionOS)
        let pageAlwaysExpr = try #require(
            ModifierSyntaxParser.parseExpression(".page(backgroundDisplayMode: .always)")
        )
        #expect(AnyIndexViewStyle(syntax: pageAlwaysExpr) != nil)
        #elseif os(watchOS)
        let pageNeverExpr = try #require(
            ModifierSyntaxParser.parseExpression(".page(backgroundDisplayMode: .never)")
        )
        #expect(AnyIndexViewStyle(syntax: pageNeverExpr) != nil)
        #endif

        // SymbolEffectTypes qualified options & depth-3 chains
        let qualifiedOptsExpr = try #require(
            ModifierSyntaxParser.parseExpression("SymbolEffectOptions.repeating.speed(2)")
        )
        #expect(SymbolEffectOptions(syntax: qualifiedOptsExpr) != nil)
        let qualifiedDefaultExpr = try #require(
            ModifierSyntaxParser.parseExpression("SymbolEffectOptions.default")
        )
        #expect(SymbolEffectOptions(syntax: qualifiedDefaultExpr) != nil)

        let depth3BounceExpr = try #require(ModifierSyntaxParser.parseExpression(".bounce.up.byLayer"))
        #expect(AnySymbolEffect(syntax: depth3BounceExpr) == .composed(.bounce, [.up, .byLayer]))

        let depth4VarColorExpr = try #require(
            ModifierSyntaxParser.parseExpression(".variableColor.iterative.reversing.hideInactiveLayers")
        )
        #expect(
            AnySymbolEffect(syntax: depth4VarColorExpr)
                == .composed(.variableColor, [.iterative, .reversing, .hideInactiveLayers])
        )
        #expect(!parser.parse("symbolEffect(.bounce.up.byLayer, options: SymbolEffectOptions.repeating.speed(2))").hasIssues)

        // Font.system(.body, design: nil, weight: nil)
        let fontSystemNilExpr = try #require(
            ModifierSyntaxParser.parseExpression("Font.system(.body, design: nil, weight: nil)")
        )
        #expect(Font(syntax: fontSystemNilExpr) == .system(.body, design: nil, weight: nil))
        #expect(!parser.parse("font(Font.system(.body, design: nil, weight: nil))").hasIssues)

        // ViewReference rejects $binding
        #expect(ViewReference(syntax: .identifier("$isPresented")) == nil)
        #expect(ViewReference(syntax: .identifier("validTemplate"))?.reference == "validTemplate")

        // Unchecked .member(_, ...) rejected (e.g., Color.automatic rejected by unrelated enums)
        let colorAutomatic = try #require(ModifierSyntaxParser.parseExpression("Color.automatic"))
        #expect(Visibility(syntax: colorAutomatic) == nil)
        #expect(ContentMode(syntax: colorAutomatic) == nil)
        #expect(Edge.Set(syntax: colorAutomatic) == nil)
        #expect(Axis.Set(syntax: colorAutomatic) == nil)
        #expect(Font.Design(syntax: colorAutomatic) == nil)
        #expect(RoundedCornerStyle(syntax: colorAutomatic) == nil)

        // PaddingModifier preserves finite negative padding while rejecting .infinity
        let negPad = parser.parse("padding(-8)")
        #expect(!negPad.hasIssues)
        let negPadMod = try #require(negPad.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        if case let .paddingWithCoreFoundationCGFloat(length) = negPadMod {
            #expect(length == -8)
        } else {
            Issue.record("Expected PaddingModifier to preserve finite negative padding -8")
        }

        let negEdgePad = parser.parse("padding(.top, -4)")
        #expect(!negEdgePad.hasIssues)
        let negEdgeMod = try #require(negEdgePad.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        if case let .paddingWithSwiftUICoreEdgeSetCoreFoundationCGFloatOptional(edges, length) = negEdgeMod {
            #expect(edges == .top)
            #expect(length == -4)
        } else {
            Issue.record("Expected PaddingModifier(.top, -4)")
        }
        #expect(parser.parse("padding(.infinity)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("padding(.top, .infinity)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // PositionModifier & SafeAreaPaddingModifier reject invalid arguments
        #expect(parser.parse(#"position("bad")"#).modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("position(x: .infinity, y: 10)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse(#"safeAreaPadding("bad")"#).modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("safeAreaPadding(.top, .infinity)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // Rotation3DEffectModifier accepts unlabeled (1, 0, 0) and rejects (0, 0, 0)
        let validRot3D = parser.parse("rotation3DEffect(.degrees(30), axis: (1, 0, 0))")
        #expect(!validRot3D.hasIssues)
        #expect(validRot3D.modifiers.first?.viewModifier?.modifier is Rotation3DEffectModifier)

        #expect(parser.parse("rotation3DEffect(.degrees(30), axis: (0, 0, 0))").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("rotation3DEffect(.degrees(30), axis: (x: 0, y: 0, z: 0))").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // OnTapGesture & OnLongPressGesture reject <= 0
        #expect(parser.parse("onTapGesture(count: 0)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("onTapGesture(count: -2)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("onTapGesture(count: 2, perform: doubleTap)").hasIssues)

        #if !os(tvOS)
        #expect(parser.parse("onLongPressGesture(minimumDuration: 0)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("onLongPressGesture(minimumDuration: -0.5)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("onLongPressGesture(maximumDistance: 0)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("onLongPressGesture(maximumDistance: -10)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("onLongPressGesture(minimumDuration: 0.4, maximumDistance: 12)").hasIssues)
        #endif

        // TagModifier accepts Bool and rejects .infinity
        let boolTag = parser.parse("tag(true)")
        #expect(!boolTag.hasIssues)
        let boolTagMod = try #require(boolTag.modifiers.first?.viewModifier?.modifier as? TagModifier)
        if case let .tag(value, _) = boolTagMod {
            #expect((value.base as? Bool) == true)
        } else {
            Issue.record("Expected TagModifier with Bool value")
        }
        #expect(parser.parse("tag(.infinity)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // AnimationModifier handles .animation(nil) and renders nil vs "" attribute distinction cleanly
        let nilAnim = parser.parse("animation(nil)")
        #expect(!nilAnim.hasIssues)
        let nilAnimMod = try #require(nilAnim.modifiers.first?.viewModifier?.modifier as? AnimationModifier)
        if case let .animation(anim) = nilAnimMod {
            #expect(anim == nil)
        } else {
            Issue.record("Expected AnimationModifier.animation(nil)")
        }

        let attrAnim = parser.parse("animation(.easeInOut, value: status)")
        #expect(!attrAnim.hasIssues)
        let nodeNilAttr = FyreNode(id: 92_500, kind: .element, tagName: "Text", attributes: [:])
        let nodeEmptyAttr = FyreNode(id: 92_501, kind: .element, tagName: "Text", attributes: ["status": ""])
        #expect(nodeNilAttr.attributes["status"] != nodeEmptyAttr.attributes["status"])
        #expect(
            ImageRenderer(
                content: SwiftUI.Text("Nil")
                    .modifier(nilAnim.allAsViewModifiers)
                    .modifier(attrAnim.allAsViewModifiers)
                    .environment(nodeEmptyAttr)
            ).cgImage != nil
        )
    }

    // MARK: - P1-30..P1-33 & P3-10: Views, Colors, Dates, Grids, Tables, Toolbars & NamespaceContext

    @Test("P1-30..P1-33 & P3-10: CSS hsl/clamp, Gregorian dates, DatePicker, LazyHGrid, GroupBox, TextField, LabeledContent, Table, ToolbarItem, NamespaceContext & Registry")
    func p1_30_through_p1_33_and_p3_10_viewsAndHelpersRegressions() async throws {
        // 1. FyreCSSColor hsl()/hsla() + rgb(1e308, 0, 0) clamping
        let hslGreen = try #require(FyreCSSColor.parseRGBA(from: "hsl(120, 100%, 50%)"))
        #expect(abs(hslGreen.r - 0.0) < 0.01)
        #expect(abs(hslGreen.g - 1.0) < 0.01)
        #expect(abs(hslGreen.b - 0.0) < 0.01)
        #expect(abs(hslGreen.a - 1.0) < 0.01)

        let hslaBlue = try #require(FyreCSSColor.parseRGBA(from: "hsla(240, 100%, 50%, 0.5)"))
        #expect(abs(hslaBlue.r - 0.0) < 0.01)
        #expect(abs(hslaBlue.g - 0.0) < 0.01)
        #expect(abs(hslaBlue.b - 1.0) < 0.01)
        #expect(abs(hslaBlue.a - 0.5) < 0.01)

        let clampedRGB = try #require(FyreCSSColor.parseRGBA(from: "rgb(1e308, 0, 0)"))
        #expect(clampedRGB.r == 1.0)
        #expect(clampedRGB.g == 0.0)
        #expect(clampedRGB.b == 0.0)
        #expect(clampedRGB.a == 1.0)

        // 2. FyreDateParsing uses Gregorian ISO-8601 even when given non-Gregorian DateComponents
        #expect(FyreDateParsing.gregorianLocalCalendar.identifier == .gregorian)
        var buddhistCal = Calendar(identifier: .buddhist)
        buddhistCal.timeZone = FyreDateParsing.gregorianLocalCalendar.timeZone
        let gregorianDate = try #require(FyreDateParsing.parseCalendarDate("2026-06-15"))
        let buddhistComps = buddhistCal.dateComponents([.calendar, .era, .year, .month, .day], from: gregorianDate)
        #expect(FyreDateParsing.formatCalendarDate(buddhistComps) == "2026-06-15")

        // 3. DatePicker parses bracketed [.date]
        #if !os(tvOS)
        #expect(DatePicker.parseDisplayedComponents("[.date]") == .date)
        #expect(DatePicker.parseDisplayedComponents("[.date, .hourAndMinute]") == [.date, .hourAndMinute])
        #endif

        // 4. LazyHGrid / GridItemParseStrategy accepts single JSON {...} object
        let singleGridItem = try GridItemParseStrategy().parse(#"{"size": {"fixed": 80}, "spacing": 12}"#)
        #expect(singleGridItem.count == 1)
        if case .fixed(let size) = singleGridItem[0].size {
            #expect(size == 80)
            #expect(singleGridItem[0].spacing == 12)
        } else {
            Issue.record("Expected single JSON object to parse as .fixed(80)")
        }

        // 5. GroupBox empty title="" preserves label template
        let groupBoxNode = FyreNode(
            id: 92_600,
            kind: .element,
            tagName: "GroupBox",
            attributes: ["title": ""],
            children: [
                FyreNode(id: 92_601, kind: .element, tagName: "Text", attributes: ["template": "label", "verbatim": "Custom Header"]),
                FyreNode(id: 92_602, kind: .element, tagName: "Text", attributes: ["verbatim": "Body Content"]),
            ]
        )

        // 6. TextField format="name" without nameStyle renders cleanly (uses default .medium)
        let nameFieldNode = FyreNode(
            id: 92_610,
            kind: .element,
            tagName: "TextField",
            attributes: ["format": "name", "value": "Ada Lovelace"]
        )

        // 7. LabeledContent value without format resolves as .verbatim and renders cleanly
        let labeledNode = FyreNode(
            id: 92_620,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["value": "v2.0"],
            children: [
                FyreNode(id: 92_621, kind: .element, tagName: "Text", attributes: ["verbatim": "Version"])
            ]
        )
        #expect(LabeledContent.resolveFormattedValue(for: labeledNode) == .verbatim("v2.0"))

        let engine = FyreEngine(host: ProgrammaticMockHost(), registry: .standard())
        for viewNode in [groupBoxNode, nameFieldNode, labeledNode] {
            let renderer = ImageRenderer(
                content: NodeView(node: viewNode)
                    .environment(engine)
                    .environment(engine.modifierParser)
                    .environment(\.fyreContext, FyreRenderContext(session: nil, engine: engine, node: viewNode))
                    .frame(width: 240, height: 80)
            )
            #expect(renderer.cgImage != nil, "Failed to render <\(viewNode.tagName)>")
        }

        // 8. Table duplicate row ID salting (including explicit collision with "<id>#<nodeID>") & iterative collectElements
        let rowA = FyreNode(id: 501, kind: .element, tagName: "TableRow", attributes: ["id": "dup"])
        let rowB = FyreNode(id: 502, kind: .element, tagName: "TableRow", attributes: ["id": "dup#503"])
        let rowC = FyreNode(id: 503, kind: .element, tagName: "TableRow", attributes: ["id": "dup"])
        let saltTable = FyreNode(id: 92_630, kind: .element, tagName: "Table", children: [rowA, rowB, rowC])
        var saltedRows: [FyreTableRowItem] = []
        let tableEvents = await captureDiagnostics {
            saltedRows = Table.buildRows(from: saltTable, session: nil)
        }
        #expect(saltedRows.map(\.id) == ["dup", "dup#503", "dup#503-2"])
        #expect(tableEvents.contains { $0.code == "FYRE-ATTR-001" })

        // Deep 1,500-level <Group> nesting in Table.resolveRowNodes (iterative, no stack overflow)
        var deepTableChild = FyreNode(id: 95_000, kind: .element, tagName: "TableRow", attributes: ["id": "leaf"])
        for depth in 1...1_500 {
            deepTableChild = FyreNode(id: FyreNodeID(95_000 + depth), kind: .element, tagName: "Group", children: [deepTableChild])
        }
        let deepTable = FyreNode(id: 96_999, kind: .element, tagName: "Table", children: [deepTableChild])
        let resolvedDeepRows = Table.resolveRowNodes(in: deepTable)
        #expect(resolvedDeepRows.map(\.id) == [95_000])

        // 9. ToolbarItem iterative collect over 1,500-level nested <Group>
        var deepToolbarChild = FyreNode(id: 97_000, kind: .element, tagName: "ToolbarItem", attributes: ["placement": "automatic"])
        for depth in 1...1_500 {
            deepToolbarChild = FyreNode(id: FyreNodeID(97_000 + depth), kind: .element, tagName: "Group", children: [deepToolbarChild])
        }
        let toolbarTemplate = FyreNode(
            id: 98_998,
            kind: .element,
            tagName: "Group",
            attributes: ["template": "actions"],
            children: [deepToolbarChild]
        )
        let toolbarHost = FyreNode(id: 98_999, kind: .element, tagName: "VStack", children: [toolbarTemplate])
        let resolvedToolbar = FyreToolbarContent.resolveToolbarItems(reference: "actions", node: toolbarHost, session: nil)
        #expect(resolvedToolbar.map(\.id) == [97_000])

        // 10. NamespaceContext propagates fyreContext.namespace as well as \.fyreNamespace and \.namespaces[id]
        let nsRecorder = NamespaceProbeRecorder()
        let customRegistry = FyreElementRegistry.standard()
        customRegistry.registerView("NSProbe") { _ in
            NamespaceProbeView(key: "hero", recorder: nsRecorder)
        }
        let nsEngine = FyreEngine(host: ProgrammaticMockHost(), registry: customRegistry)
        let nsNode = FyreNode(
            id: 92_700,
            kind: .element,
            tagName: "NamespaceContext",
            attributes: ["id": "hero"],
            children: [
                FyreNode(id: 92_701, kind: .element, tagName: "NSProbe")
            ]
        )
        let nsRenderer = ImageRenderer(
            content: NodeView(node: nsNode)
                .environment(nsEngine)
                .environment(nsEngine.modifierParser)
                .environment(\.fyreContext, FyreRenderContext(session: nil, engine: nsEngine, node: nsNode))
                .frame(width: 100, height: 100)
        )
        #expect(nsRenderer.cgImage != nil)
        #expect(nsRecorder.envNamespace != nil)
        #expect(nsRecorder.contextNamespace != nil)
        #expect(nsRecorder.keyedNamespace != nil)
        #expect(nsRecorder.envNamespace == nsRecorder.contextNamespace)
        #expect(nsRecorder.envNamespace == nsRecorder.keyedNamespace)

        // 11. SharePreview, Tab, ToolbarItem* registered in FyreElementRegistry.standard()
        let standardRegistry = FyreElementRegistry.standard()
        for tag in ["SharePreview", "Tab", "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu"] {
            #expect(standardRegistry.hasView(for: tag), "Expected '\(tag)' to be registered in FyreElementRegistry.standard()")
        }
    }

    // MARK: - P2-1, P2-2, P2-10: Oversized Style Cache Exclusion, Issue Cap, Raw Truncation & Equatable

    @Test("P2-1, P2-2, P2-10: Oversized styles bypass LRU cache, issues cap at 32, rawSyntax truncates at 160, Equatable validates 0 args")
    func p2_1_p2_2_p2_10_cacheSafetyIssueCapsAndEquatable() {
        let parser = makeStandardParser()

        // P2-1: > 32 KB style rejected BEFORE touching LRU cache
        let oversizedStyle = String(repeating: "padding(8).", count: 4_000)
        #expect(oversizedStyle.utf8.count > ModifierParser.maxInputBytes)
        let oversizedParsed = parser.parse(oversizedStyle)
        #expect(oversizedParsed.modifiers.isEmpty)
        #expect(oversizedParsed.hasIssues)
        #expect(oversizedParsed.issues.first?.code == "FYRE-MOD-004")
        #expect(parser.cacheCount == 0, "Oversized styles must NEVER be retained in ModifierParser LRU cache")

        // P2-2: Parse issues capped at 32 and rawSyntax truncated to 160 characters
        let noisyStyle = (0..<100).map { "invalidToken\($0)" }.joined(separator: "; ")
        let noisyChains = ModifierSyntaxParser.parseChains(from: noisyStyle)
        #expect(noisyChains.issues.count == ModifierSyntaxParser.maxParseIssues)
        #expect(noisyChains.issues.count == 32)
        #expect(noisyChains.issues.last?.message.contains("suppressed") == true)

        let longArg = String(repeating: "x", count: 400)
        let longCallParsed = parser.parse(#"navigationTitle("\#(longArg)")"#)
        #expect((longCallParsed.modifiers.first?.rawSyntax.count ?? 0) <= ModifierResolutionIssue.maxRawSyntaxLength)

        let directIssue = ModifierResolutionIssue(
            code: "FYRE-MOD-002",
            name: "test",
            rawSyntax: String(repeating: "z", count: 400),
            message: "msg",
            hint: "hint"
        )
        #expect(directIssue.rawSyntax.count == ModifierResolutionIssue.maxRawSyntaxLength)
        #expect(directIssue.rawSyntax.hasSuffix("..."))

        // P2-10: EquatableModifier parses with 0 args and rejects bogus args
        let validEquatable = parser.parse("equatable()")
        #expect(!validEquatable.hasIssues)
        #expect(validEquatable.modifiers.first?.viewModifier?.modifier is EquatableModifier)

        #expect(parser.parse("equatable(123)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("equatable(foo: true)").modifiers.first?.issue?.code == "FYRE-MOD-002")
    }

    // MARK: - P3-16: Interactive & Presentation Modifier Rendering Tests

    @Test("P3-16: Interactive and presentation modifiers render cleanly via ImageRenderer and FyreRenderContext")
    func p3_16_interactiveAndPresentationModifiersRenderCleanly() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        var cases: [(name: String, style: String, attrs: [String: String])] = [
            ("onTapGesture", "onTapGesture(count: 1, perform: tapEvent)", [:]),
            ("onAppear", "onAppear(perform: appearEvent)", [:]),
            ("refreshable", "refreshable(action: refreshEvent)", [:]),
            ("fullScreenCover", "fullScreenCover(isPresented: $showCover, content: slot)", ["showCover": "false"]),
            ("navigationDestination", "navigationDestination(for: String.self, destination: slot)", [:]),
            ("matchedGeometryEffect", #"matchedGeometryEffect(id: "heroCard", in: heroNS)"#, [:]),
            ("transition", "transition(.opacity)", [:]),
            ("focusable", "focusable(true)", [:]),
        ]
        #if !os(watchOS)
        cases.append(("contextMenu", "contextMenu(menuItems: slot)", [:]))
        #endif
        #if os(iOS) || os(macOS) || os(visionOS)
        cases.append(("badge", #"badge("New")"#, [:]))
        #endif

        for (index, item) in cases.enumerated() {
            let parsed = engine.modifierParser.parse(item.style)
            #expect(!parsed.hasIssues, "Expected '\(item.style)' to parse without issues: \(parsed.issues)")
            #expect(parsed.allAsViewModifiers.modifiers.count == 1, "Expected 1 view modifier for '\(item.name)'")

            var nodeAttrs = item.attrs
            nodeAttrs["style"] = item.style
            let innerNode = FyreNode(
                id: FyreNodeID(93_000 + index * 2),
                kind: .element,
                tagName: "VStack",
                attributes: nodeAttrs,
                children: [
                    FyreNode(id: FyreNodeID(93_001 + index * 2), kind: .element, tagName: "Text", attributes: ["verbatim": item.name]),
                    FyreNode(id: FyreNodeID(93_500 + index), kind: .element, tagName: "Text", attributes: ["template": "slot", "verbatim": "Slot"]),
                ]
            )
            let wrappedRoot = FyreNode(
                id: FyreNodeID(93_800 + index),
                kind: .element,
                tagName: "NamespaceContext",
                attributes: ["id": "heroNS"],
                children: [innerNode]
            )

            await renderHostedView(
                NodeView(node: wrappedRoot)
                    .environment(engine)
                    .environment(engine.modifierParser)
                    .environment(session)
                    .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: wrappedRoot))
                    .frame(width: 240, height: 100),
                size: CGSize(width: 240, height: 100)
            )
        }

        await engine.shutdown()
    }

    // MARK: - P3-16: Registry-Driven 434-Modifier Adversarial Fuzz Matrix

    @Test("P3-16: Every registered modifier survives the full adversarial fuzz matrix with zero crashes or hangs")
    func p3_16_registryDrivenAllModifiersAdversarialFuzzMatrix() {
        let registry = FyreElementRegistry.standard()
        let parser = ModifierParser(registry: registry, maxCacheEntries: 64)
        let modifierNames = Self.allRegisteredModifierNames(in: registry)

        #expect(modifierNames.count >= registry.registeredViewModifierNamesCount)
        #expect(modifierNames.count >= 300, "Expected full built-in modifier catalog, found \(modifierNames.count)")

        // Empty input baseline
        let emptyParsed = parser.parse("")
        #expect(emptyParsed.modifiers.isEmpty)
        #expect(!emptyParsed.hasIssues)

        let clock = ContinuousClock()
        let start = clock.now
        var totalEvaluations = 0

        for name in modifierNames {
            #expect(registry.hasAnyModifier(named: name), "Extracted modifier '\(name)' must exist in registry")

            let payloads = [
                "\(name)()",
                "\(name)(bogusLabel: 123)",
                "\(name)(.infinity)",
                "\(name)(-.infinity)",
                "\(name)(1️⃣)",
                "\(name)(1e309)",
                "\(name)([[[.a]]])",
                "\(name)(Color.bogus)",
                "\(name)(\"a\", \"b\", \"c\", \"d\", \"e\")",
                "\(name)(nil)",
            ]

            for payload in payloads {
                let parsed = parser.parse(payload)
                totalEvaluations += 1

                #expect(parsed.modifiers.count <= ModifierParser.maxModifiersPerStyle)
                #expect(parsed.issues.count <= ModifierSyntaxParser.maxParseIssues + parsed.modifiers.count)
                for mod in parsed.modifiers {
                    #expect(mod.rawSyntax.count <= ModifierResolutionIssue.maxRawSyntaxLength)
                }
                for issue in parsed.issues {
                    #expect(issue.rawSyntax.count <= ModifierResolutionIssue.maxRawSyntaxLength)
                }
            }
        }

        let elapsed = start.duration(to: clock.now)
        #expect(totalEvaluations == modifierNames.count * 10)
        #expect(elapsed < .seconds(30), "All-modifier fuzz sweep took too long (\(elapsed))")
    }

    // MARK: - #1594 & #1596: Multi-Arg foregroundStyle on <Text> + Deprecated Wrapper Cleanup

    @Test("#1594: 1-arg foregroundStyle applies directly to Text while 2-arg and 3-arg fall through to View.foregroundStyle with zero warnings")
    func issue1594_multiArgForegroundStyleOnTextFallsThroughToViewModifier() async throws {
        let parser = makeStandardParser()

        // 1-arg foregroundStyle applies directly on SwiftUI.Text without tripping the view barrier.
        let singleStyle = parser.parse("bold().foregroundStyle(.red).italic()")
        #expect(!singleStyle.hasIssues)
        let singleEvents = await captureDiagnostics {
            let (_, remaining) = singleStyle.applyToText(SwiftUI.Text("Primary"))
            #expect(remaining.modifiers.isEmpty)
        }
        #expect(singleEvents.filter { $0.category == .modifier }.isEmpty)

        // 2-arg foregroundStyle falls through cleanly to View.foregroundStyle(_:_:) with zero warnings.
        let twoArgStyle = parser.parse("bold().foregroundStyle(.red, .blue).padding(4)")
        #expect(!twoArgStyle.hasIssues)
        let twoArgEvents = await captureDiagnostics {
            let (_, remaining) = twoArgStyle.applyToText(SwiftUI.Text("Two-Tone"))
            #expect(remaining.modifiers.count == 2)
            #expect(remaining.modifiers[0].modifier is ForegroundStyleModifier)
            #expect(remaining.modifiers[1].modifier is PaddingModifier)
        }
        #expect(twoArgEvents.filter { $0.category == .modifier }.isEmpty)

        // 3-arg foregroundStyle falls through cleanly to View.foregroundStyle(_:_:_:) with zero warnings.
        let threeArgStyle = parser.parse("foregroundStyle(.red, .green, .blue)")
        #expect(!threeArgStyle.hasIssues)
        let threeArgEvents = await captureDiagnostics {
            let (_, remaining) = threeArgStyle.applyToText(SwiftUI.Text("Tri-Tone"))
            #expect(remaining.modifiers.count == 1)
            #expect(remaining.modifiers[0].modifier is ForegroundStyleModifier)
        }
        #expect(threeArgEvents.filter { $0.category == .modifier }.isEmpty)

        // Rendering <Text style="bold().foregroundStyle(.red, .blue)"> produces a valid image with zero diagnostics.
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()
        let textNode = FyreNode(
            id: 95_001,
            kind: .element,
            tagName: "Text",
            attributes: [
                "verbatim": "Hierarchical",
                "style": "bold().foregroundStyle(.red, .blue)",
            ]
        )
        let renderEvents = await captureDiagnostics {
            let renderer = ImageRenderer(
                content: NodeView(node: textNode)
                    .environment(engine)
                    .environment(engine.modifierParser)
                    .environment(session)
                    .environment(\.fyreContext, FyreRenderContext(session: session, engine: engine, node: textNode))
                    .frame(width: 200, height: 60)
            )
            #expect(renderer.cgImage != nil)
        }
        #expect(renderEvents.filter { $0.nodeSummary == FyreDiagnostics.describe(textNode) || $0.category == .modifier }.isEmpty)
        #expect(session.debugDiagnostics.isEmpty)
        await engine.shutdown()
    }

    @Test("#1596: Deprecated wrapper cleanup preserves 0-arg frame() and rejects removed pre-floor APIs cleanly")
    func issue1596_deprecatedWrapperCleanupBehavior() throws {
        let parser = makeStandardParser()

        // 0-arg frame() parses and resolves cleanly without calling deprecated View.frame().
        let emptyFrame = parser.parse("frame()")
        #expect(!emptyFrame.hasIssues)
        #expect(emptyFrame.modifiers.first?.viewModifier?.modifier is FrameModifier)

        // Deprecated accessibility(selectionIdentifier:) is rejected with FYRE-MOD-002.
        let selID = parser.parse(#"accessibility(selectionIdentifier: "sel")"#)
        #expect(selID.modifiers.first?.viewModifier == nil)
        #expect(selID.modifiers.first?.issue?.code == "FYRE-MOD-002")

        // Deprecated EventModifiers.function is rejected cleanly.
        #if os(iOS) || os(macOS)
        let fnExpr = try #require(ModifierSyntaxParser.parseExpression(".function"))
        #expect(EventModifiers(syntax: fnExpr) == nil)
        #endif

        // Deprecated actionSheet and menuButtonStyle are no longer registered.
        let registry = FyreElementRegistry.standard()
        #expect(!registry.hasAnyModifier(named: "actionSheet"))
        #expect(!registry.hasAnyModifier(named: "menuButtonStyle"))
    }
}
