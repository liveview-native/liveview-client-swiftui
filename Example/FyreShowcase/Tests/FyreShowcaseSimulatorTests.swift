import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI
@testable import FyreShowcaseKit
#if os(watchOS)
@testable import FyreShowcaseWatch
#endif

// MARK: - Multiplatform Simulator Test Helpers

@MainActor
private enum SimulatorTestSupport {
    static let shapeTags: Set<String> = [
        "Rectangle", "RoundedRectangle", "Circle", "Ellipse", "Capsule", "UnevenRoundedRectangle",
    ]

    static let containerChildTags: Set<String> = [
        "Tab", "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu", "SharePreview",
        "vml", "head", "body", "link", "meta", "title", "style", "script",
    ]

    static func withWarningDiagnostics<T: Sendable>(
        _ body: @MainActor () async throws -> T
    ) async rethrows -> T {
        let previousSeverity = FyreDiagnostics.minimumSeverity
        let previousOnEvent = FyreDiagnostics.onEvent
        FyreDiagnostics.minimumSeverity = .warning
        FyreDiagnostics.resetDeduplication()
        defer {
            FyreDiagnostics.minimumSeverity = previousSeverity
            FyreDiagnostics.onEvent = previousOnEvent
            FyreDiagnostics.resetDeduplication()
        }
        return try await body()
    }

    static func spinMainRunLoopOnce(_ seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
    }

    static func pumpUI(_ ticks: Int = 12) async {
        for _ in 0..<ticks {
            spinMainRunLoopOnce(0.015)
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    static func waitUntil(
        maxAttempts: Int = 250,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        if condition() { return true }
        for attempt in 0..<maxAttempts {
            await Task.yield()
            if condition() { return true }
            if attempt >= 10 {
                spinMainRunLoopOnce(0.01)
                try? await Task.sleep(for: .milliseconds(10))
                if condition() { return true }
            }
        }
        return condition()
    }

    static func findNode(id explicitID: String, in root: FyreNode?) -> FyreNode? {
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

    /// Hosts a SwiftUI view inside a real platform window/hosting controller when available
    /// (`UIWindow` + `UIHostingController` on iOS/tvOS/visionOS, `NSWindow` + `NSHostingView` on macOS,
    /// and `ImageRenderer` on watchOS) and runs `verify` while mounted.
    static func withMountedView<V: View>(
        _ view: V,
        size: CGSize,
        verify: @MainActor () async throws -> Void
    ) async throws {
        #if os(macOS)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: size.width, height: size.height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        defer {
            window.contentView = nil
            window.orderOut(nil)
        }
        await pumpUI(14)
        try await verify()
        #elseif canImport(UIKit) && !os(watchOS)
        let host = UIHostingController(rootView: view)
        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        let window: UIWindow
        if let activeScene {
            window = UIWindow(windowScene: activeScene)
        } else {
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
        }
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        await pumpUI(14)
        try await verify()
        #else
        FyreWatchTestHostSlot.shared.mount(view)
        defer {
            FyreWatchTestHostSlot.shared.unmount()
        }
        await pumpUI(14)
        try await verify()
        await pumpUI(4)
        #endif
    }

    static var defaultHostSize: CGSize {
        #if os(tvOS)
        CGSize(width: 1920, height: 1080)
        #elseif os(visionOS)
        CGSize(width: 1280, height: 800)
        #elseif os(watchOS)
        CGSize(width: 205, height: 251)
        #elseif os(iOS)
        CGSize(width: 402, height: 874)
        #else
        CGSize(width: 1024, height: 720)
        #endif
    }
}

#if os(iOS)
@Observable
@MainActor
private final class SizeClassHarnessState {
    var sizeClass: UserInterfaceSizeClass = .regular
}

private struct SizeClassTransitionHarness: View {
    let controller: ShowcaseController
    let state: SizeClassHarnessState

    var body: some View {
        ShowcaseRootView(controller: controller)
            .environment(\.horizontalSizeClass, state.sizeClass)
    }
}
#endif

// MARK: - Multiplatform Simulator Test Suite

@Suite("Fyre Multiplatform Simulator Verification", .serialized)
@MainActor
struct FyreShowcaseSimulatorTests {

    // MARK: 1. Platform VML Fixtures & Context-Specific Modifiers

    @Test("All platform showcase VML fixtures parse cleanly with registered tags and zero FYRE-MOD-003 warnings")
    func platformShowcaseFixturesParseAndApplyWithoutDiagnostics() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let registry = FyreElementRegistry.standard()
            let parser = ModifierParser(registry: registry)

            var mod003Events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                if event.code == "FYRE-MOD-003" {
                    mod003Events.append(event)
                }
            }
            defer { FyreDiagnostics.removeObserver(token) }

            let documents: [(name: String, vml: String)] = {
                #if os(watchOS)
                return ShowcaseFixtures.allCleanWatchDocuments + [
                    ("watch:collections-shipped", ShowcaseFixtures.watchCollectionsVML(filter: "shipped", selectedRow: nil)),
                    ("watch:collections-next", ShowcaseFixtures.watchCollectionsVML(filter: "next", selectedRow: nil)),
                ]
                #elseif os(tvOS)
                return ShowcaseFixtures.allCleanTVDocuments + [
                    ("tv:collections-shipped", ShowcaseFixtures.tvCollectionsVML(filter: "shipped", selectedRow: "row-table")),
                    ("tv:collections-next", ShowcaseFixtures.tvCollectionsVML(filter: "next", selectedRow: nil)),
                ]
                #else
                return ShowcaseFixtures.allCleanDocuments + [
                    ("collections-shipped", ShowcaseFixtures.collectionsVML(filter: "shipped", selectedRow: "row-table")),
                    ("collections-next", ShowcaseFixtures.collectionsVML(filter: "next", selectedRow: nil)),
                ]
                #endif
            }()

            var exercisedText = 0
            var exercisedImage = 0
            var exercisedShape = 0

            for (name, vml) in documents {
                var nextID: FyreNodeID = 1
                let root = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
                var stack: [FyreSubtreeNode] = [root]
                var elementCount = 0

                while let node = stack.popLast() {
                    if node.kind == .element {
                        elementCount += 1
                        if !SimulatorTestSupport.containerChildTags.contains(node.tagName) {
                            #expect(
                                registry.hasView(for: node.tagName),
                                "Fixture '\(name)' uses unregistered tag <\(node.tagName)>"
                            )
                        }
                        if let style = node.attributes["style"], !style.isEmpty {
                            let parsed = parser.parse(style)
                            #expect(
                                parsed.issues.isEmpty,
                                "Fixture '\(name)' <\(node.tagName)> has modifier issues for '\(style)': \(parsed.issues)"
                            )
                            switch node.tagName {
                            case "Text":
                                exercisedText += 1
                                _ = parsed.applyToText(SwiftUI.Text(""))
                            case "Image", "AsyncImage":
                                exercisedImage += 1
                                _ = parsed.applyToImage(SwiftUI.Image(systemName: "star"))
                            case let tag where SimulatorTestSupport.shapeTags.contains(tag):
                                exercisedShape += 1
                                _ = parsed.applyToShape(SwiftUI.Rectangle())
                            default:
                                #expect(parsed.viewContextDropIssues.isEmpty)
                                _ = parsed.allAsViewModifiers
                            }
                        }
                    }
                    for child in node.children.reversed() {
                        stack.append(child)
                    }
                }
                #expect(elementCount > 0, "Fixture '\(name)' produced zero elements")
            }

            await Task.yield()
            await Task.yield()
            #expect(exercisedText > 0)
            #expect(exercisedImage > 0)
            #expect(exercisedShape > 0)
            #expect(mod003Events.isEmpty, "Unexpected FYRE-MOD-003 warnings: \(mod003Events.map(\.message))")
        }
    }

    // MARK: 2. Platform SDK Modifiers, #1594, #1596, and Parser Safety

    @Test("Platform SDK modifier availability, multi-arg foregroundStyle on Text, and adversarial parser bounds hold")
    func platformModifiersAndParserSafety() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let registry = FyreElementRegistry.standard()
            let parser = ModifierParser(registry: registry)

            // Multi-arg foregroundStyle falls through cleanly to View.foregroundStyle on every OS (#1594)
            let twoTone = parser.parse("bold().foregroundStyle(.red, .blue).padding(4)")
            #expect(!twoTone.hasIssues)
            let (_, twoToneRemaining) = twoTone.applyToText(SwiftUI.Text("Two-Tone"))
            #expect(twoToneRemaining.modifiers.count == 2)
            #expect(twoToneRemaining.modifiers[0].modifier is ForegroundStyleModifier)

            // Valid negative padding preserved, non-finite rejected
            #expect(!parser.parse("padding(-8)").hasIssues)
            #expect(parser.parse("padding(.infinity)").modifiers.first?.viewModifier == nil)
            #expect(parser.parse("zIndex(.infinity)").modifiers.first?.viewModifier == nil)
            #expect(parser.parse("position(x: .infinity, y: 0)").modifiers.first?.viewModifier == nil)
            #expect(!parser.parse("frame(maxWidth: .infinity)").hasIssues)
            #expect(!parser.parse("frame()").hasIssues)

            // Deprecated pre-floor APIs remain removed (#1596)
            #expect(!registry.hasAnyModifier(named: "actionSheet"))
            #expect(!registry.hasAnyModifier(named: "menuButtonStyle"))
            #if os(watchOS)
            #expect(!registry.hasAnyModifier(named: "contextMenu"))
            #else
            #expect(registry.hasAnyModifier(named: "contextMenu"))
            #endif

            // Platform-specific SDK availability verified on actual target runtime
            #if os(iOS) || os(watchOS) || os(visionOS)
            #expect(!parser.parse("pickerStyle(.wheel)").hasIssues)
            #endif
            #if os(iOS) || os(macOS) || os(visionOS)
            #expect(!parser.parse("controlGroupStyle(.palette)").hasIssues)
            #endif
            #if os(visionOS)
            #expect(!parser.parse("safeAreaPadding(8)").hasIssues)
            #expect(!parser.parse("scrollBounceBehavior(.basedOnSize)").hasIssues)
            #expect(!parser.parse("rotation3DEffect(.degrees(15), axis: (1, 0, 0))").hasIssues)
            #endif

            // Adversarial lexer/parser inputs terminate quickly without hanging or polluting LRU
            let keycap = parser.parse("padding(1️⃣)")
            #expect(keycap.hasIssues)

            let hashes = String(repeating: "#", count: 32_768)
            let clock = ContinuousClock()
            let start = clock.now
            let hashResult = parser.parse(hashes)
            let elapsed = start.duration(to: clock.now)
            #expect(hashResult.hasIssues)
            #expect(elapsed < .seconds(2))

            let oversized = String(repeating: "a", count: ModifierParser.maxInputBytes + 64)
            let countBefore = parser.cacheCount
            #expect(parser.parse(oversized).hasIssues)
            #expect(parser.cacheCount == countBefore)

            // Unsafe URL schemes rejected across all platforms
            let badURL = try #require(ModifierSyntaxParser.parseExpression(#""file:///etc/passwd""#))
            #expect(URL(syntax: badURL) == nil)
        }
    }

    // MARK: 3. 32-bit CGFloat (watchOS) & FyreBridge Core Safety on Target Architecture

    @Test("FyreCSSColor, LazyHGrid, XML DTD protection, DAG rejection, and deep iterative teardown work on target architecture")
    func architectureAndBridgeCoreSafety() async throws {
        // 32-bit CGFloat overflow/underflow checks (critical on watchOS arm64_32)
        let hugeRGB = try #require(FyreCSSColor.parseRGBA(from: "rgb(1e308, 0, 0)"))
        let maxRed = try #require(FyreCSSColor.parseRGBA(from: "rgb(255, 0, 0)"))
        #expect(hugeRGB.r == maxRed.r && hugeRGB.g == maxRed.g && hugeRGB.b == maxRed.b && hugeRGB.a == maxRed.a)
        let hslGreen = try #require(FyreCSSColor.parseRGBA(from: "hsl(120, 100%, 50%)"))
        #expect(hslGreen.g > 0.99 && hslGreen.r < 0.01 && hslGreen.b < 0.01)
        let hslaBlue = try #require(FyreCSSColor.parseRGBA(from: "hsla(240, 100%, 50%, 0.5)"))
        #expect(hslaBlue.b > 0.99 && abs(hslaBlue.a - 0.5) < 0.01)

        let gridStrategy = GridItemParseStrategy()
        let tinyFixed = try gridStrategy.parse(#"{"size":{"fixed":1e-300}}"#)
        #expect(tinyFixed.count == 1)
        let firstItem = try #require(tinyFixed.first)
        if case .fixed(let size) = firstItem.size {
            #expect(size > 0 && size.isFinite)
        } else {
            Issue.record("Expected fixed GridItem for single JSON object")
        }

        // XML Processing Instruction DTD/XXE bypass rejected
        var nextID: FyreNodeID = 1
        #expect(throws: Error.self) {
            _ = try LocalVMLParser.parse(
                #"<?pi <!-- ?><!DOCTYPE root [<!ATTLIST VStack evil CDATA "injected">]><VStack/>"#,
                startingNodeID: &nextID
            )
        }

        // 32-level shared-child DAG rejected without Mutex deadlock or exponential blowup
        let host = LocalVMLMockHost()
        try await host.start()
        let geom = GeometrySnapshot()
        let tabID = try await host.createTab(initialURL: nil, geometry: geom)
        var dagNode = FyreSubtreeNode(id: 500, kind: .text, textValue: "leaf")
        for level in 1...32 {
            dagNode = FyreSubtreeNode(
                id: FyreNodeID(500 + level),
                kind: .element,
                tagName: "VStack",
                children: [dagNode, dagNode]
            )
        }
        _ = host.emitOps(tabID: tabID, ops: [.resetDocument(root: dagNode)])
        #expect(host.currentRoot(for: tabID) == nil)
        await host.shutdown()

        // GeometrySnapshot zOrder hitTest + bounds
        geom.updateNode(1, frame: FyreRect(x: 0, y: 0, width: 100, height: 100), isRendered: true, zOrder: 1)
        geom.updateNode(2, frame: FyreRect(x: 0, y: 0, width: 100, height: 100), isRendered: true, zOrder: 5)
        #expect(geom.hitTest(x: 50, y: 50) == 2)

        // Deep 1,500-level FyreNode + FyreNodeSnapshot iterative teardown without stack overflow
        var leaf = FyreNode(id: 1, kind: .text, textValue: "deep")
        for i in 2...1_500 {
            leaf = FyreNode(id: FyreNodeID(i), kind: .element, tagName: "VStack", children: [leaf])
        }
        let snapshot = leaf.frozenSnapshot()
        #expect(snapshot.id == 1_500)
        _ = snapshot.toFyreNode()
    }

    // MARK: 4. Live ShowcaseRootView Mounting, Geometry & Route Navigation

    @Test("ShowcaseRootView mounts, renders live frames, and navigates routes with zero unexpected diagnostics")
    func showcaseRootViewMountsAndSwitchesRoutesCleanly() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            #if os(watchOS)
            // watchOS launches lazily without eagerly opening 500-node /benchmark
            await controller.ensureStarted()
            #expect(controller.startupError == nil)
            #expect(controller.sessionsByRoute[.benchmark] == nil)

            let routesToOpen: [ShowcaseRoute] = [.counter, .deviceNative, .animations, .forms, .navigation, .imagesAndSymbols]
            for route in routesToOpen {
                controller.selectedRoute = route
                await controller.ensureSession(for: route)
                let opened = try #require(controller.sessionsByRoute[route])
                #expect(opened.store.root != nil)
                #expect(
                    opened.debugDiagnostics.isEmpty,
                    "watchOS route \(route.rawValue) emitted diagnostics: \(opened.debugDiagnostics.map(\.message))"
                )
                let view = FyreView(session: opened)
                    .environment(controller.engine)
                    .environment(controller.engine.modifierParser)
                try await SimulatorTestSupport.withMountedView(view, size: SimulatorTestSupport.defaultHostSize) {
                    let hasRenderedBox = await SimulatorTestSupport.waitUntil {
                        guard let root = opened.store.root else { return false }
                        var stack: [FyreNode] = [root]
                        while let node = stack.popLast() {
                            if let box = opened.geometry.layoutBox(for: node.id),
                               box.width > 0, box.height > 0 {
                                return true
                            }
                            stack.append(contentsOf: node.children)
                        }
                        return false
                    }
                    #expect(hasRenderedBox == true, "watchOS FyreView reported no live layout geometry on \(route.rawValue)")
                    #expect(opened.debugDiagnostics.isEmpty)
                }
            }

            // Mount ShowcaseRootView catalog shell live inside the watchOS WindowGroup
            try await SimulatorTestSupport.withMountedView(
                ShowcaseRootView(controller: controller),
                size: SimulatorTestSupport.defaultHostSize
            ) {
                #expect(controller.startupError == nil)
            }
            #else
            await controller.ensureStartedAndOpenActive()
            let rootView = ShowcaseRootView(controller: controller)
            try await SimulatorTestSupport.withMountedView(rootView, size: SimulatorTestSupport.defaultHostSize) {
                let initialReady = await SimulatorTestSupport.waitUntil {
                    controller.activeSession?.store.root != nil
                }
                #expect(initialReady == true)
                #expect(controller.startupError == nil)

                let activeSession = try #require(controller.activeSession)
                #expect(
                    activeSession.debugDiagnostics.isEmpty,
                    "Initial route emitted diagnostics: \(activeSession.debugDiagnostics.map(\.message))"
                )

                // Confirm live geometry reporting populated at least one rendered layout box
                let hasRenderedBox = await SimulatorTestSupport.waitUntil {
                    guard let root = activeSession.store.root else { return false }
                    var stack: [FyreNode] = [root]
                    while let node = stack.popLast() {
                        if let box = activeSession.geometry.layoutBox(for: node.id),
                           box.width > 0, box.height > 0 {
                            return true
                        }
                        stack.append(contentsOf: node.children)
                    }
                    return false
                }
                #expect(hasRenderedBox == true)

                let routesToVisit: [ShowcaseRoute] = [.deviceNative, .animations, .typography, .vssStylesheets, .forms, .collections, .navigation, .graphicsAndEffects, .imagesAndSymbols]
                for route in routesToVisit {
                    controller.selectedRoute = route
                    let opened = await SimulatorTestSupport.waitUntil {
                        controller.sessionsByRoute[route]?.store.root != nil
                    }
                    #expect(opened == true, "Failed to open route \(route.rawValue)")
                    await SimulatorTestSupport.pumpUI(6)
                    let routeSession = try #require(controller.sessionsByRoute[route])
                    #expect(
                        routeSession.debugDiagnostics.isEmpty,
                        "Route \(route.rawValue) emitted diagnostics: \(routeSession.debugDiagnostics.map(\.message))"
                    )
                }
            }
            #endif

            await controller.shutdown()
        }
    }

    // MARK: 5. End-to-End Interactions, Navigation, Dialogs & Shutdown Restart Recovery

    @Test("Interactive VML inputs, navigation/sheet/skipped-index pop, dialogs, and shutdown -> restart recovery work on simulator")
    func interactiveFlowsAndShutdownRestartRecovery() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            await controller.ensureStartedAndOpenActive()

            // 1. Counter tap interaction
            await controller.ensureSession(for: .counter)
            let counterSession = try #require(controller.sessionsByRoute[.counter])
            let incNode = try #require(SimulatorTestSupport.findNode(id: "btn-counter-increment", in: counterSession.store.root))
            counterSession.activate(incNode.id)
            let incremented = await SimulatorTestSupport.waitUntil {
                SimulatorTestSupport.findNode(id: "counter-value", in: counterSession.store.root)?.textContent == "1"
            }
            #expect(incremented == true)

            // 2. Navigation stack push (Root -> Detail #1 -> Sheet -> Dismiss -> Detail #2 -> Pop to Root)
            await controller.ensureSession(for: .navigation)
            let navSession = try #require(controller.sessionsByRoute[.navigation])
            let detail1Btn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-detail-1", in: navSession.store.root))
            navSession.activate(detail1Btn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.path.count == 1 } == true)

            let sheetBtn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-sheet", in: navSession.store.root))
            navSession.activate(sheetBtn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.activeSheet != nil } == true)

            let dismissBtn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-dismiss-sheet", in: navSession.store.root))
            navSession.activate(dismissBtn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.activeSheet == nil } == true)

            let detail2Btn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-detail-2", in: navSession.store.root))
            navSession.activate(detail2Btn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.path.count == 2 } == true)

            let popRootBtn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-pop-root", in: navSession.store.root))
            navSession.activate(popRootBtn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.path.isEmpty } == true)

            // 3. Real dialog alert flow
            let alertBtn = try #require(SimulatorTestSupport.findNode(id: "btn-dialog-alert", in: navSession.store.root))
            navSession.activate(alertBtn.id)
            #expect(await SimulatorTestSupport.waitUntil { navSession.activeDialog != nil } == true)
            let dialog = try #require(navSession.activeDialog)
            navSession.respondToDialog(requestID: dialog.id, response: .accepted(text: nil))
            #expect(await SimulatorTestSupport.waitUntil { navSession.activeDialog == nil } == true)

            // 4. Shutdown -> restart recovery (P0-16) re-registers input & dialog handlers cleanly
            await controller.shutdown()
            #expect(controller.sessionsByRoute.isEmpty)

            await controller.ensureStartedAndOpenActive()
            await controller.ensureSession(for: .counter)
            let restartedCounter = try #require(controller.sessionsByRoute[.counter])
            let incAfterRestart = try #require(SimulatorTestSupport.findNode(id: "btn-counter-increment", in: restartedCounter.store.root))
            let beforeText = SimulatorTestSupport.findNode(id: "counter-value", in: restartedCounter.store.root)?.textContent
            restartedCounter.activate(incAfterRestart.id)
            let changedAfterRestart = await SimulatorTestSupport.waitUntil {
                SimulatorTestSupport.findNode(id: "counter-value", in: restartedCounter.store.root)?.textContent != beforeText
            }
            #expect(changedAfterRestart == true, "Input handlers must remain active after shutdown -> restart")

            await controller.shutdown()
        }
    }

    // MARK: 6. Platform-Specific Shell & UX Regressions

    #if os(iOS)
    @Test("iOS ShowcaseRootView preserves activeSession identity across .compact <-> .regular horizontalSizeClass transitions")
    func iosSizeClassTransitionPreservesSessionIdentity() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            await controller.ensureStartedAndOpenActive()
            let state = SizeClassHarnessState()
            let initialSession = try #require(controller.activeSession)

            let harness = SizeClassTransitionHarness(controller: controller, state: state)
            try await SimulatorTestSupport.withMountedView(harness, size: CGSize(width: 820, height: 1180)) {
                #expect(controller.activeSession === initialSession)

                state.sizeClass = .compact
                await SimulatorTestSupport.pumpUI(10)
                #expect(controller.activeSession === initialSession)

                state.sizeClass = .regular
                await SimulatorTestSupport.pumpUI(10)
                #expect(controller.activeSession === initialSession)
                #expect(initialSession.debugDiagnostics.isEmpty)
            }

            await controller.shutdown()
        }
    }
    #endif

    #if os(tvOS)
    @Test("tvOS benchmark/media cards are Siri-Remote focusable and Collections card tap updates DOM highlight")
    func tvOSFocusabilityAndCollectionSelectionHighlight() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            // Confirm all 100 benchmark rows & media cards declare focusable(true)
            var nextID: FyreNodeID = 1
            let benchRoot = try LocalVMLParser.parse(
                ShowcaseFixtures.tvBenchmarkVML,
                startingNodeID: &nextID
            )
            var benchFocusableCount = 0
            var stack: [FyreSubtreeNode] = [benchRoot]
            while let node = stack.popLast() {
                if node.tagName == "HStack",
                   let style = node.attributes["style"],
                   style.contains("focusable(true)"),
                   node.children.contains(where: { ($0.attributes["id"] ?? "").hasPrefix("bench-cell-") }) {
                    benchFocusableCount += 1
                }
                stack.append(contentsOf: node.children)
            }
            #expect(benchFocusableCount == 100)

            let mediaRoot = try LocalVMLParser.parse(
                ShowcaseFixtures.tvImagesAndSymbolsVML,
                startingNodeID: &nextID
            )
            var mediaFocusableCards = 0
            stack = [mediaRoot]
            while let node = stack.popLast() {
                if let style = node.attributes["style"], style.contains("focusable(true)") {
                    mediaFocusableCards += 1
                }
                stack.append(contentsOf: node.children)
            }
            #expect(mediaFocusableCards >= 2)

            // Confirm tapping btn-tv-col-select-row-table updates col-card-row-table visual highlight style
            let controller = ShowcaseController()
            await controller.ensureStartedAndOpenActive()
            await controller.ensureSession(for: .collections)
            let colSession = try #require(controller.sessionsByRoute[.collections])
            let cardBefore = try #require(SimulatorTestSupport.findNode(id: "col-card-row-table", in: colSession.store.root))
            let styleBefore = cardBefore.style
            let tapNode = try #require(SimulatorTestSupport.findNode(id: "btn-tv-col-select-row-table", in: colSession.store.root))
            colSession.activate(tapNode.id)
            let highlighted = await SimulatorTestSupport.waitUntil {
                let updatedStyle = SimulatorTestSupport.findNode(id: "col-card-row-table", in: colSession.store.root)?.style
                return updatedStyle != nil && updatedStyle != styleBefore
            }
            #expect(highlighted == true)
            await controller.shutdown()
        }
    }
    #endif

    #if os(watchOS)
    @Test("watchOS ShowcaseRootView mounts navigation modal demo cleanly without lingering sessions")
    func watchOSNavigationModalDemoMountsCleanly() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            controller.selectedRoute = .navigation
            await controller.ensureStarted()
            await controller.ensureSession(for: .navigation)
            let navSession = try #require(controller.sessionsByRoute[.navigation])
            #expect(navSession.store.root != nil)

            try await SimulatorTestSupport.withMountedView(
                ShowcaseRootView(controller: controller),
                size: SimulatorTestSupport.defaultHostSize
            ) {
                #expect(navSession.debugDiagnostics.isEmpty)
            }
            await controller.shutdown()
        }
    }
    #endif

    #if os(visionOS)
    @Test("visionOS ShowcaseRootView presents VML sheet without colliding with side-panel inspector")
    func visionOSNonCollidingSheetAndInspector() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            controller.selectedRoute = .navigation
            await controller.ensureStartedAndOpenActive()
            await controller.ensureSession(for: .navigation)
            let navSession = try #require(controller.sessionsByRoute[.navigation])

            try await SimulatorTestSupport.withMountedView(
                ShowcaseRootView(controller: controller),
                size: SimulatorTestSupport.defaultHostSize
            ) {
                let sheetBtn = try #require(SimulatorTestSupport.findNode(id: "btn-nav-sheet", in: navSession.store.root))
                navSession.activate(sheetBtn.id)
                #expect(await SimulatorTestSupport.waitUntil { navSession.navigation.activeSheet != nil } == true)
                await SimulatorTestSupport.pumpUI(8)
                #expect(navSession.debugDiagnostics.isEmpty)
            }
            await controller.shutdown()
        }
    }
    #endif

    @Test("Phase 2 FyreImageLoader, FyreFontRegistry, and DX hooks operate cleanly on every Apple platform")
    func phase2MediaAndDXCrossPlatformSmoke() async throws {
        // Platform-adaptive cache ceiling (16 entries on watchOS, 64 elsewhere).
        let config = FyreImageLoaderConfiguration.default
        #if os(watchOS)
        #expect(config.maxEntries == 16)
        #expect(config.maxMemoryBytes == 16 * 1024 * 1024)
        #else
        #expect(config.maxEntries == 64)
        #expect(config.maxMemoryBytes == 64 * 1024 * 1024)
        #endif

        // Synthesize and decode an in-memory PNG via ImageIO on the target simulator OS.
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let ctx = try #require(CGContext(
            data: nil,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: 16 * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ))
        ctx.setFillColor(red: 0.2, green: 0.6, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let cgImage = try #require(ctx.makeImage())
        let pngData = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        #expect(CGImageDestinationFinalize(dest))

        let decoded = try FyreImageLoader.decodeImage(from: pngData as Data, maxPixelDimension: 128)
        #expect(decoded.pixelWidth == 16)
        #expect(decoded.pixelHeight == 16)

        // CoreText font registry rejects invalid payloads cleanly without crashing.
        let fontRegistry = FyreFontRegistry()
        #expect(throws: FyreFontRegistrationError.invalidFontData) {
            _ = try fontRegistry.registerFont(data: Data("bad-font".utf8))
        }

        // DevTools safe teardown & highlight overlay state.
        #expect(FyreLoggers.subsystem == "dev.fyre.crane")
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        #if DEBUG
        engine.devToolsOptions = FyreDevToolsOptions(enabled: true, host: "127.0.0.1", port: 9555)
        #endif
        let session = try await engine.openTab()
        #if DEBUG
        #expect(engine.activeDevToolsInfo?.port == 9555)
        session.setHighlightedNode(7, label: "<Text#7>")
        #expect(session.highlightedNodeID == 7)
        #endif
        await engine.shutdown()
        #if DEBUG
        #expect(host.devToolsStopCount == 1)
        #expect(host.lifecycleTrace.last == .hostShutdown)
        #endif

        // Phase 3 cross-platform checks: ARIA spec, Dynamic Type scale, display refresh,
        // file-picker UTType parsing, and programmatic scroll command validation.
        let spec = FyreAccessibilitySpec.parse(from: [
            "role": "heading",
            "aria-level": "2",
            "aria-label": "Dashboard",
            "aria-live": "polite",
        ])
        #expect(spec.resolvedTraits.contains(.isHeader))
        #expect(spec.resolvedHeadingLevel == .h2)
        #expect(spec.livePoliteness == .polite)
        #expect(FyreDynamicTypeScale.scaleFactor(for: .large) == 1.0)
        #expect(FyreDisplayMetrics.currentRefreshRateHz() >= 60.0)
        #expect(FyreFilePickerCoordinator.resolveContentTypes(from: ["image/*", ".pdf"]).contains(.pdf))
    }

    // MARK: 7. Device-Native RFC 9110 Accept Negotiation & Platform-Exclusive Views

    @Test("Device Native route negotiates live RFC 9110 Accept header and renders platform-exclusive views cleanly")
    func deviceNativeNegotiatesAndRendersPlatformViews() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            controller.selectedRoute = .deviceNative
            await controller.ensureStartedAndOpen(.deviceNative)

            let session = try #require(controller.sessionsByRoute[.deviceNative])
            let view = FyreView(session: session)
                .environment(controller.engine)
                .environment(controller.engine.modifierParser)

            try await SimulatorTestSupport.withMountedView(view, size: SimulatorTestSupport.defaultHostSize) {
                let ready = await SimulatorTestSupport.waitUntil {
                    session.store.root != nil
                }
                #expect(ready == true)
                await SimulatorTestSupport.pumpUI(8)

                let header = try #require(controller.host.lastRequestAcceptHeader(for: session.id))
                let parsed = try #require(FyreAcceptHeader.parse(header))
                let source = controller.vmlSource(for: .deviceNative)

                #if os(visionOS)
                #expect(parsed.profile.target == .visionos)
                #expect(source.contains("<RealityView"))
                #expect(source.contains("ornament("))
                #expect(source.contains("glassBackgroundEffect("))
                #elseif os(macOS)
                #expect(parsed.profile.target == .macos)
                #expect(source.contains("<HSplitView"))
                #expect(source.contains("<VSplitView"))
                #expect(source.contains("<PasteButton"))
                #elseif os(tvOS)
                #expect(parsed.profile.target == .tvos)
                #expect(source.contains("focusSection()"))
                #expect(source.contains("buttonStyle(.card)"))
                #elseif os(watchOS)
                #expect(parsed.profile.target == .watchos)
                #expect(source.contains("digitalCrownRotation($crownValue)"))
                #expect(source.contains("tabViewStyle(.verticalPage)"))
                #else
                #expect(parsed.profile.target == .ios || parsed.profile.target == .ipados)
                #expect(source.contains("<EditButton"))
                #expect(source.contains("<MultiDatePicker"))
                #endif

                #expect(
                    session.debugDiagnostics.isEmpty,
                    "Device Native emitted diagnostics on \(parsed.profile.target.rawValue): \(session.debugDiagnostics.map(\.message))"
                )
            }

            #if os(macOS)
            // Regression test: toggling the VML Source viewer while Device Native (HSplitView +
            // VSplitView + Table) is mounted inside ShowcaseRootView must never trigger AppKit's
            // SplitViewChildController infinite constraint-update crash.
            let shell = ShowcaseRootView(controller: controller)
            try await SimulatorTestSupport.withMountedView(shell, size: CGSize(width: 1200, height: 800)) {
                await SimulatorTestSupport.pumpUI(6)
                controller.showVMLInspector = true
                await SimulatorTestSupport.pumpUI(10)
                controller.showVMLInspector = false
                await SimulatorTestSupport.pumpUI(6)
                controller.showVMLInspector = true
                await SimulatorTestSupport.pumpUI(10)
                #expect(controller.showVMLInspector == true)
                #expect(session.debugDiagnostics.isEmpty)
            }
            #endif

            await controller.shutdown()
        }
    }

    @Test("Remote @font-face registration succeeds on target CoreText/libGSFont without duplicate-name failure")
    func remoteFontRegistrationSucceedsOnTargetPlatform() async throws {
        try await SimulatorTestSupport.withWarningDiagnostics {
            let controller = ShowcaseController()
            try await controller.engine.start()
            controller.engine.fontRegistry.unregisterAll()
            controller.engine.fontRegistry.clearDiskCache()

            let editorial = try await controller.engine.fontRegistry.loadFont(
                FyreFontFaceDescriptor(
                    family: "FyreEditorial",
                    sourceURL: URL(string: "https://fonts.fyre.local/editorial.ttf"),
                    weight: .regular,
                    style: .normal,
                    display: .swap
                )
            )
            let typewriter = try await controller.engine.fontRegistry.loadFont(
                FyreFontFaceDescriptor(
                    family: "FyreTypewriter",
                    sourceURL: URL(string: "https://fonts.fyre.local/typewriter.ttf"),
                    weight: .regular,
                    style: .normal,
                    display: .swap
                )
            )

            #expect(!editorial.postScriptNames.isEmpty)
            #expect(!typewriter.postScriptNames.isEmpty)
            #expect(controller.engine.fontRegistry.isRegistered(familyName: "FyreEditorial"))
            #expect(controller.engine.fontRegistry.isRegistered(familyName: "FyreTypewriter"))
            #expect(controller.engine.fontRegistry.resolveCustomFont(family: "FyreEditorial").matchedAlias == true)
            #expect(controller.engine.fontRegistry.resolveCustomFont(family: "FyreTypewriter").matchedAlias == true)

            controller.engine.fontRegistry.unregisterAll()
            controller.engine.fontRegistry.clearDiskCache()
            await controller.shutdown()
        }
    }
}
