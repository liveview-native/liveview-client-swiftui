import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

@Suite("Phase 2/3/4 Performance Budgets, Leak Audit, PrivacyInfo & 6-Framework VML Conformance", .serialized)
struct PerformanceAndFrameworkConformanceTests {
    @MainActor
    private static func waitUntil(
        maxAttempts: Int = 200,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        if condition() { return true }
        for attempt in 0..<maxAttempts {
            await Task.yield()
            if condition() { return true }
            if attempt >= 10 {
                try? await Task.sleep(for: .milliseconds(5))
                if condition() { return true }
            }
        }
        return condition()
    }

    private static func percentile(_ sortedValues: [Double], p: Double) -> Double {
        guard !sortedValues.isEmpty else { return 0 }
        let idx = min(sortedValues.count - 1, max(0, Int((Double(sortedValues.count - 1) * p).rounded())))
        return sortedValues[idx]
    }

    // MARK: - Performance & Memory Budgets (#1587, #1592, #1593)

    @Test("Modifier cold parse stays under budget (<50µs median in Release)")
    @MainActor
    func modifierColdParseBudget() {
        let registry = FyreElementRegistry.standard()
        let parser = ModifierParser(registry: registry)
        let samples: [String] = (0..<200).map { i in
            "font(.headline).bold().padding(\(4 + (i % 16))).foregroundStyle(.primary).opacity(\(Double(50 + (i % 50)) / 100.0)).clipShape(.rect(cornerRadius: \(4 + (i % 12))))"
        }

        // Warm up registry & allocator once.
        _ = parser.parse("padding(8).bold()")
        parser.clearCache()

        let clock = ContinuousClock()
        var durationsMicros: [Double] = []
        durationsMicros.reserveCapacity(samples.count)

        for style in samples {
            let start = clock.now
            let result = parser.parse(style)
            let elapsed = start.duration(to: clock.now)
            #expect(!result.hasIssues)
            let micros = Double(elapsed.components.seconds) * 1_000_000.0
                + Double(elapsed.components.attoseconds) / 1_000_000_000_000.0
            durationsMicros.append(micros)
        }

        durationsMicros.sort()
        let p50 = Self.percentile(durationsMicros, p: 0.50)

        #if DEBUG
        // Unoptimized debug builds allow generous headroom while still catching algorithmic regressions.
        #expect(p50 < 2_500.0, "Debug cold modifier parse p50 regression: \(p50) µs")
        #else
        // Strict #1587 Release budget: < 50 µs median cold parse.
        #expect(p50 < 50.0, "Release cold modifier parse p50 exceeded 50 µs budget: \(p50) µs")
        #endif
    }

    @Test("Incremental DOM diff mutation-to-store latency meets p50 < 4ms / p95 < 8ms budget")
    @MainActor
    func mutationBurstLatencyBudget() {
        let store = FyreNodeStore()
        var children: [FyreSubtreeNode] = []
        for idx in 1...100 {
            let rowID = FyreNodeID(10 + idx)
            let textID = FyreNodeID(1_000 + idx)
            children.append(
                FyreSubtreeNode(
                    id: rowID,
                    kind: .element,
                    tagName: "HStack",
                    attributes: ["id": "row-\(idx)", "style": "padding(8)"],
                    children: [
                        FyreSubtreeNode(id: textID, kind: .text, textValue: "Item \(idx)")
                    ]
                )
            )
        }

        let initial = RenderCommit(
            tabID: 1,
            sequence: 1,
            ops: [
                .resetDocument(
                    root: FyreSubtreeNode(
                        id: 1,
                        kind: .document,
                        children: [FyreSubtreeNode(id: 2, kind: .element, tagName: "VStack", children: children)]
                    )
                )
            ]
        )
        #expect(store.apply(initial) == .applied)

        let clock = ContinuousClock()
        var latenciesMs: [Double] = []
        latenciesMs.reserveCapacity(500)

        for seq in 2...501 {
            let targetIdx = (seq % 100) + 1
            let rowID = FyreNodeID(10 + targetIdx)
            let textID = FyreNodeID(1_000 + targetIdx)
            let commit = RenderCommit(
                tabID: 1,
                sequence: UInt64(seq),
                ops: [
                    .setText(nodeID: textID, text: "Updated #\(seq)"),
                    .setAttribute(nodeID: rowID, name: "style", value: "padding(\(4 + (seq % 8)))"),
                ]
            )
            let start = clock.now
            let result = store.apply(commit)
            let elapsed = start.duration(to: clock.now)
            #expect(result == .applied)
            let ms = Double(elapsed.components.seconds) * 1_000.0
                + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0
            latenciesMs.append(ms)
        }

        latenciesMs.sort()
        let p50 = Self.percentile(latenciesMs, p: 0.50)
        let p95 = Self.percentile(latenciesMs, p: 0.95)
        #expect(p50 < 4.0, "Mutation p50 exceeded 4 ms budget: \(p50) ms")
        #expect(p95 < 8.0, "Mutation p95 exceeded 8 ms budget: \(p95) ms")
    }

    @Test("Multi-tab creation, navigation bursts, live diffs, and teardown leave zero retained objects")
    @MainActor
    func zeroLeaksAcrossTabNavigationAndTeardown() async throws {
        weak var weakEngine: FyreEngine?
        weak var weakSession: FyreTabSession?
        weak var weakStore: FyreNodeStore?
        weak var weakRootNode: FyreNode?

        do {
            let host = LocalVMLMockHost()
            for page in 1...5 {
                let url = URL(string: "https://fyre.local/page/\(page)")!
                host.registerRoute(
                    url.absoluteString,
                    vml: """
                    <VStack id="p-\(page)" spacing="8" style="padding(12)">
                      <Text id="title-\(page)" style="font(.headline).bold()">Page \(page)</Text>
                      <Button id="btn-\(page)">Action</Button>
                    </VStack>
                    """
                )
            }

            let engine = FyreEngine(host: host)
            weakEngine = engine

            var sessions: [FyreTabSession] = []
            for idx in 1...6 {
                let url = URL(string: "https://fyre.local/page/\(((idx - 1) % 5) + 1)")!
                let session = try await engine.openTab(url: url)
                #expect(await Self.waitUntil { session.store.root != nil } == true)
                sessions.append(session)
            }

            let probeSession = sessions[0]
            weakSession = probeSession
            weakStore = probeSession.store
            weakRootNode = probeSession.store.root

            // Navigation bursts + live diffs on probe tab.
            for page in 2...5 {
                probeSession.navigate(to: URL(string: "https://fyre.local/page/\(page)")!)
                #expect(await Self.waitUntil {
                    FyreControlHelpers.activeURL(for: probeSession)?.path == "/page/\(page)"
                } == true)
            }
            for step in 1...40 {
                if let textID = probeSession.store.root?.children.first?.children.first?.children.first?.id {
                    host.emitOps(tabID: probeSession.id, ops: [.setText(nodeID: textID, text: "Burst \(step)")])
                }
            }
            probeSession.scrollTo(containerNodeID: 1, x: 0, y: 120)

            for session in sessions {
                await engine.closeTab(session)
            }
            sessions.removeAll()
            await engine.shutdown()
        }

        // Allow any trailing MainActor deinit tasks to settle.
        for _ in 0..<20 {
            await Task.yield()
        }
        #expect(weakRootNode == nil)
        #expect(weakStore == nil)
        #expect(weakSession == nil)
        #expect(weakEngine == nil)
    }

    // MARK: - 6-Framework VML Conformance Suite (#1592)

    @Test("Conforms across Phoenix LiveView, htmx, Livewire, Rails/Hotwire, React (fyre-react-dom), and Svelte VML patterns")
    @MainActor
    func sixFrameworkVMLConformanceSuite() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            let host = LocalVMLMockHost()

            // 1. Phoenix LiveView (text/vml+swiftui): live_patch + live diffs + Unicode/IME
            let liveViewURL = URL(string: "https://fyre.local/liveview")!
            host.registerRoute(
                liveViewURL.absoluteString,
                vml: """
                <VStack id="lv-root" spacing="12" style="padding(16)">
                  <Text id="lv-title" style="font(.title).bold()">Phoenix LiveView</Text>
                  <TextField id="lv-input" value="José — &quot;Hello&quot;" style="textFieldStyle(.roundedBorder)" />
                  <Button id="lv-inc" phx-click="increment" style="buttonStyle(.borderedProminent)">Count: 0</Button>
                </VStack>
                """
            )

            // 2. htmx: hx-get / hx-swap subtree replacement + aria-live
            let htmxURL = URL(string: "https://fyre.local/htmx")!
            host.registerRoute(
                htmxURL.absoluteString,
                vml: """
                <VStack id="htmx-root" spacing="10" style="padding(16)">
                  <Text id="htmx-status" aria-live="polite" style="font(.caption)">Idle</Text>
                  <Button id="htmx-swap" hx-get="/fragment" style="buttonStyle(.bordered)">Swap Fragment</Button>
                </VStack>
                """
            )

            // 3. Livewire: wire:model controlled toggle + text field
            let livewireURL = URL(string: "https://fyre.local/livewire")!
            host.registerRoute(
                livewireURL.absoluteString,
                vml: """
                <Form id="lw-form">
                  <Section>
                    <TextField id="lw-email" wire:model="email" value="dev@fyre.dev" />
                    <Toggle id="lw-optin" wire:model="optIn" isOn="false">Subscribe</Toggle>
                  </Section>
                </Form>
                """
            )

            // 4. Rails / Hotwire Turbo: NavigationStack + dialog round-trip
            let railsURL = URL(string: "https://fyre.local/rails")!
            let railsDetailURL = URL(string: "https://fyre.local/rails/posts/1")!
            host.registerRoute(
                railsURL.absoluteString,
                vml: """
                <NavigationStack>
                  <VStack id="rails-index" spacing="8" style="navigationTitle(&quot;Posts&quot;)">
                    <Button id="rails-open">Open Post #1</Button>
                  </VStack>
                </NavigationStack>
                """
            )
            host.registerRoute(
                railsDetailURL.absoluteString,
                vml: """
                <VStack id="rails-detail" spacing="8" style="padding(16)">
                  <Text style="font(.headline)">Turbo Frame Post #1</Text>
                </VStack>
                """
            )

            // 5. React (exact VML serialized by js/fyre-react-dom)
            let reactURL = URL(string: "https://fyre.local/react")!
            host.registerRoute(
                reactURL.absoluteString,
                vml: """
                <VStack class="container" for="counter" style="padding(16)"><Text style="font(.title).bold()">Server-Pushed Counter</Text><Text id="counter-display">42</Text><Text id="status" aria-live="polite">Connected</Text></VStack>
                """
            )

            // 6. Svelte: fine-grained reactive text & style toggles
            let svelteURL = URL(string: "https://fyre.local/svelte")!
            host.registerRoute(
                svelteURL.absoluteString,
                vml: """
                <HStack id="svelte-root" spacing="12" style="padding(12)">
                  <Text id="svelte-count" style="font(.title2).monospacedDigit()">0</Text>
                  <Button id="svelte-plus" style="buttonStyle(.borderedProminent)">+</Button>
                </HStack>
                """
            )

            let engine = FyreEngine(host: host)
            let session = try await engine.openTab(url: liveViewURL)

            // Verify all 6 routes load cleanly with zero diagnostics & valid modifiers.
            let routes: [(URL, String)] = [
                (liveViewURL, "lv-root"),
                (htmxURL, "htmx-root"),
                (livewireURL, "lw-form"),
                (railsURL, "rails-index"),
                (reactURL, "counter-display"),
                (svelteURL, "svelte-root"),
            ]

            for (url, expectedID) in routes {
                session.navigate(to: url)
                let loaded = await Self.waitUntil {
                    FyreControlHelpers.activeURL(for: session) == url && Self.findNode(id: expectedID, in: session.store.root) != nil
                }
                #expect(loaded == true, "Framework route \(url.path) failed to load expected node '\(expectedID)'")

                // Validate every style attribute parses cleanly with zero issues.
                Self.walk(session.store.root) { node in
                    if let style = node.style, !style.isEmpty {
                        let parsed = engine.modifierParser.parse(style)
                        #expect(!parsed.hasIssues, "Unexpected modifier issue on \(url.path) <\(node.tagName)>: \(parsed.issues)")
                    }
                }
            }

            // Exercise LiveView Unicode & IME input round-trip.
            session.navigate(to: liveViewURL)
            #expect(await Self.waitUntil { Self.findNode(id: "lv-input", in: session.store.root) != nil } == true)
            let lvInput = try #require(Self.findNode(id: "lv-input", in: session.store.root))
            session.dispatchIME(lvInput.id, phase: .start, text: "にほん")
            session.dispatchIME(lvInput.id, phase: .end, text: "日本語")
            session.editControl(lvInput.id, state: .text(value: "日本語\n\"quoted\""))
            #expect(lvInput.controlState == .text(value: "日本語\n\"quoted\""))

            // Exercise Rails push navigation + dialog confirmation round-trip.
            session.navigate(to: railsURL)
            #expect(await Self.waitUntil { Self.findNode(id: "rails-index", in: session.store.root) != nil } == true)
            session.navigate(to: railsDetailURL)
            #expect(await Self.waitUntil { Self.findNode(id: "rails-detail", in: session.store.root) != nil } == true)

            let dialogConfirmed = Mutex<Bool>(false)
            host.onDialogResponse { _, _, response in
                if case .accepted = response {
                    dialogConfirmed.withLock { $0 = true }
                }
            }
            let dialogReq = FyreDialogRequest(id: 77, tabID: session.id, kind: .confirm(message: "Delete post?"))
            host.emitDialog(dialogReq)
            #expect(await Self.waitUntil { session.activeDialog?.id == 77 } == true)
            session.respondToDialog(requestID: 77, response: .accepted(text: nil))
            #expect(await Self.waitUntil { dialogConfirmed.withLock { $0 } } == true)
            #expect(session.debugDiagnostics.isEmpty)

            await engine.shutdown()
        }
    }

    // MARK: - PrivacyInfo.xcprivacy Audit (#1593)

    @Test("FyreBridge and FyreSwiftUI ship valid PrivacyInfo.xcprivacy manifests with zero tracking")
    func privacyManifestsValidAndNonTracking() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let manifests = [
            packageRoot.appendingPathComponent("Sources/FyreBridge/PrivacyInfo.xcprivacy"),
            packageRoot.appendingPathComponent("Sources/FyreSwiftUI/PrivacyInfo.xcprivacy"),
        ]

        for manifestURL in manifests {
            let data = try Data(contentsOf: manifestURL)
            let plist = try #require(
                try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                "Invalid plist at \(manifestURL.path)"
            )
            #expect((plist["NSPrivacyTracking"] as? Bool) == false)
            #expect((plist["NSPrivacyTrackingDomains"] as? [Any])?.isEmpty == true)
            #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
            #expect((plist["NSPrivacyAccessedAPITypes"] as? [Any])?.isEmpty == true)
        }
    }

    @MainActor
    private static func findNode(id explicitID: String, in root: FyreNode?) -> FyreNode? {
        guard let root else { return nil }
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element && current.explicitID == explicitID {
                return current
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    @MainActor
    private static func walk(_ root: FyreNode?, _ body: (FyreNode) -> Void) {
        guard let root else { return }
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            body(current)
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
    }
}
