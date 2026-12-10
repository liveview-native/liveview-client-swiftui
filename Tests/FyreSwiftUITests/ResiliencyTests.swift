import Foundation
import Observation
import SwiftUI
import Synchronization
#if os(macOS)
import AppKit
#endif
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

private final class EnvProbeRecorder: Sendable {
    private struct State: Sendable {
        var modifierNodeIDs: [FyreNodeID] = []
        var contextNodeIDs: [FyreNodeID] = []
        var enabledStates: [FyreNodeID: Bool] = [:]
    }

    private let state = Mutex(State())

    func recordModifier(nodeID: FyreNodeID?, contextNodeID: FyreNodeID?) {
        state.withLock { s in
            if let nodeID { s.modifierNodeIDs.append(nodeID) }
            if let contextNodeID { s.contextNodeIDs.append(contextNodeID) }
        }
    }

    func recordEnabled(nodeID: FyreNodeID, isEnabled: Bool) {
        state.withLock { $0.enabledStates[nodeID] = isEnabled }
    }

    var modifierNodeIDs: [FyreNodeID] { state.withLock { $0.modifierNodeIDs } }
    var contextNodeIDs: [FyreNodeID] { state.withLock { $0.contextNodeIDs } }
    var enabledStates: [FyreNodeID: Bool] { state.withLock { $0.enabledStates } }
}

@MainActor
private struct NodeEnvProbeModifier: RuntimeViewModifier {
    static var baseName: String { "nodeEnvProbe" }
    static var activeRecorder: EnvProbeRecorder?

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        NodeEnvProbeBody(content: content)
    }
}

private struct NodeEnvProbeBody<Content: View>: View {
    let content: Content
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let _ = NodeEnvProbeModifier.activeRecorder?.recordModifier(
            nodeID: node?.id,
            contextNodeID: fyreContext.node?.id
        )
        content.background(SwiftUI.Color.clear)
    }
}

private struct DisabledEnvProbeView: View {
    let node: FyreNode
    let recorder: EnvProbeRecorder
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let _ = recorder.recordEnabled(nodeID: node.id, isEnabled: isEnabled)
        SwiftUI.Text("Probe \(node.id)")
    }
}

@Observable
@MainActor
private final class FyreViewMountState {
    var isMounted: Bool = true
}

private struct FyreViewToggleHost: View {
    let mountState: FyreViewMountState
    let url: URL
    let engine: FyreEngine

    var body: some View {
        if mountState.isMounted {
            FyreView(url: url, engine: engine)
        } else {
            SwiftUI.EmptyView()
        }
    }
}

private final class SlowCreateTabHost: FyreEngineHost, Sendable {
    private struct State: Sendable {
        var holdGate: CheckedContinuation<Void, Never>?
        var enteredGate: CheckedContinuation<Void, Never>?
        var isHolding: Bool = true
        var closedTabs: [FyreTabID] = []
    }

    private let inner = ProgrammaticMockHost()
    private let state = Mutex(State())

    var delegate: (any FyreHostDelegate)? {
        get { inner.delegate }
        set { inner.delegate = newValue }
    }

    var openTabs: [FyreTabID] { inner.openTabs }
    var closedTabs: [FyreTabID] { state.withLock { $0.closedTabs } }

    func waitUntilCreateTabEntered() async {
        let already = state.withLock { $0.holdGate != nil }
        if already { return }
        await withCheckedContinuation { cont in
            let resumeNow = state.withLock { s -> Bool in
                if s.holdGate != nil { return true }
                s.enteredGate = cont
                return false
            }
            if resumeNow { cont.resume() }
        }
    }

    func releaseCreateTab() {
        let cont = state.withLock { s -> CheckedContinuation<Void, Never>? in
            s.isHolding = false
            let c = s.holdGate
            s.holdGate = nil
            return c
        }
        cont?.resume()
    }

    func start() async throws { try await inner.start() }
    func shutdown() async { await inner.shutdown() }

    func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID {
        let shouldHold = state.withLock { $0.isHolding }
        if shouldHold {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let (entered, releaseNow) = state.withLock { s -> (CheckedContinuation<Void, Never>?, Bool) in
                    if !s.isHolding { return (nil, true) }
                    s.holdGate = cont
                    let e = s.enteredGate
                    s.enteredGate = nil
                    return (e, false)
                }
                if releaseNow { cont.resume() } else { entered?.resume() }
            }
        }
        return try await inner.createTab(initialURL: initialURL, geometry: geometry)
    }

    func closeTab(_ tabID: FyreTabID) async {
        state.withLock { $0.closedTabs.append(tabID) }
        await inner.closeTab(tabID)
    }

    func navigate(tabID: FyreTabID, url: URL) async { await inner.navigate(tabID: tabID, url: url) }
    func reload(tabID: FyreTabID) async { await inner.reload(tabID: tabID) }
    func goBack(tabID: FyreTabID) async { await inner.goBack(tabID: tabID) }
    func goForward(tabID: FyreTabID) async { await inner.goForward(tabID: tabID) }
    func goHistory(tabID: FyreTabID, delta: Int) async { await inner.goHistory(tabID: tabID, delta: delta) }
    func requestResync(tabID: FyreTabID) async { await inner.requestResync(tabID: tabID) }
    func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async { await inner.dispatchInput(tabID: tabID, event: event) }
    func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async { await inner.respondToDialog(requestID: requestID, response: response) }
    func notifyLayoutUpdated(tabID: FyreTabID) async { await inner.notifyLayoutUpdated(tabID: tabID) }
    func setVisibility(tabID: FyreTabID, visible: Bool) async { await inner.setVisibility(tabID: tabID, visible: visible) }
    func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async { await inner.setViewport(tabID: tabID, metrics: metrics) }
    func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async { await inner.setCSSEnv(tabID: tabID, env: env) }
    func setPreferences(_ preferences: FyreUserPreferences) async { await inner.setPreferences(preferences) }
    func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async { await inner.notifyMemoryPressure(level) }
    func flushStorage() async { await inner.flushStorage() }
    func registerCapability(_ provider: any FyreCapabilityProvider) async { await inner.registerCapability(provider) }
    func unregisterCapability(id: String) async { await inner.unregisterCapability(id: id) }
}

private enum MockViewBuildError: Error, LocalizedError {
    case boom

    var errorDescription: String? {
        "Simulated view construction failure"
    }
}

@MainActor
private func waitUntil(
    maxAttempts: Int = 250,
    condition: @MainActor () -> Bool
) async -> Bool {
    if condition() {
        return true
    }
    for attempt in 0..<maxAttempts {
        await Task.yield()
        if condition() {
            return true
        }
        if attempt >= 20 {
            try? await Task.sleep(nanoseconds: 1_000_000)
            if condition() {
                return true
            }
        }
    }
    return condition()
}

@Suite("Browser-Grade Resiliency & Navigation Recovery Tests")
@MainActor
struct ResiliencyTests {

    // MARK: - 1. Detached Rendering (Zero Environment Objects)

    @Test("Views and presentation modifiers render safely when completely detached from FyreEngine and FyreTabSession")
    func detachedViewsAndModifiersRenderWithoutCrashing() throws {
        var nextID: FyreNodeID = 1
        let vml = """
        <NavigationStack id="detached-nav">
            <Form>
                <Section>
                    <VStack spacing="8" style="padding(12).opacity(0.9)">
                        <Text style="font(.headline).bold()">Detached Heading</Text>
                        <Image systemName="star.fill" />
                        <Button id="detached-btn"><Text>Tap Me</Text></Button>
                        <TextField value="hello" prompt="Name" />
                        <SecureField value="secret" prompt="Password" />
                        <TextEditor value="notes" />
                        <Toggle isOn="true"><Text>Enabled</Text></Toggle>
                        <Slider value="50" lowerBound="0" upperBound="100" />
                        <Stepper value="3" lowerBound="0" upperBound="10"><Text>Steps</Text></Stepper>
                        <Picker selection="a"><Text tag="a">A</Text><Text tag="b">B</Text></Picker>
                        <DatePicker selection="2026-06-01T00:00:00Z"><Text>Date</Text></DatePicker>
                        <ColorPicker selection="#3366FF"><Text>Color</Text></ColorPicker>
                        <Table>
                            <TableColumn title="Col 1" />
                            <TableRow><Text>Row 1</Text></TableRow>
                        </Table>
                    </VStack>
                </Section>
            </Form>
        </NavigationStack>
        """
        let subtree = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        let detachedRoot = FyreNode(subtree: subtree)

        // Render NodeView directly with ZERO FyreEngine / FyreTabSession / ModifierParser in SwiftUI environment.
        let bareRenderer = ImageRenderer(
            content: NodeView(node: detachedRoot)
                .frame(width: 500, height: 600)
        )
        #expect(bareRenderer.cgImage != nil)

        // Also render each concrete view and presentation modifier directly with zero Fyre environment objects.
        let sampleNode = FyreNode(
            id: 999,
            kind: .element,
            tagName: "VStack",
            attributes: ["isPresented": "true", "style": "sheet(isPresented: $isPresented, content: modal).alert(\"Title\", isPresented: $isPresented, actions: actions, message: msg).popover(isPresented: $isPresented, content: pop)"]
        )
        let parsed = ModifierParser.parseStatic(sampleNode.style ?? "")
        let modifierRenderer = ImageRenderer(
            content: SwiftUI.Text("Detached Modifier Target")
                .modifier(parsed.allAsViewModifiers)
                .frame(width: 300, height: 200)
        )
        #expect(modifierRenderer.cgImage != nil)

        // ViewReference with no FyreNode in environment degrades safely to EmptyView.
        let viewRefRenderer = ImageRenderer(
            content: SwiftUI.VStack {
                ViewReference(reference: "missingSlot")
                SwiftUI.Text("Sibling still renders")
            }
            .frame(width: 240, height: 80)
        )
        #expect(viewRefRenderer.cgImage != nil)
    }

    // MARK: - 2. Central Throwing View Error Boundary

    @Test("Throwing view registered on FyreElementRegistry falls back to children and records diagnostic without affecting siblings")
    func throwingViewFallsBackGracefullyAndRecordsDiagnostic() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            let host = LocalVMLMockHost()
            let registry = FyreElementRegistry.standard()
            registry.registerThrowingView("ExplodingWidget") { _ in
                throw MockViewBuildError.boom
            }

            // Direct registry boundary test.
            let childText = FyreNode(id: 2, kind: .text, textValue: "Safe fallback content")
            let explodingNode = FyreNode(id: 1, kind: .element, tagName: "ExplodingWidget", children: [childText])
            var caughtError: (any Error)?
            let fallbackView = registry.renderView(for: explodingNode) { error in
                caughtError = error
            }
            #expect(fallbackView != nil)
            #expect(caughtError is MockViewBuildError)

            // End-to-end FyreView render with a throwing widget next to healthy siblings.
            let vml = """
            <VStack spacing="12" style="padding(16)">
                <ExplodingWidget id="bad-widget">
                    <Text>Recovered Child Text</Text>
                </ExplodingWidget>
                <Button id="healthy-sibling">
                    <Text>Still Works</Text>
                </Button>
            </VStack>
            """
            host.registerRoute("/resilient", vml: vml)

            let engine = FyreEngine(host: host, registry: registry)
            let url = try #require(URL(string: "https://fyre.local/resilient"))
            let session = try await engine.openTab(url: url)
            #expect(await waitUntil { session.store.root != nil } == true)

            let renderer = ImageRenderer(
                content: FyreView(session: session)
                    .frame(width: 400, height: 300)
            )
            #expect(renderer.cgImage != nil)

            let recordedViewError = await waitUntil {
                session.debugDiagnostics.contains { $0.category == "view" && $0.message.contains("ExplodingWidget") }
            }
            #expect(recordedViewError == true)

            await engine.shutdown()
        }
    }

    // MARK: - 3. Adversarial Markup, NaN, Inverted Ranges & Broken Modifiers

    @Test("Adversarial NaN/inverted numeric attributes, empty/oversized Tables, and broken modifiers never crash SwiftUI")
    func adversarialMarkupAndBrokenModifiersDegradeGracefully() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            let host = LocalVMLMockHost()
            let adversarialVML = """
            <ScrollView>
                <VStack spacing="NaN" style="padding(-24).frame(width: NaN, minWidth: 500, maxWidth: 100).blur(radius: -50).shadow(radius: -10, x: NaN, y: inf).cornerRadius(-12).opacity(NaN).scaleEffect(NaN).aspectRatio(-3).totallyUnknownModifier(123).opacity(0.75)">
                    <Slider value="NaN" lowerBound="100" upperBound="0" step="-2" />
                    <Stepper value="inf" lowerBound="10" upperBound="2" step="0"><Text>Bad Stepper</Text></Stepper>
                    <Gauge value="NaN" min="5" max="1"><Text>Bad Gauge</Text></Gauge>
                    <ProgressView value="NaN" total="0" />
                    <ProgressView value="-5" total="-10" />
                    <DatePicker selection="not-a-date" start="2027-01-01T00:00:00Z" end="2020-01-01T00:00:00Z"><Text>Inverted Dates</Text></DatePicker>
                    <Table />
                    <Table>
                        <TableColumn title="C1" /><TableColumn title="C2" /><TableColumn title="C3" />
                        <TableColumn title="C4" /><TableColumn title="C5" /><TableColumn title="C6" />
                        <TableColumn title="C7" /><TableColumn title="C8" /><TableColumn title="C9" />
                        <TableColumn title="C10" /><TableColumn title="C11" /><TableColumn title="C12" />
                        <TableRow><Text>Row</Text></TableRow>
                    </Table>
                    <UnknownCustomTag foo="bar">
                        <Text style="bogusTextModifier(999).bold()">Still Visible Inside Unknown Tag</Text>
                    </UnknownCustomTag>
                </VStack>
            </ScrollView>
            """
            host.registerRoute("/adversarial", vml: adversarialVML)

            let engine = FyreEngine(host: host, registry: .standard())
            let url = try #require(URL(string: "https://fyre.local/adversarial"))
            let session = try await engine.openTab(url: url)
            #expect(await waitUntil { session.store.root != nil } == true)

            // Verify valid modifiers survive alongside bad ones, and unresolved names are captured cleanly.
            let parsed = engine.modifierParser.parse("totallyUnknownModifier(123).opacity(0.75).blur(radius: -50)")
            #expect(parsed.unresolvedModifierNames == ["totallyUnknownModifier"])
            #expect(parsed.allAsViewModifiers.modifiers.count == 2)

            let renderer = ImageRenderer(
                content: FyreView(session: session)
                    .frame(width: 640, height: 800)
            )
            #expect(renderer.cgImage != nil)

            let recordedModifierDiag = await waitUntil {
                session.debugDiagnostics.contains {
                    $0.category == "modifier" && $0.message.contains("totallyUnknownModifier")
                }
            }
            #expect(recordedModifierDiag == true)

            await engine.shutdown()
        }
    }

    // MARK: - 4. Central Safe Attribute Extractors & FyreRenderContext.detached

    @Test("FyreNode safe attribute extractors reject NaN/infinity and normalize inverted ranges")
    func safeAttributeExtractorsValidateInputs() {
        let node = FyreNode(
            id: 1,
            kind: .element,
            tagName: "Slider",
            attributes: [
                "nanVal": "NaN",
                "infVal": "inf",
                "negVal": "-5.5",
                "zeroVal": "0",
                "goodVal": " 42.5 ",
                "min": "100",
                "max": "10",
                "overflowMin": "-1e308",
                "overflowMax": "1e308",
                "href": " /detail/1 ",
                "badURL": "   ",
            ]
        )

        #expect(node.finiteDouble(for: "nanVal") == nil)
        #expect(node.finiteDouble(for: "infVal") == nil)
        #expect(node.finiteDouble(for: "goodVal") == 42.5)
        #expect(node.finiteCGFloat(for: "goodVal") == 42.5)

        #expect(node.nonNegativeCGFloat(for: "negVal") == nil)
        #expect(node.nonNegativeCGFloat(for: "zeroVal") == 0)
        #expect(node.positiveDouble(for: "zeroVal") == nil)
        #expect(node.positiveDouble(for: "goodVal") == 42.5)

        #expect(node.clampedDouble(for: "goodVal", in: 0...10) == 10)
        #expect(node.clampedDouble(for: "nanVal", in: 0...10) == nil)

        // Inverted min=100, max=10 normalizes cleanly to 10...100.
        #expect(node.safeClosedRange(minAttribute: "min", maxAttribute: "max") == 10.0...100.0)
        // Infinite span (-1e308...1e308) falls back cleanly to default 0...1.
        #expect(node.safeClosedRange(minAttribute: "overflowMin", maxAttribute: "overflowMax", defaultMin: 0, defaultMax: 1) == 0.0...1.0)

        let base = URL(string: "https://fyre.local/root")
        #expect(node.safeURL(for: "href", relativeTo: base)?.absoluteString == "https://fyre.local/detail/1")
        #expect(node.safeURL(for: "badURL", relativeTo: base) == nil)
    }

    @Test("FyreRenderContext.detached safely no-ops all dispatch helpers")
    func detachedRenderContextSafelyNoOps() {
        let detached = FyreRenderContext.detached
        #expect(detached.isAttached == false)
        #expect(detached.session == nil)
        #expect(detached.engine == nil)
        #expect(detached.modifierParser == nil)
        #expect(detached.node == nil)

        // None of these should trap or crash.
        detached.activate(1)
        detached.editControl(1, state: .checked(true))
        detached.setFocus(1)
        detached.setHover(1, isHovering: true)
        detached.dispatchCustomEvent(1, name: "tap")
        detached.dispatchCustomEvent(1, name: "tap", detail: ["k": "v"])
        detached.updateBinding(1, attributeName: "value", value: "abc", eventName: "change")
        if let url = URL(string: "https://fyre.local/test") {
            detached.navigate(to: url)
        }
        detached.recordDiagnostic("Detached warning", category: "test")
    }

    // MARK: - 5. Non-Blocking Navigation Error Banner Recovery

    @Test("Failed navigation from an already-loaded screen keeps root interactive with a dismissible error banner")
    func failedNavigationKeepsExistingScreenInteractive() async throws {
        let host = LocalVMLMockHost()
        host.registerRoute("/home", vml: "<VStack><Text>Home Screen</Text></VStack>")

        let engine = FyreEngine(host: host, registry: .standard())
        let homeURL = try #require(URL(string: "https://fyre.local/home"))
        let missingURL = try #require(URL(string: "https://fyre.local/does-not-exist"))

        let session = try await engine.openTab(url: homeURL)
        #expect(await waitUntil { session.store.root != nil } == true)

        // Navigate to a broken/unregistered route.
        session.navigate(to: missingURL)
        #expect(await waitUntil { session.lastNavigationError != nil } == true)
        #expect(session.store.root != nil)

        // FyreView renders existing root plus the non-blocking top error banner.
        let bannerRenderer = ImageRenderer(
            content: FyreView(session: session)
                .frame(width: 500, height: 400)
        )
        #expect(bannerRenderer.cgImage != nil)

        // Dismissing clears the banner while keeping the loaded page alive.
        session.clearNavigationError()
        #expect(session.lastNavigationError == nil)
        #expect(session.store.root != nil)

        await engine.shutdown()
    }

    // MARK: - 6. Multi-Level NavigationStack Pop-to-Root Regression

    @Test("NavigationStack pushes Detail #1 -> Detail #2 and pops cleanly back to root on presentationHint: .popToRoot")
    func navigationStackPushAndPopToRoot() async throws {
        let host = LocalVMLMockHost()
        let rootVML = """
        <NavigationStack id="preview-nav" navigationTitle="Root">
            <VStack><Text>Root Screen</Text></VStack>
        </NavigationStack>
        """
        let detail1VML = """
        <NavigationStack id="preview-nav" navigationTitle="Detail #1">
            <VStack><Text>Detail Screen #1</Text></VStack>
        </NavigationStack>
        """
        let detail2VML = """
        <NavigationStack id="preview-nav" navigationTitle="Detail #2">
            <VStack><Text>Detail Screen #2</Text></VStack>
        </NavigationStack>
        """
        host.registerRoute("/navigation", vml: rootVML)

        let engine = FyreEngine(host: host, registry: .standard())
        let rootURL = try #require(URL(string: "https://fyre.local/navigation"))
        let detail1URL = try #require(URL(string: "https://fyre.local/detail/1"))
        let detail2URL = try #require(URL(string: "https://fyre.local/detail/2"))

        let session = try await engine.openTab(url: rootURL)
        #expect(await waitUntil { session.store.root != nil } == true)
        #expect(session.navigation.path.isEmpty)

        // Depth 0 -> 1 (Detail #1)
        _ = host.loadVML(detail1VML, into: session.id, url: detail1URL, presentationHint: .push)
        #expect(await waitUntil { session.navigation.path.count == 1 } == true)
        #expect(
            ImageRenderer(content: FyreView(session: session).frame(width: 700, height: 500)).cgImage != nil
        )

        // Depth 1 -> 2 (Detail #2)
        _ = host.loadVML(detail2VML, into: session.id, url: detail2URL, presentationHint: .push)
        #expect(await waitUntil { session.navigation.path.count == 2 } == true)
        #expect(
            ImageRenderer(content: FyreView(session: session).frame(width: 700, height: 500)).cgImage != nil
        )

        // Depth 2 -> 0 (Pop to Root)
        _ = host.loadVML(rootVML, into: session.id, url: rootURL, presentationHint: .popToRoot)
        #expect(await waitUntil { session.navigation.path.isEmpty && session.navigation.rootEntry?.url == rootURL } == true)
        #expect(session.store.root?.textContent.contains("Root Screen") == true)
        #expect(
            ImageRenderer(
                content: SwiftUI.NavigationSplitView {
                    SwiftUI.Text("Sidebar")
                } detail: {
                    FyreView(session: session)
                }
                .frame(width: 800, height: 500)
            ).cgImage != nil
        )

        await engine.shutdown()
    }

    #if os(macOS)
    @Test("Live macOS NSHostingView NavigationStack popToRoot actually clicks Pop to Root and returns UI to root")
    func liveMacOSNavigationStackPopToRoot() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = LocalVMLMockHost()
        let rootVML = """
        <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
            <Form style="formStyle(.grouped)">
                <Section>
                    <Text template="header">Push Stack</Text>
                    <Button id="btn-nav-detail-1" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Text>ROOT_MARKER</Text>
                        </HStack>
                    </Button>
                    <Button id="btn-nav-detail-2" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Text>Jump Detail 2</Text>
                        </HStack>
                    </Button>
                </Section>
            </Form>
        </NavigationStack>
        """
        let detail1VML = """
        <NavigationStack id="preview-nav" navigationTitle="Detail #1">
            <ScrollView style='navigationTitle("Detail #1")'>
                <VStack spacing="20" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                    <VStack spacing="12" style="padding(28).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                        <Text style="font(.title2).bold()">DETAIL1_MARKER</Text>
                        <HStack spacing="12" style="padding(.top, 8)">
                            <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent).controlSize(.large)">
                                <Text>Push Detail #2</Text>
                            </Button>
                        </HStack>
                    </VStack>
                </VStack>
            </ScrollView>
        </NavigationStack>
        """
        let detail2VML = """
        <NavigationStack id="preview-nav" navigationTitle="Detail #2">
            <ScrollView style='navigationTitle("Detail #2")'>
                <VStack spacing="20" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                    <VStack spacing="12" style="padding(28).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                        <Text style="font(.title2).bold()">DETAIL2_MARKER</Text>
                        <HStack spacing="12" style="padding(.top, 8)">
                            <Button id="btn-nav-back" style="buttonStyle(.bordered).controlSize(.large)">
                                <Text>Back to Detail #1</Text>
                            </Button>
                            <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent).controlSize(.large)">
                                <Text>Pop to Root</Text>
                            </Button>
                        </HStack>
                    </VStack>
                </VStack>
            </ScrollView>
        </NavigationStack>
        """

        let rootURL = try #require(URL(string: "https://fyre.local/navigation"))
        let detail1URL = try #require(URL(string: "https://fyre.local/detail/1"))
        let detail2URL = try #require(URL(string: "https://fyre.local/detail/2"))

        host.registerRoute("/navigation", vml: rootVML)
        let engine = FyreEngine(host: host, registry: .standard())

        let activatedIDs = Mutex<[String]>([])
        host.onInput { localHost, tabID, event in
            guard case .activate(let nodeID) = event,
                  let root = localHost.currentRoot(for: tabID)
            else { return }
            func find(_ id: FyreNodeID, in n: FyreSubtreeNode) -> FyreSubtreeNode? {
                if n.id == id { return n }
                for c in n.children { if let m = find(id, in: c) { return m } }
                return nil
            }
            guard let el = find(nodeID, in: root), let elID = el.attributes["id"] else { return }
            activatedIDs.withLock { $0.append(elID) }
            switch elID {
            case "btn-nav-detail-1":
                _ = localHost.loadVML(detail1VML, into: tabID, url: detail1URL, presentationHint: .push)
            case "btn-nav-detail-2":
                _ = localHost.loadVML(detail2VML, into: tabID, url: detail2URL, presentationHint: .push)
            case "btn-nav-pop-root":
                _ = localHost.loadVML(rootVML, into: tabID, url: rootURL, presentationHint: .popToRoot)
            default:
                break
            }
        }

        let session = try await engine.openTab(url: rootURL)
        #expect(await waitUntil { session.store.root != nil } == true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        func spinRunLoopOnce() {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.015))
        }
        func pumpUI(_ ticks: Int = 15) async {
            for _ in 0..<ticks {
                spinRunLoopOnce()
                try? await Task.sleep(for: .milliseconds(15))
            }
        }

        @MainActor
        func liveRenderedTexts() -> [String] {
            guard let root = session.store.root else { return [] }
            var result: [String] = []
            @MainActor
            func walk(_ n: FyreNode) {
                if n.tagName == "Text", session.geometry.isRendered(n.id) {
                    result.append(n.textContent)
                }
                for c in n.children { walk(c) }
            }
            walk(root)
            return result
        }

        @MainActor
        func findLiveElementID(_ elementID: String) -> FyreNodeID? {
            guard let root = session.store.root else { return nil }
            @MainActor
            func walk(_ n: FyreNode) -> FyreNodeID? {
                if n.kind == .element && n.attributeValue(for: "id") == elementID { return n.id }
                for c in n.children { if let m = walk(c) { return m } }
                return nil
            }
            return walk(root)
        }

        struct FixedPreviewShell: View {
            let session: FyreTabSession
            @State var showInspector = false
            var body: some View {
                SwiftUI.NavigationSplitView {
                    SwiftUI.List {
                        SwiftUI.Text("Navigation & Sheets")
                    }
                    .listStyle(.sidebar)
                    .navigationTitle("Fyre")
                } detail: {
                    SwiftUI.VStack(spacing: 0) {
                        FyreView(session: session)
                            .id(session.id)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(SwiftUI.Color(nsColor: .windowBackgroundColor))
                        SwiftUI.Divider()
                        SwiftUI.Text("Status: \(session.navigation.path.count)")
                            .padding(6)
                    }
                    .navigationTitle("Navigation & Sheets")
                    .navigationSubtitle(session.navigation.path.last?.url.path ?? "/navigation")
                    .toolbar {
                        SwiftUI.ToolbarItem(placement: .automatic) {
                            if session.navigation.path.count > 0 {
                                SwiftUI.Button("Back") {
                                    session.goBack()
                                }
                            }
                        }
                        SwiftUI.ToolbarItem(placement: .automatic) {
                            SwiftUI.Button("Inspector") {
                                showInspector.toggle()
                            }
                        }
                    }
                }
                .inspector(isPresented: $showInspector) {
                    SwiftUI.Text("Inspector")
                }
            }
        }

        let hosting = NSHostingView(
            rootView: FixedPreviewShell(session: session)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 1120, height: 760)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 1120, height: 760),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        await pumpUI(20)

        // Depth 0 -> 1 -> 2
        let btn1ID = try #require(findLiveElementID("btn-nav-detail-1"))
        session.activate(btn1ID)
        await pumpUI(20)
        #expect(session.navigation.path.count == 1)
        #expect(liveRenderedTexts().contains("DETAIL1_MARKER"))

        let btn2ID = try #require(findLiveElementID("btn-nav-detail-2"))
        session.activate(btn2ID)
        await pumpUI(20)
        #expect(session.navigation.path.count == 2)
        #expect(liveRenderedTexts().contains("DETAIL2_MARKER"))

        // Real mouse click on Pop to Root!
        let popID = try #require(findLiveElementID("btn-nav-pop-root"))
        let popBox = try #require(session.geometry.layoutBox(for: popID))
        let winH = window.contentView?.bounds.height ?? 760
        // Account for macOS titlebar height (NSWindow frame height - contentLayoutRect height)
        let titlebarH = window.frame.height - window.contentLayoutRect.height
        let clickPt = NSPoint(
            x: popBox.x + popBox.width / 2.0,
            y: winH - (popBox.y + popBox.height / 2.0) + titlebarH
        )
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: clickPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ), let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: clickPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.02,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) {
            window.sendEvent(down)
            window.sendEvent(up)
        }
        await pumpUI(25)

        let finalTexts = liveRenderedTexts()
        #expect(activatedIDs.withLock { $0 } == ["btn-nav-detail-1", "btn-nav-detail-2", "btn-nav-pop-root"])
        #expect(session.navigation.path.isEmpty)
        #expect(finalTexts.contains("ROOT_MARKER"))

        // Also test jumping directly from Root -> Detail #2 -> Pop to Root (depth 1 -> 0).
        let direct2ID = try #require(findLiveElementID("btn-nav-detail-2"))
        session.activate(direct2ID)
        await pumpUI(20)
        #expect(session.navigation.path.count == 1)
        #expect(liveRenderedTexts().contains("DETAIL2_MARKER"))

        let popID2 = try #require(findLiveElementID("btn-nav-pop-root"))
        session.activate(popID2)
        await pumpUI(25)
        #expect(session.navigation.path.isEmpty)
        #expect(liveRenderedTexts().contains("ROOT_MARKER"))

        window.orderOut(nil)
        await engine.shutdown()
        }
    }

    @Test("Live macOS NSHostingView sheet presentation from Root and Detail #1")
    func liveMacOSSheetPresentation() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = LocalVMLMockHost()
        let rootVML = """
        <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
            <Form style="formStyle(.grouped)">
                <Section>
                    <Button id="btn-nav-detail-1" style="buttonStyle(.plain)">
                        <HStack><Text>Detail Screen #1</Text></HStack>
                    </Button>
                    <Button id="btn-nav-sheet" style="buttonStyle(.plain)">
                        <HStack><Text>Present Native Sheet</Text></HStack>
                    </Button>
                </Section>
            </Form>
        </NavigationStack>
        """
        let detail1VML = """
        <NavigationStack id="preview-nav" navigationTitle="Detail #1">
            <ScrollView style='navigationTitle("Detail #1")'>
                <VStack spacing="20" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                    <VStack spacing="12" style="padding(28).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                        <Text style="font(.title2).bold()">Detail Screen #1</Text>
                        <HStack spacing="12" style="padding(.top, 8)">
                            <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent).controlSize(.large)">
                                <Label systemImage="arrow.right.circle"><Text>Push Detail #2</Text></Label>
                            </Button>
                            <Button id="btn-nav-sheet" style="buttonStyle(.bordered).controlSize(.large)">
                                <Text>Open Sheet</Text>
                            </Button>
                        </HStack>
                    </VStack>
                </VStack>
            </ScrollView>
        </NavigationStack>
        """
        let sheetVML = """
        <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
            <VStack spacing="16" style='padding(32).frame(minWidth: 380).navigationTitle("Modal Sheet")'>
                <Text style="font(.title2).bold()">SHEET_MARKER</Text>
                <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent).controlSize(.large)">
                    <Text>Dismiss</Text>
                </Button>
            </VStack>
        </NavigationStack>
        """

        let rootURL = try #require(URL(string: "https://fyre.local/navigation"))
        let detail1URL = try #require(URL(string: "https://fyre.local/detail/1"))
        let sheetURL = try #require(URL(string: "https://fyre.local/navigation/sheet"))

        host.registerRoute("/navigation", vml: rootVML)
        let engine = FyreEngine(host: host, registry: .standard())

        let activatedIDs = Mutex<[String]>([])
        host.onInput { localHost, tabID, event in
            guard case .activate(let nodeID) = event,
                  let root = localHost.currentRoot(for: tabID)
            else { return }
            func find(_ id: FyreNodeID, in n: FyreSubtreeNode) -> FyreSubtreeNode? {
                if n.id == id { return n }
                for c in n.children { if let m = find(id, in: c) { return m } }
                return nil
            }
            guard let el = find(nodeID, in: root), let elID = el.attributes["id"] else { return }
            activatedIDs.withLock { $0.append(elID) }
            switch elID {
            case "btn-nav-detail-1":
                _ = localHost.loadVML(detail1VML, into: tabID, url: detail1URL, presentationHint: .push)
            case "btn-nav-sheet":
                _ = localHost.loadVML(sheetVML, into: tabID, url: sheetURL, presentationHint: .sheet)
            case "btn-nav-dismiss-sheet":
                Task { await localHost.goBack(tabID: tabID) }
            default:
                break
            }
        }

        let session = try await engine.openTab(url: rootURL)
        #expect(await waitUntil { session.store.root != nil } == true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        func spinRunLoopOnce() {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.015))
        }
        func pumpUI(_ ticks: Int = 20) async {
            for _ in 0..<ticks {
                spinRunLoopOnce()
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        @MainActor
        func findLiveElementID(_ elementID: String) -> FyreNodeID? {
            guard let root = session.store.root else { return nil }
            @MainActor
            func walk(_ n: FyreNode) -> FyreNodeID? {
                if n.kind == .element && n.attributeValue(for: "id") == elementID { return n.id }
                for c in n.children { if let m = walk(c) { return m } }
                return nil
            }
            return walk(root)
        }
        @MainActor
        func liveRenderedTexts() -> [String] {
            guard let root = session.store.root else { return [] }
            var result: [String] = []
            @MainActor
            func walk(_ n: FyreNode) {
                if n.tagName == "Text", session.geometry.isRendered(n.id) {
                    result.append(n.textContent)
                }
                for c in n.children { walk(c) }
            }
            walk(root)
            return result
        }

        struct Shell: View {
            let session: FyreTabSession
            @State var showInspector = false
            var body: some View {
                SwiftUI.NavigationSplitView {
                    SwiftUI.List { SwiftUI.Text("Nav") }.listStyle(.sidebar)
                } detail: {
                    SwiftUI.VStack(spacing: 0) {
                        FyreView(session: session).id(session.id)
                        SwiftUI.Divider()
                        SwiftUI.Text("Status: \(session.navigation.path.count)")
                    }
                    .navigationTitle("Nav")
                    .navigationSubtitle(session.navigation.path.last?.url.path ?? "/navigation")
                }
                .inspector(isPresented: $showInspector) { SwiftUI.Text("Inspector") }
            }
        }

        let hosting = NSHostingView(
            rootView: Shell(session: session)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 1120, height: 760)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 1120, height: 760),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        await pumpUI(20)

        // 1. Push Detail #1 FIRST and click "Open Sheet" with a REAL mouse click!
        let d1Btn = try #require(findLiveElementID("btn-nav-detail-1"))
        session.activate(d1Btn)
        await pumpUI(25)
        #expect(session.navigation.path.count == 1)
        #expect(liveRenderedTexts().contains("Detail Screen #1"))

        let d1SheetBtn = try #require(findLiveElementID("btn-nav-sheet"))
        let d1SheetBox = try #require(session.geometry.layoutBox(for: d1SheetBtn))
        let winH = window.contentView?.bounds.height ?? 760
        let titlebarH = window.frame.height - window.contentLayoutRect.height
        let clickPt = NSPoint(
            x: d1SheetBox.x + d1SheetBox.width / 2.0,
            y: winH - (d1SheetBox.y + d1SheetBox.height / 2.0) + titlebarH
        )
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown, location: clickPt, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1.0
        ), let up = NSEvent.mouseEvent(
            with: .leftMouseUp, location: clickPt, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.02, windowNumber: window.windowNumber,
            context: nil, eventNumber: 2, clickCount: 1, pressure: 0.0
        ) {
            window.sendEvent(down)
            window.sendEvent(up)
        }
        await pumpUI(30)

        #expect(session.navigation.activeSheet != nil)
        #expect(window.sheets.count == 1)
        #expect(liveRenderedTexts().contains("SHEET_MARKER"))

        // 2. Dismiss sheet from Detail #1 -> Detail #1 returns live and interactive!
        let dismissID = try #require(findLiveElementID("btn-nav-dismiss-sheet"))
        session.activate(dismissID)
        await pumpUI(30)
        #expect(session.navigation.activeSheet == nil)
        #expect(window.sheets.count == 0)
        #expect(session.navigation.path.count == 1)
        #expect(liveRenderedTexts().contains("Detail Screen #1"))

        // 3. Pop back to Root and open Sheet from Root -> also opens cleanly!
        _ = host.loadVML(rootVML, into: session.id, url: rootURL, presentationHint: .popToRoot)
        await pumpUI(25)
        #expect(session.navigation.path.isEmpty)

        let rootSheetBtn = try #require(findLiveElementID("btn-nav-sheet"))
        session.activate(rootSheetBtn)
        for _ in 0..<60 {
            if session.navigation.activeSheet != nil
                && window.sheets.count == 1
                && liveRenderedTexts().contains("SHEET_MARKER")
            {
                break
            }
            await pumpUI(2)
        }
        #expect(session.navigation.activeSheet != nil)
        #expect(window.sheets.count == 1)
        #expect(liveRenderedTexts().contains("SHEET_MARKER"))

        window.orderOut(nil)
        await engine.shutdown()
        }
    }
    #endif
}

@Suite("FyreDiagnostics & Presentation Watchdog Tests", .serialized)
@MainActor
struct FyreDiagnosticsTests {

    @Test("Emits actionable FYRE-TAG-002 casing suggestion and FYRE-TAG-001 for unknown tags")
    func unknownAndMiscasedTagsEmitActionableDiagnostics() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            var events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                let isOwnedNode = event.nodeSummary?.contains("bad-case") == true
                    || event.nodeSummary?.contains("bad-tag") == true
                    || event.message.contains("vstack")
                    || event.message.contains("NonExistentWidget")
                if isOwnedNode {
                    events.append(event)
                }
            }
            defer {
                FyreDiagnostics.removeObserver(token)
            }

            let host = LocalVMLMockHost()
            host.registerRoute("/diag-tags", vml: """
            <VStack>
                <vstack id="bad-case"><Text>Oops lowercase</Text></vstack>
                <NonExistentWidget id="bad-tag"><Text>Unknown</Text></NonExistentWidget>
            </VStack>
            """)
            let engine = FyreEngine(host: host, registry: .standard())
            let url = try #require(URL(string: "https://fyre.local/diag-tags"))
            let session = try await engine.openTab(url: url)
            #expect(await waitUntil { session.store.root != nil } == true)

            let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 400, height: 300))
            #expect(renderer.cgImage != nil)

            #expect(await waitUntil {
                events.contains { $0.code == "FYRE-TAG-002" && $0.message.contains("vstack") }
                    && events.contains { $0.code == "FYRE-TAG-001" && $0.message.contains("NonExistentWidget") }
            } == true)

            let caseEvent = try #require(events.first { $0.code == "FYRE-TAG-002" && $0.message.contains("vstack") })
            #expect(caseEvent.message.contains("Did you mean '<VStack>'?"))
            #expect(caseEvent.nodeSummary?.contains("bad-case") == true)

            let unknownEvent = try #require(events.first { $0.code == "FYRE-TAG-001" && $0.message.contains("NonExistentWidget") })
            #expect(unknownEvent.message.contains("NonExistentWidget"))
            #expect(unknownEvent.hint?.contains("registerView") == true)

            await engine.shutdown()
        }
    }

    @Test("Distinguishes unknown modifiers (FYRE-MOD-001), bad arguments (FYRE-MOD-002), and ordering mismatches (FYRE-MOD-003)")
    func modifierResolutionDiagnosticsCoverUnknownBadArgsAndOrdering() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            var events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                let isOwned = event.nodeSummary?.contains("t1") == true
                    || event.nodeSummary?.contains("img1") == true
                    || event.message.contains("madeUpModifier")
                    || event.message.contains("notAnArg")
                    || event.message.contains("resizable")
                if isOwned {
                    events.append(event)
                }
            }
            defer {
                FyreDiagnostics.removeObserver(token)
            }

            let host = LocalVMLMockHost()
            host.registerRoute("/diag-mods", vml: """
            <VStack>
                <Text id="t1" style="madeUpModifier(42).opacity(notAnArg: true).bold()">Hello</Text>
                <Image id="img1" systemName="star" style="padding(8).resizable()" />
            </VStack>
            """)
            let engine = FyreEngine(host: host, registry: .standard())
            let url = try #require(URL(string: "https://fyre.local/diag-mods"))
            let session = try await engine.openTab(url: url)
            #expect(await waitUntil { session.store.root != nil } == true)

            let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 400, height: 300))
            #expect(renderer.cgImage != nil)

            #expect(await waitUntil {
                events.contains { $0.code == "FYRE-MOD-001" && $0.message.contains("madeUpModifier") }
                    && events.contains { $0.code == "FYRE-MOD-002" && $0.message.contains("opacity") }
                    && events.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("resizable") }
            } == true)

            await engine.shutdown()
        }
    }

    @Test("Malformed attributes (FYRE-ATTR-001), missing slots (FYRE-TAG-003), and detached contexts (FYRE-ENV-001) emit diagnostics with deduplication")
    func attributeSlotDetachedAndDeduplicationDiagnostics() async {
        await TestGlobalStateGate.withDiagnosticsIsolation {
            var events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                let isOwned = event.nodeSummary?.contains("#77") == true
                    || event.message.contains("missingHeader")
                    || event.message.contains("(77")
                    || event.message.contains("https://fyre.local/detached")
                if isOwned {
                    events.append(event)
                }
            }
            defer {
                FyreDiagnostics.removeObserver(token)
            }

            let node = FyreNode(
                id: 77,
                kind: .element,
                tagName: "Slider",
                attributes: ["value": "NaN", "spacing": "-8", "min": "100", "max": "10", "hex": "0x1p10"]
            )
            #expect(node.finiteDouble(for: "value") == nil)
            #expect(node.finiteDouble(for: "value") == nil) // duplicate — must dedupe!
            #expect(node.finiteDouble(for: "hex") == nil) // C99 hex float rejected!
            #expect(node.nonNegativeCGFloat(for: "spacing") == nil)
            _ = node.safeClosedRange(minAttribute: "min", maxAttribute: "max")
            // Sanitized invalid defaultMin / defaultMax never traps.
            #expect(
                node.safeClosedRange(
                    minAttribute: "missingMin",
                    maxAttribute: "missingMax",
                    defaultMin: .nan,
                    defaultMax: .infinity
                ) == 0.0...1.0
            )

            #expect(await waitUntil {
                events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("value=\"NaN\"") }
                    && events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("hex=\"0x1p10\"") }
                    && events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("negative") }
                    && events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("inverted range") }
            } == true)

            let nanEvents = events.filter { $0.code == "FYRE-ATTR-001" && $0.message.contains("value=\"NaN\"") }
            #expect(nanEvents.count == 1)

            // Missing template slot via ViewReference
            let slotRenderer = ImageRenderer(
                content: ViewReference(reference: "missingHeader")
                    .environment(node)
                    .frame(width: 200, height: 100)
            )
            #expect(slotRenderer.cgImage != nil)
            #expect(await waitUntil {
                events.contains { $0.code == "FYRE-TAG-003" && $0.message.contains("missingHeader") }
            } == true)

            // Detached activation, updateBinding, dispatchCustomEvent, and navigate all emit FYRE-ENV-001.
            FyreRenderContext.detached.activate(77)
            FyreRenderContext.detached.updateBinding(77, attributeName: "value", value: "x", eventName: "change")
            FyreRenderContext.detached.dispatchCustomEvent(77, name: "ping")
            if let url = URL(string: "https://fyre.local/detached") {
                FyreRenderContext.detached.navigate(to: url)
            }
            #expect(events.contains { $0.code == "FYRE-ENV-001" && $0.message.contains("activate(77)") })
            #expect(events.contains { $0.code == "FYRE-ENV-001" && $0.message.contains("updateBinding(77") })
            #expect(events.contains { $0.code == "FYRE-ENV-001" && $0.message.contains("dispatchCustomEvent(77") })
            #expect(events.contains { $0.code == "FYRE-ENV-001" && $0.message.contains("navigate(to:") })
        }
    }

    @Test("Presentation & pop watchdogs flag stalled SwiftUI sheets (FYRE-NAV-001) and stuck destinations (FYRE-NAV-002)")
    func navigationWatchdogsFlagStalledSheetAndPopTransitions() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation {
            var events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                if event.code == "FYRE-NAV-001" || event.code == "FYRE-NAV-002" {
                    events.append(event)
                }
            }
            defer {
                FyreDiagnostics.removeObserver(token)
            }

            let host = LocalVMLMockHost()
            host.registerRoute("/root", vml: "<NavigationStack><VStack><Text>Root</Text></VStack></NavigationStack>")
            let engine = FyreEngine(host: host, registry: .standard())
            let rootURL = try #require(URL(string: "https://fyre.local/root"))
            let detailURL = try #require(URL(string: "https://fyre.local/detail"))
            let sheetURL = try #require(URL(string: "https://fyre.local/sheet"))

            let session = try await engine.openTab(url: rootURL)
            session.presentationWatchdogDelay = .milliseconds(40)
            session.noteFyreViewMounted(true)

            // 1. Trigger a sheet that never mounts -> FYRE-NAV-001 error fires.
            _ = host.loadVML(
                "<VStack><Text>Modal</Text></VStack>",
                into: session.id,
                url: sheetURL,
                presentationHint: .sheet
            )
            let sawSheetStall = await waitUntil {
                events.contains { $0.code == "FYRE-NAV-001" && $0.severity == .error && $0.message.contains("/sheet") }
            }
            #expect(sawSheetStall == true)

            // 2. Push Detail #1, simulate it mounted in SwiftUI, then popToRoot WITHOUT unmounting -> FYRE-NAV-002 error fires.
            _ = host.loadVML(
                "<NavigationStack><VStack><Text>Detail</Text></VStack></NavigationStack>",
                into: session.id,
                url: detailURL,
                presentationHint: .push
            )
            #expect(await waitUntil { session.navigation.path.count == 1 } == true)
            let pushedEntryID = try #require(session.navigation.path.last?.id)
            session.noteDestinationMounted(entryID: pushedEntryID)

            _ = host.loadVML(
                "<NavigationStack><VStack><Text>Root</Text></VStack></NavigationStack>",
                into: session.id,
                url: rootURL,
                presentationHint: .popToRoot
            )
            let sawPopStall = await waitUntil {
                events.contains { $0.code == "FYRE-NAV-002" && $0.severity == .error && $0.message.contains("/detail") }
            }
            #expect(sawPopStall == true)

            session.noteFyreViewMounted(false)
            await engine.shutdown()
        }
    }

    // MARK: - P0/P1 Core & Rendering Audit Regressions

    @Test("NodeView injects node and fyreContext BEFORE style modifiers so modifiers see the element's own node, not parent")
    func nodeViewStyleModifiersReceiveOwnNodeEnvironment() async throws {
        let recorder = EnvProbeRecorder()
        NodeEnvProbeModifier.activeRecorder = recorder
        defer { NodeEnvProbeModifier.activeRecorder = nil }

        let registry = FyreElementRegistry.standard()
        registry.registerViewModifier(NodeEnvProbeModifier.self)

        let host = LocalVMLMockHost()
        host.registerRoute("/env-order", vml: """
        <VStack id="parent-stack">
            <Button id="child-btn" style="nodeEnvProbe()">
                <Text>Tap</Text>
            </Button>
        </VStack>
        """)
        let engine = FyreEngine(host: host, registry: registry)
        let url = try #require(URL(string: "https://fyre.local/env-order"))
        let session = try await engine.openTab(url: url)
        #expect(await waitUntil { session.store.root != nil } == true)

        func findID(_ explicitID: String, in node: FyreNode) -> FyreNodeID? {
            if node.explicitID == explicitID { return node.id }
            for c in node.children { if let m = findID(explicitID, in: c) { return m } }
            return nil
        }
        let root = try #require(session.store.root)
        let parentID = try #require(findID("parent-stack", in: root))
        let childID = try #require(findID("child-btn", in: root))
        #expect(parentID != childID)

        let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 320, height: 200))
        #expect(renderer.cgImage != nil)
        #expect(recorder.modifierNodeIDs.contains(childID))
        #expect(!recorder.modifierNodeIDs.contains(parentID))
        #expect(recorder.contextNodeIDs.contains(childID))
        #expect(!recorder.contextNodeIDs.contains(parentID))

        await engine.shutdown()
    }

    @Test("NodeView applies .disabled(node.isDisabled) centrally from attribute and interactionStates")
    func nodeViewAppliesDisabledCentrally() async throws {
        let recorder = EnvProbeRecorder()
        let registry = FyreElementRegistry.standard()
        registry.registerView("DisabledProbe") { node in
            DisabledEnvProbeView(node: node, recorder: recorder)
        }

        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: registry)
        let session = try await engine.openTab()

        let doc = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    children: [
                        FyreSubtreeNode(id: 10, kind: .element, tagName: "DisabledProbe"),
                        FyreSubtreeNode(id: 11, kind: .element, tagName: "DisabledProbe", attributes: ["disabled": "true"]),
                        FyreSubtreeNode(id: 12, kind: .element, tagName: "DisabledProbe", interactionStates: [.disabled]),
                    ]
                ),
            ]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
        #expect(await waitUntil { session.store.node(for: 12) != nil } == true)

        let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 300, height: 200))
        #expect(renderer.cgImage != nil)

        #expect(recorder.enabledStates[10] == true)
        #expect(recorder.enabledStates[11] == false)
        #expect(recorder.enabledStates[12] == false)

        await engine.shutdown()
    }

    #if os(macOS)
    @Test("NodeView.onDisappear does NOT resurrect deleted or reset node geometry in GeometrySnapshot")
    func nodeViewOnDisappearNeverResurrectsDeletedGeometry() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab()

        let doc = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    children: [
                        FyreSubtreeNode(
                            id: 10,
                            kind: .element,
                            tagName: "Text",
                            children: [FyreSubtreeNode(id: 11, kind: .text, textValue: "Ephemeral")]
                        ),
                        FyreSubtreeNode(
                            id: 20,
                            kind: .element,
                            tagName: "Text",
                            children: [FyreSubtreeNode(id: 21, kind: .text, textValue: "Survivor")]
                        ),
                    ]
                ),
            ]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
        #expect(await waitUntil { session.store.node(for: 10) != nil } == true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        func spinMainRunLoop(_ seconds: TimeInterval) {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
        }
        func pumpUI(_ ticks: Int = 15) async {
            for _ in 0..<ticks {
                spinMainRunLoop(0.015)
                try? await Task.sleep(for: .milliseconds(15))
            }
        }

        let hosting = NSHostingView(
            rootView: FyreView(session: session)
                .frame(width: 400, height: 300)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 400, height: 300),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        await pumpUI(20)

        #expect(session.geometry.layoutBox(for: 10) != nil)
        #expect(session.geometry.isRendered(10) == true)

        // Remove node 10 from the store; SwiftUI unmounts its NodeView and fires .onDisappear.
        host.emitOps(tabID: session.id, ops: [.removeNode(nodeID: 10)])
        await pumpUI(20)

        #expect(session.store.node(for: 10) == nil)
        #expect(session.geometry.layoutBox(for: 10) == nil)
        #expect(session.geometry.isRendered(10) == false)
        #expect(session.geometry.layoutBox(for: 20) != nil)

        window.orderOut(nil)
        await engine.shutdown()
        }
    }

    @Test("FyreSessionModalHost presents sheets without NavigationStack even when navigation.path is non-empty")
    func modalHostPresentsSheetWithoutNavigationStackAndNonEmptyPath() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = LocalVMLMockHost()
        let page1VML = "<VStack><Text>Page 1</Text></VStack>"
        let page2VML = "<VStack><Text>Page 2</Text></VStack>"
        let sheetVML = "<VStack style=\"padding(24)\"><Text>NO_NAVSTACK_SHEET</Text></VStack>"

        let url1 = try #require(URL(string: "https://fyre.local/plain1"))
        let url2 = try #require(URL(string: "https://fyre.local/plain2"))
        let sheetURL = try #require(URL(string: "https://fyre.local/plain-sheet"))

        host.registerRoute("/plain1", vml: page1VML)
        let engine = FyreEngine(host: host, registry: .standard())
        let session = try await engine.openTab(url: url1)
        #expect(await waitUntil { session.store.root != nil } == true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        func spinMainRunLoop(_ seconds: TimeInterval) {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
        }
        func pumpUI(_ ticks: Int = 20) async {
            for _ in 0..<ticks {
                spinMainRunLoop(0.015)
                try? await Task.sleep(for: .milliseconds(15))
            }
        }

        let hosting = NSHostingView(
            rootView: FyreView(session: session).frame(width: 500, height: 400)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 500, height: 400),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        await pumpUI(15)

        // Push Page 2 (no NavigationStack anywhere -> path.count == 1, hasMountedDestination == false).
        _ = host.loadVML(page2VML, into: session.id, url: url2, presentationHint: .push)
        await pumpUI(15)
        #expect(session.navigation.path.count == 1)
        #expect(session.hasMountedDestination == false)

        // Present sheet: FyreSessionModalHost must present it because no NavigationDestinationContentView is mounted!
        _ = host.loadVML(sheetVML, into: session.id, url: sheetURL, presentationHint: .sheet)
        await pumpUI(25)

        #expect(session.navigation.activeSheet != nil)
        #expect(window.sheets.count == 1)

        window.orderOut(nil)
        await engine.shutdown()
        }
    }

    @Test("FyreView(url:engine:) unmounting mid-open cancels openTab cleanly without leaking a host tab")
    func fyreViewUnmountCancelsInFlightOpenTab() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = SlowCreateTabHost()
        defer { host.releaseCreateTab() }
        let engine = FyreEngine(host: host, registry: .standard())
        try await engine.start()

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        let mountState = FyreViewMountState()
        let url = try #require(URL(string: "https://fyre.local/slow"))
        let hosting = NSHostingView(
            rootView: FyreViewToggleHost(mountState: mountState, url: url, engine: engine)
                .frame(width: 400, height: 300)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 400, height: 300),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()

        func spinMainRunLoop(_ seconds: TimeInterval) {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
        }

        // Pump run loop until SwiftUI starts `.task(id: initialURL)` and enters host.createTab.
        let enteredTask = Task { await host.waitUntilCreateTabEntered() }
        for _ in 0..<25 {
            spinMainRunLoop(0.01)
            try? await Task.sleep(for: .milliseconds(10))
        }
        await enteredTask.value

        // Unmount FyreView inside the live SwiftUI hierarchy before createTab finishes.
        mountState.isMounted = false
        for _ in 0..<15 {
            spinMainRunLoop(0.01)
            try? await Task.sleep(for: .milliseconds(10))
        }

        // Release createTab -> FyreEngine must immediately close the zombie tab.
        host.releaseCreateTab()
        let cleaned = await waitUntil { host.openTabs.isEmpty && !host.closedTabs.isEmpty }
        #expect(cleaned == true)
        #expect(host.openTabs.isEmpty)

        window.orderOut(nil)
        await engine.shutdown()
        }
    }
    #endif
}
