import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI
@testable import FyreShowcaseKit

@Suite("Advanced SwiftUI Animations & Motion Tests")
@MainActor
struct AnimationModifiersTests {
    @Test("Parses chained Animation timings, interpolatingSpring, timingCurve, and rejects invalid arguments")
    func parsesChainedAnimationsAndCurves() {
        let parser = ModifierParser(registry: .standard())
        let validStyles = [
            "animation(.spring(duration: 0.5, bounce: 0.3).delay(0.12), value: tick)",
            "animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: tick)",
            "animation(.linear(duration: 0.4).repeatCount(3, autoreverses: false).speed(1.5), value: tick)",
            "animation(.interpolatingSpring(mass: 1.0, stiffness: 140, damping: 8, initialVelocity: 2), value: tick)",
            "animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.9), value: tick)",
        ]
        for style in validStyles {
            let parsed = parser.parse(style)
            #expect(parsed.issues.isEmpty, "Unexpected issue in \(style): \(parsed.issues)")
            #expect(parsed.modifiers.count == 1)
        }

        let invalidStyles = [
            "animation(.linear(duration: 0.5).speed(0), value: tick)",
            "animation(.linear(duration: 0.5).delay(-0.2), value: tick)",
            "animation(.linear(duration: 0.5).repeatCount(0), value: tick)",
            "animation(.interpolatingSpring(stiffness: -10, damping: 5), value: tick)",
        ]
        for style in invalidStyles {
            let parsed = parser.parse(style)
            #expect(!parsed.issues.isEmpty, "Expected invalid style to fail: \(style)")
        }
    }

    @Test("Parses ContentTransition.numericText and rich AnyTransition combinations")
    func parsesNumericTextAndRichTransitions() {
        let parser = ModifierParser(registry: .standard())
        let validStyles = [
            "contentTransition(.numericText)",
            "contentTransition(.numericText())",
            "contentTransition(.numericText(countsDown: true))",
            "transition(.blurReplace)",
            "transition(.move(edge: .bottom).combined(with: .opacity))",
            "transition(.push(from: .trailing))",
            "transition(.scale(scale: 0.75, anchor: .topLeading))",
            "transition(.offset(x: 0, y: 24))",
            "transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .scale(scale: 0.8).combined(with: .opacity)))",
        ]
        for style in validStyles {
            let parsed = parser.parse(style)
            #expect(parsed.issues.isEmpty, "Unexpected issue in \(style): \(parsed.issues)")
            #expect(parsed.modifiers.count == 1)
        }
    }

    @Test("Parses and renders PhaseAnimatorModifier and KeyframeAnimatorModifier cleanly")
    func parsesAndRendersPhaseAndKeyframeAnimators() {
        let parser = ModifierParser(registry: .standard())
        let validStyles = [
            "phaseAnimator(.float)",
            "phaseAnimator(.heartbeat)",
            "phaseAnimator(.breatheGlow)",
            "phaseAnimator(.orbit)",
            "phaseAnimator(.tilt3D)",
            "phaseAnimator(.pulse, trigger: step)",
            "keyframeAnimator(.jellyBounce, trigger: tick)",
            "keyframeAnimator(.shakeError, trigger: tick)",
            "keyframeAnimator(.cardFlip3D, trigger: tick)",
            "keyframeAnimator(.elasticPop, trigger: tick)",
            "keyframeAnimator(.rocketLaunch, trigger: tick)",
            "keyframeAnimator(.jellyBounce, repeating: true)",
        ]
        for style in validStyles {
            let parsed = parser.parse(style)
            #expect(parsed.issues.isEmpty, "Unexpected issue in \(style): \(parsed.issues)")
            #expect(parsed.modifiers.count == 1)
        }

        // Reject mutually exclusive trigger + repeating on keyframeAnimator
        let conflicting = parser.parse("keyframeAnimator(.jellyBounce, trigger: tick, repeating: true)")
        #expect(!conflicting.issues.isEmpty)
    }

    @Test("Animations & Motion showcase renders with zero diagnostics and executes every atomic RenderOp interaction")
    func animationsShowcaseInteractiveFlow() async throws {
        let controller = ShowcaseController()
        controller.selectedRoute = .animations
        await controller.ensureStartedAndOpenActive()

        let session = try #require(controller.sessionsByRoute[.animations])
        #expect(session.store.root != nil)
        #expect(
            session.debugDiagnostics.isEmpty,
            "Animations showcase emitted initial diagnostics: \(session.debugDiagnostics.map(\.message))"
        )

        func findNode(_ elementID: String) -> FyreNode? {
            guard let root = session.store.root else { return nil }
            var stack: [FyreNode] = [root]
            while let current = stack.popLast() {
                if current.explicitID == elementID || current.attributes["id"] == elementID {
                    return current
                }
                stack.append(contentsOf: current.children)
            }
            return nil
        }

        func activateAndWait(_ elementID: String) async throws {
            let node = try #require(findNode(elementID), "Missing element '\(elementID)'")
            let seqBefore = session.store.lastSequence
            session.activate(node.id)
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while session.store.lastSequence <= seqBefore && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(15))
            }
            #expect(session.store.lastSequence > seqBefore, "No commit received after activating '\(elementID)'")
        }

        // 1. Matched geometry tab switch preserves NamespaceContext and moves pill
        try await activateAndWait("btn-anim-tab-keyframes")
        #expect(findNode("anim-tab-bar")?.attributes["activeTab"] == "keyframes")
        #expect(findNode("anim-tab-pill") != nil)

        // 2. Hero card expand & collapse morphs via atomic removeNode + insertSubtree
        try await activateAndWait("btn-anim-hero-toggle")
        #expect(findNode("anim-hero-stage")?.attributes["heroExpanded"] == "true")
        try await activateAndWait("btn-anim-hero-toggle")
        #expect(findNode("anim-hero-stage")?.attributes["heroExpanded"] == "false")

        // 3. Spring race + staggered wave
        try await activateAndWait("btn-anim-race")
        #expect(findNode("anim-race-orb-bouncy")?.attributes["raceTick"] == "1")
        try await activateAndWait("btn-anim-wave")
        #expect(findNode("anim-wave-dot-4")?.attributes["waveTick"] == "1")

        // 4. Multi-track KeyframeAnimator triggers
        try await activateAndWait("btn-anim-kf-all")
        #expect(findNode("anim-kf-jelly")?.attributes["tick"] == "1")
        #expect(findNode("anim-kf-rocket")?.attributes["tick"] == "1")

        // 5. Rolling numericText odometer
        try await activateAndWait("btn-anim-odo-add")
        #expect(findNode("anim-odometer")?.attributes["odometerTick"] == "1")
        let odoText = findNode("anim-odometer")?.children.filter { $0.kind == .text }.map(\.textValue).joined()
        #expect(odoText == "1,161")

        // 6. 3D card flip + symbol effects pulse
        try await activateAndWait("btn-anim-flip-card")
        #expect(findNode("anim-flip-front")?.attributes["flipped"] == "true")
        try await activateAndWait("btn-anim-sym-pulse")
        #expect(findNode("anim-sym-wiggle")?.attributes["symTick"] == "1")

        #expect(
            session.debugDiagnostics.isEmpty,
            "Animations interactions emitted diagnostics: \(session.debugDiagnostics.map(\.message))"
        )

        await controller.shutdown()
    }

    @Test("VMLSyntaxHighlighter preserves exact characters and produces multi-color runs for VML and embedded SwiftUI styles")
    func vmlSyntaxHighlighterPreservesTextAndTokenizesMarkupAndStyles() {
        let sample = """
        <!-- Spatial hero card -->
        <VStack id="hero" spacing="12" style='padding(16).background(.blue.opacity(0.2)).matchedGeometryEffect(id: "pill", in: animHero).keyframeAnimator(.jellyBounce, trigger: tick)'>
          <Text>Fyre &amp; SwiftUI &lt;3</Text>
          <Button id="go" disabled="false" style="animation(.spring(duration: 0.45, bounce: 0.3).delay(0.1), value: $step)" />
        </VStack>
        """

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let attributed = VMLSyntaxHighlighter.highlight(sample, colorScheme: scheme)
            #expect(String(attributed.characters) == sample)
            #expect(attributed.runs.count > 25)
            let distinctColors = Set(attributed.runs.compactMap { $0.foregroundColor?.description })
            #expect(distinctColors.count >= 6)
        }

        // Malformed / unclosed input never crashes and preserves exact text.
        let malformed = "<VStack id=\"unclosed style='padding(16) <!-- unterminated"
        let highlightedMalformed = VMLSyntaxHighlighter.highlight(malformed, colorScheme: .dark)
        #expect(String(highlightedMalformed.characters) == malformed)
    }
}
