import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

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

    // MARK: - 3. Adversarial Markup, NaN, Inverted Ranges & Broken Modifiers

    @Test("Adversarial NaN/inverted numeric attributes, empty/oversized Tables, and broken modifiers never crash SwiftUI")
    func adversarialMarkupAndBrokenModifiersDegradeGracefully() async throws {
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
}
