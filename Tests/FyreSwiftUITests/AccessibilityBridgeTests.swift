import Foundation
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

@Suite("Phase 3 Accessibility Bridge (#1590)", .serialized)
struct AccessibilityBridgeTests {
    @MainActor
    private static func spinMainRunLoop(_ seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
    }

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
                spinMainRunLoop(0.01)
                try? await Task.sleep(for: .milliseconds(10))
                if condition() { return true }
            }
        }
        return condition()
    }

    @Test("FyreAccessibilitySpec maps all ARIA roles, labels, hints, values, headings, hidden, and live regions")
    func parsesARIASpecAccurately() {
        #expect(FyreAccessibilitySpec.parse(from: [:]) == .empty)
        #expect(FyreAccessibilitySpec.parse(from: ["id": "foo", "style": "padding(8)"]) == .empty)

        let heading = FyreAccessibilitySpec.parse(from: [
            "role": "HEADING",
            "aria-level": "2",
            "aria-label": "Account Summary",
            "aria-description": "Displays current balances",
        ])
        #expect(heading.hasExplicitSemantics)
        #expect(heading.resolvedTraits.contains(.isHeader))
        #expect(heading.resolvedHeadingLevel == .h2)
        #expect(heading.label == "Account Summary")
        #expect(heading.hint == "Displays current balances")

        let slider = FyreAccessibilitySpec.parse(from: [
            "role": "slider",
            "aria-valuenow": "45",
            "aria-valuemin": "0",
            "aria-valuemax": "100",
        ])
        #expect(slider.resolvedValue == "45%")

        let customRange = FyreAccessibilitySpec.parse(from: [
            "aria-valuenow": "3",
            "aria-valuemin": "1",
            "aria-valuemax": "5",
        ])
        #expect(customRange.resolvedValue == "3 of 5")

        let valueTextWins = FyreAccessibilitySpec.parse(from: [
            "aria-valuenow": "3",
            "aria-valuetext": "Three stars",
            "aria-expanded": "true",
            "aria-disabled": "true",
        ])
        #expect(valueTextWins.resolvedValue == "Three stars, Expanded, Disabled")

        let checkbox = FyreAccessibilitySpec.parse(from: [
            "role": "checkbox",
            "aria-checked": "mixed",
            "aria-selected": "true",
            "aria-label": "Select all",
            "aria-hint": "Toggles every row",
        ])
        #expect(checkbox.resolvedTraits.contains(.isToggle))
        #expect(checkbox.resolvedTraits.contains(.isSelected))
        #expect(checkbox.resolvedValue == "Mixed")
        #expect(checkbox.hint == "Toggles every row")
        #expect(checkbox.childBehavior == .combine)

        let alert = FyreAccessibilitySpec.parse(from: ["role": "alert"])
        #expect(alert.livePoliteness == .assertive)
        #expect(alert.resolvedTraits.contains(.isStaticText))

        let status = FyreAccessibilitySpec.parse(from: ["role": "status"])
        #expect(status.livePoliteness == .polite)

        let hidden = FyreAccessibilitySpec.parse(from: ["aria-hidden": "true"])
        #expect(hidden.hidden == true)

        let region = FyreAccessibilitySpec.parse(from: ["role": "navigation", "aria-label": "Main Menu"])
        #expect(region.childBehavior == .contain)
    }

    @Test("FyreNode separately tracks accessibilitySpec and flattens liveRegionAnnouncementText skipping aria-hidden")
    @MainActor
    func nodeTracksAccessibilitySpecAndLiveRegionText() {
        let hiddenChild = FyreNode(
            id: 3,
            kind: .element,
            tagName: "Text",
            attributes: ["aria-hidden": "true"],
            children: [FyreNode(id: 4, kind: .text, textValue: "Decorative")]
        )
        let visibleChild = FyreNode(
            id: 5,
            kind: .element,
            tagName: "Text",
            children: [FyreNode(id: 6, kind: .text, textValue: "3 items saved")]
        )
        let region = FyreNode(
            id: 2,
            kind: .element,
            tagName: "HStack",
            attributes: ["aria-live": "polite"],
            children: [hiddenChild, visibleChild]
        )

        #expect(region.accessibilitySpec.livePoliteness == .polite)
        #expect(region.liveRegionAnnouncementText == "3 items saved")

        region.setAttribute("aria-label", value: "Explicit status label")
        #expect(region.liveRegionAnnouncementText == "Explicit status label")

        region.removeAttribute("aria-label")
        region.setAttribute("aria-live", value: "assertive")
        #expect(region.accessibilitySpec.livePoliteness == .assertive)
        #expect(region.liveRegionAnnouncementText == "3 items saved")
    }

    @Test("FyreDynamicTypeScale covers all 12 DynamicTypeSize cases monotonically around .large == 1.0")
    func dynamicTypeScaleMonotonicMapping() {
        #expect(FyreDynamicTypeScale.scaleFactor(for: .large) == 1.0)
        let ordered: [DynamicTypeSize] = [
            .xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge,
            .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5,
        ]
        let scales = ordered.map { FyreDynamicTypeScale.scaleFactor(for: $0) }
        for index in 1..<scales.count {
            #expect(scales[index] > scales[index - 1])
        }
        #expect(scales.first! > 0.7 && scales.first! < 1.0)
        #expect(scales.last! > 3.0)
    }

    #if os(macOS)
    @Test("Live FyreView announces aria-live mutations, propagates Dynamic Type to CSS env, and tracks DOM focus")
    @MainActor
    func liveFyreViewAccessibilityIntegration() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            var announcements: [(text: String, politeness: FyreAriaLivePoliteness)] = []
            let previousHook = FyreAccessibilityAnnouncementDispatcher.onAnnounce
            FyreAccessibilityAnnouncementDispatcher.onAnnounce = { text, politeness in
                announcements.append((text, politeness))
            }
            defer {
                FyreAccessibilityAnnouncementDispatcher.onAnnounce = previousHook
            }

            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host)
            let session = try await engine.openTab(url: URL(string: "https://fyre.local/a11y")!)

            let doc = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [
                    FyreSubtreeNode(
                        id: 2,
                        kind: .element,
                        tagName: "VStack",
                        attributes: ["role": "main", "aria-label": "Checkout"],
                        children: [
                            FyreSubtreeNode(
                                id: 3,
                                kind: .element,
                                tagName: "Text",
                                attributes: ["role": "heading", "aria-level": "1"],
                                children: [FyreSubtreeNode(id: 4, kind: .text, textValue: "Order Review")]
                            ),
                            FyreSubtreeNode(
                                id: 5,
                                kind: .element,
                                tagName: "Text",
                                attributes: ["id": "live-status", "aria-live": "polite"],
                                children: [FyreSubtreeNode(id: 6, kind: .text, textValue: "Cart ready")]
                            ),
                            FyreSubtreeNode(
                                id: 7,
                                kind: .element,
                                tagName: "Button",
                                attributes: ["aria-label": "Place Order", "aria-hint": "Charges your card"],
                                children: [FyreSubtreeNode(id: 8, kind: .text, textValue: "Submit")]
                            ),
                        ]
                    ),
                ]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let view = FyreView(session: session)
                .environment(\.dynamicTypeSize, .accessibility2)
                .frame(width: 360, height: 280)
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 360, height: 280)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 360, height: 280),
                styleMask: [.titled, .closable],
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

            // 1. Dynamic Type (.accessibility2 = 33/17) propagates to host.cssEnv
            let expectedScale = FyreDynamicTypeScale.scaleFactor(for: .accessibility2)
            let envSynced = await Self.waitUntil {
                guard let env = host.cssEnv(for: session.id) else { return false }
                return abs(env.preferredTextScale - expectedScale) < 0.001
            }
            #expect(envSynced == true)

            // 2. Refresh rate reported dynamically (> 0)
            let viewportSynced = await Self.waitUntil {
                (host.viewport(for: session.id)?.refreshRateHz ?? 0) >= 60
            }
            #expect(viewportSynced == true)

            // 3. Initial aria-live="polite" region announces on appear
            let initialAnnounced = await Self.waitUntil {
                announcements.contains { $0.text == "Cart ready" && $0.politeness == .polite }
            }
            #expect(initialAnnounced == true)

            // 4. Updating live-region text triggers a new announcement
            host.emitOps(tabID: session.id, ops: [
                .setAttribute(nodeID: 5, name: "aria-live", value: "assertive"),
                .setText(nodeID: 6, text: "Payment succeeded"),
            ])
            let updatedAnnounced = await Self.waitUntil {
                announcements.contains { $0.text == "Payment succeeded" && $0.politeness == .assertive }
            }
            #expect(updatedAnnounced == true)

            // 5. Programmatic DOM focus updates store.focusedNodeID cleanly with zero diagnostics
            host.emitOps(tabID: session.id, ops: [.setFocus(nodeID: 7)])
            let focusSynced = await Self.waitUntil {
                session.store.focusedNodeID == 7
            }
            #expect(focusSynced == true)
            #expect(session.debugDiagnostics.isEmpty)

            await engine.shutdown()
        }
    }
    #endif
}
