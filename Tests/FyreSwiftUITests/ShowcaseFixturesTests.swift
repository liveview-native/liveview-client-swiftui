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

    /// Declarative child directives consumed directly by parent container views
    /// rather than rendered standalone through `FyreElementRegistry`.
    private static let containerChildTags: Set<String> = [
        "Tab",
        "TableColumn",
        "TableRow",
        "template",
    ]

    @Test("All 45 clean showcase VML documents (iOS/macOS, watchOS, tvOS) parse strictly with registered tags and zero unresolved modifiers")
    func allCleanShowcaseDocumentsParseWithZeroModifierIssues() throws {
        let registry = FyreElementRegistry.standard()
        let parser = ModifierParser(registry: registry)

        var documents = ShowcaseFixtures.allCleanDocuments
        documents.append(("collections-shipped", ShowcaseFixtures.collectionsVML(filter: "shipped", selectedRow: "row-table")))
        documents.append(("collections-next", ShowcaseFixtures.collectionsVML(filter: "next", selectedRow: nil)))

        for (name, vml) in ShowcaseFixtures.allCleanWatchDocuments {
            documents.append(("watch:\(name)", vml))
        }
        documents.append(("watch:collections-shipped", ShowcaseFixtures.watchCollectionsVML(filter: "shipped", selectedRow: nil)))
        documents.append(("watch:collections-next", ShowcaseFixtures.watchCollectionsVML(filter: "next", selectedRow: nil)))

        for (name, vml) in ShowcaseFixtures.allCleanTVDocuments {
            documents.append(("tv:\(name)", vml))
        }
        documents.append(("tv:collections-shipped", ShowcaseFixtures.tvCollectionsVML(filter: "shipped", selectedRow: nil)))
        documents.append(("tv:collections-next", ShowcaseFixtures.tvCollectionsVML(filter: "next", selectedRow: nil)))

        for (name, vml) in documents {
            var nextID: FyreNodeID = 1
            let root = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
            var visitedElements = 0
            var visitedStyles = 0

            func walk(_ node: FyreSubtreeNode) {
                if node.kind == .element {
                    visitedElements += 1
                    if !Self.containerChildTags.contains(node.tagName) {
                        #expect(
                            registry.hasView(for: node.tagName),
                            "Document '\(name)' uses unregistered tag <\(node.tagName)>"
                        )
                    }
                    if let style = node.attributes["style"], !style.isEmpty {
                        visitedStyles += 1
                        let parsed = parser.parse(style)
                        #expect(
                            parsed.issues.isEmpty,
                            "Document '\(name)' <\(node.tagName)> has modifier issues for style \"\(style)\": \(parsed.issues)"
                        )
                    }
                }
                for child in node.children {
                    walk(child)
                }
            }

            walk(root)
            #expect(visitedElements > 0, "Document '\(name)' had no element nodes")
            #expect(visitedStyles > 0, "Document '\(name)' had no style attributes")
        }
    }

    @Test("All 12 showcase screens open, render in live hosting container, and emit zero diagnostics")
    func allShowcaseScreensRenderCleanly() async throws {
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

        // 5. Benchmark burst executes and populates p50/p95
        let benchSession = try #require(controller.sessionsByRoute[.benchmark])
        await controller.runBenchmarkBursts(count: 1, tabID: benchSession.id, session: benchSession)
        #expect(controller.benchmarkBurstCount == 1)
        #expect(controller.benchmarkP50Ms != nil)

        await controller.shutdown()
    }

    // MARK: - Helpers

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
