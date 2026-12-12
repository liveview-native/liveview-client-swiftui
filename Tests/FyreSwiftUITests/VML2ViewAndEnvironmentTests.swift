import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

@MainActor
private final class LocaleRecorder {
    var values: [String: Locale] = [:]
}

private struct LocaleProbeView: View {
    let onRead: @MainActor (Locale) -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = onRead(locale)
        SwiftUI.Color.clear.frame(width: 12, height: 12)
    }
}

@Suite("VML 2.0 View & Environment Conformance Tests", .serialized)
@MainActor
struct VML2ViewAndEnvironmentTests {

    // MARK: - Helpers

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
            // Drain deferred `Task { @MainActor in notifyObservers(event) }` deliveries.
            await Task.yield()
            await Task.yield()
            return captured
        }
    }

    private func parseSingleRootElement(_ vml: String) throws -> FyreNode {
        var nextID: FyreNodeID = 1
        let subtree = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        let document = FyreNode(subtree: subtree)
        return try #require(document.children.first { $0.kind == .element })
    }

    private func parseEnvironmentModifier(_ style: String) throws -> EnvironmentModifier {
        let parser = ModifierParser(registry: .standard())
        let parsed = parser.parse(style)
        #expect(parsed.issues.isEmpty, "Expected no parse issues for '\(style)', got: \(parsed.issues)")
        let modifier = try #require(parsed.modifiers.first?.viewModifier?.modifier as? EnvironmentModifier)
        return modifier
    }

    private func parseEnvironmentCall(_ style: String) throws -> ModifierCall {
        let parsed = ModifierSyntaxParser.parseChains(from: style)
        return try #require(parsed.calls.first)
    }

    // MARK: - 1. FyreNumberParsing.parseNumericRange

    @Test("FyreNumberParsing.parseNumericRange parses closed and half-open ranges and returns nil silently when absent or blank")
    func parseNumericRangeValidAndAbsent() async throws {
        let absentNode = FyreNode(id: 95_001, kind: .element, tagName: "Slider")
        let blankNode = FyreNode(id: 95_002, kind: .element, tagName: "Slider", attributes: ["in": "   \n\t  "])

        let silentEvents = await captureDiagnostics {
            #expect(FyreNumberParsing.parseNumericRange(node: absentNode) == nil)
            #expect(FyreNumberParsing.parseNumericRange(node: blankNode) == nil)
        }
        #expect(silentEvents.isEmpty)

        let closedNode = FyreNode(id: 95_003, kind: .element, tagName: "Slider", attributes: ["in": " 0 ... 100 "])
        let closed = try #require(FyreNumberParsing.parseNumericRange(node: closedNode))
        #expect(closed.lower == 0.0)
        #expect(closed.upper == 100.0)

        let negativeFloatNode = FyreNode(id: 95_004, kind: .element, tagName: "Slider", attributes: ["in": "-5.5...10.25"])
        let negativeFloat = try #require(FyreNumberParsing.parseNumericRange(node: negativeFloatNode))
        #expect(negativeFloat.lower == -5.5)
        #expect(negativeFloat.upper == 10.25)

        let halfOpenNode = FyreNode(id: 95_005, kind: .element, tagName: "Slider", attributes: ["in": "0..<100"])
        let halfOpen = try #require(FyreNumberParsing.parseNumericRange(node: halfOpenNode))
        #expect(halfOpen.lower == 0.0)
        #expect(halfOpen.upper == (100.0).nextDown)
        #expect(halfOpen.upper < 100.0)
        #expect(halfOpen.upper >= 99.0)

        // Inverted closed range passes through (lower, upper) so caller normalizes with existing diagnostics.
        let invertedClosedNode = FyreNode(id: 95_006, kind: .element, tagName: "Slider", attributes: ["in": "100...0"])
        let invertedClosed = try #require(FyreNumberParsing.parseNumericRange(node: invertedClosedNode))
        #expect(invertedClosed.lower == 100.0)
        #expect(invertedClosed.upper == 0.0)
    }

    @Test("FyreNumberParsing.parseNumericRange rejects malformed operators, non-finite/hex tokens, and empty/inverted half-open ranges with FYRE-ATTR-001")
    func parseNumericRangeInvalidDiagnostics() async {
        let invalidInputs = [
            "10",
            "0..10",
            "0...1...2",
            "0..<1..<2",
            "0...1..<2",
            "0...<1",
            "0....1",
            "...10",
            "0...",
            "..<10",
            "0..<",
            "0x1...10",
            "0...0x1p4",
            "NaN...10",
            "0...NaN",
            "0...inf",
            "-infinity...10",
            "abc...def",
            "5..<5",
            "10..<5",
        ]

        let events = await captureDiagnostics {
            for (offset, raw) in invalidInputs.enumerated() {
                let node = FyreNode(
                    id: FyreNodeID(95_100 + offset),
                    kind: .element,
                    tagName: "Slider",
                    attributes: ["in": raw]
                )
                let parsed = FyreNumberParsing.parseNumericRange(node: node)
                #expect(parsed == nil, "Expected parseNumericRange to reject '\(raw)'")
            }
        }

        let attrEvents = events.filter { $0.code == "FYRE-ATTR-001" }
        #expect(attrEvents.count == invalidInputs.count)
        #expect(attrEvents.contains { $0.message.contains("Invalid empty or inverted half-open range") })
    }

    // MARK: - 2. Slider `in=` Conformance (VML 2.0 §10.2)

    @Test("Slider supports closed and half-open in= ranges, normalizes inverted in=, diagnoses invalid in=, and respects explicit min/max precedence")
    func sliderInRangeBoundsAndPrecedence() async throws {
        // Closed range via LocalVMLParser (verifies inferred controlState has nil min/max).
        let closedSlider = try parseSingleRootElement(#"<Slider value="25" in="0...100"><Text>Volume</Text></Slider>"#)
        let closedBounds = Slider.resolveBounds(for: closedSlider, session: nil)
        #expect(closedBounds == 0.0...100.0)
        #expect(Slider.resolveCurrentValue(for: closedSlider, in: closedBounds, session: nil) == 25.0)

        // Half-open range with discrete integer step (XML attribute value uses `&lt;` which decodes to `0..<10`).
        let halfOpenSlider = try parseSingleRootElement(#"<Slider value="5" in="0..&lt;10" step="1"><Text>Rating</Text></Slider>"#)
        #expect(halfOpenSlider.attributeValue(for: "in") == "0..<10")
        let halfOpenBounds = Slider.resolveBounds(for: halfOpenSlider, session: nil)
        #expect(halfOpenBounds.lowerBound == 0.0)
        #expect(halfOpenBounds.upperBound == (10.0).nextDown)
        #expect(halfOpenBounds.upperBound < 10.0)
        #expect(Slider.resolveStep(for: halfOpenSlider, in: halfOpenBounds, session: nil) == 1.0)

        // Direct FyreNode with decoded half-open range string.
        let directHalfOpenSlider = FyreNode(
            id: 95_200,
            kind: .element,
            tagName: "Slider",
            attributes: ["in": "0..<10", "step": "1"]
        )
        #expect(Slider.resolveBounds(for: directHalfOpenSlider, session: nil) == halfOpenBounds)

        // Inverted closed range in="100...0" normalizes to 0...100 and emits FYRE-ATTR-001.
        let invertedSlider = try parseSingleRootElement(#"<Slider value="40" in="100...0" />"#)
        let invertedEvents = await captureDiagnostics {
            let bounds = Slider.resolveBounds(for: invertedSlider, session: nil)
            #expect(bounds == 0.0...100.0)
        }
        #expect(invertedEvents.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("Normalized inverted Slider range") })

        // Invalid in="NaN...10" emits FYRE-ATTR-001 and falls back cleanly to 0...1.
        let invalidSlider = try parseSingleRootElement(#"<Slider in="NaN...10" />"#)
        let invalidEvents = await captureDiagnostics {
            let bounds = Slider.resolveBounds(for: invalidSlider, session: nil)
            #expect(bounds == 0.0...1.0)
        }
        #expect(invalidEvents.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("NaN...10") })

        // Explicit min/max override in= (full override via LocalVMLParser and direct FyreNode).
        let fullOverrideParsed = try parseSingleRootElement(#"<Slider in="0...100" min="20" max="80" />"#)
        #expect(Slider.resolveBounds(for: fullOverrideParsed, session: nil) == 20.0...80.0)

        let fullOverrideDirect = FyreNode(
            id: 95_201,
            kind: .element,
            tagName: "Slider",
            attributes: ["in": "0...100", "lowerBound": "15", "upperBound": "85"]
        )
        #expect(Slider.resolveBounds(for: fullOverrideDirect, session: nil) == 15.0...85.0)

        // Partial explicit overrides merge cleanly with in=.
        let minOverride = try parseSingleRootElement(#"<Slider in="0...100" min="25" />"#)
        #expect(Slider.resolveBounds(for: minOverride, session: nil) == 25.0...100.0)

        let maxOverride = try parseSingleRootElement(#"<Slider in="10...100" max="60" />"#)
        #expect(Slider.resolveBounds(for: maxOverride, session: nil) == 10.0...60.0)
    }

    // MARK: - 3. Gauge `in=` Conformance (VML 2.0 §10.2)

    @Test("Gauge resolves closed and half-open in= bounds, respects explicit overrides, and renders safely via ImageRenderer")
    func gaugeInRangeBoundsAndRendering() async throws {
        let unitGauge = try parseSingleRootElement(#"<Gauge value="0.75" in="0...1"><Text>Battery</Text></Gauge>"#)
        #expect(Gauge.resolveBounds(for: unitGauge, session: nil) == 0.0...1.0)

        let halfOpenGauge = try parseSingleRootElement(#"<Gauge value="25" in="10..&lt;50"><Text>Load</Text></Gauge>"#)
        #expect(halfOpenGauge.attributeValue(for: "in") == "10..<50")
        let halfOpenBounds = Gauge.resolveBounds(for: halfOpenGauge, session: nil)
        #expect(halfOpenBounds.lowerBound == 10.0)
        #expect(halfOpenBounds.upperBound == (50.0).nextDown)
        #expect(halfOpenBounds.upperBound < 50.0)

        let directHalfOpenGauge = FyreNode(
            id: 95_250,
            kind: .element,
            tagName: "Gauge",
            attributes: ["value": "25", "in": "10..<50"]
        )
        #expect(Gauge.resolveBounds(for: directHalfOpenGauge, session: nil) == halfOpenBounds)

        // Explicit min/max override in=.
        let overrideGauge = try parseSingleRootElement(#"<Gauge value="30" in="0...100" min="20" max="40"><Text>Temp</Text></Gauge>"#)
        #expect(Gauge.resolveBounds(for: overrideGauge, session: nil) == 20.0...40.0)

        let partialGauge = try parseSingleRootElement(#"<Gauge value="30" in="10...90" max="50"><Text>Temp</Text></Gauge>"#)
        #expect(Gauge.resolveBounds(for: partialGauge, session: nil) == 10.0...50.0)

        // Inverted closed in= on Gauge normalizes with FYRE-ATTR-001.
        let invertedGauge = try parseSingleRootElement(#"<Gauge value="5" in="50...10"><Text>Inverted</Text></Gauge>"#)
        let events = await captureDiagnostics {
            #expect(Gauge.resolveBounds(for: invertedGauge, session: nil) == 10.0...50.0)
        }
        #expect(events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("Normalized inverted Gauge range") })

        // Render Slider & Gauge with in= via ImageRenderer.
        let vml = """
        <VStack spacing="12">
            <Slider value="40" in="0...100"><Text>Progress</Text></Slider>
            <Slider value="4" in="0..&lt;10" step="1"><Text>Discrete</Text></Slider>
            <Gauge value="0.75" in="0...1"><Text>Unit Gauge</Text></Gauge>
            <Gauge value="25" in="10..&lt;50"><Text>Half-Open Gauge</Text></Gauge>
        </VStack>
        """
        let root = try parseSingleRootElement(vml)
        let engine = FyreEngine(host: LocalVMLMockHost(), registry: .standard())
        let renderer = ImageRenderer(
            content: NodeView(node: root)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 320, height: 240)
        )
        #expect(renderer.cgImage != nil)
    }

    // MARK: - 4. ScrollView `axis=` Alias & Precedence (VML 2.0 §13.1)

    @Test("ScrollView supports axis= alias alongside axes= with axes taking precedence")
    func scrollViewAxisAliasAndAxesPrecedence() throws {
        let axisHorizontal = try parseSingleRootElement(#"<ScrollView axis="horizontal"><HStack><Text>A</Text></HStack></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axisHorizontal) == .horizontal)

        let axisDotHorizontal = try parseSingleRootElement(#"<ScrollView axis=".horizontal"><HStack><Text>A</Text></HStack></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axisDotHorizontal) == .horizontal)

        let axisAll = try parseSingleRootElement(#"<ScrollView axis="all"><Text>All</Text></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axisAll) == [.horizontal, .vertical])

        let axisSetArray = try parseSingleRootElement(#"<ScrollView axis="[.horizontal, .vertical]"><Text>Both</Text></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axisSetArray) == [.horizontal, .vertical])

        let axesPrecedence = try parseSingleRootElement(#"<ScrollView axes="vertical" axis="horizontal"><Text>Precedence</Text></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axesPrecedence) == .vertical)

        let axesHorizontal = try parseSingleRootElement(#"<ScrollView axes="horizontal"><Text>Legacy</Text></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: axesHorizontal) == .horizontal)

        let defaultVertical = try parseSingleRootElement(#"<ScrollView><Text>Default</Text></ScrollView>"#)
        #expect(ScrollView.resolveAxes(for: defaultVertical) == .vertical)

        let engine = FyreEngine(host: LocalVMLMockHost(), registry: .standard())
        let renderer = ImageRenderer(
            content: NodeView(node: axisHorizontal)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 240, height: 120)
        )
        #expect(renderer.cgImage != nil)
    }

    // MARK: - 5. EnvironmentModifier `\.locale` (VML 2.0 §13.2)

    @Test("EnvironmentModifier parses all valid \\.locale forms")
    func environmentModifierLocaleValidForms() throws {
        let cases: [(style: String, expected: Locale)] = [
            (#"environment(\.locale, Locale(identifier: "fr"))"#, Locale(identifier: "fr")),
            (#"environment(\.locale, Locale.init(identifier: "fr_FR"))"#, Locale(identifier: "fr_FR")),
            (#"environment(\.locale, SwiftUI.Locale(identifier: "pt-BR"))"#, Locale(identifier: "pt-BR")),
            (#"environment(\.locale, Foundation.Locale(identifier: "ko-KR"))"#, Locale(identifier: "ko-KR")),
            (#"environment(\.locale, Foundation.Locale.init(identifier: "nl-NL"))"#, Locale(identifier: "nl-NL")),
            (#"environment(\.locale, Locale("ja-JP"))"#, Locale(identifier: "ja-JP")),
            (#"environment(\.locale, .init(identifier: "es"))"#, Locale(identifier: "es")),
            (#"environment(\.locale, .init("it"))"#, Locale(identifier: "it")),
            (#"environment(\.locale, .current)"#, .current),
            (#"environment(\.locale, Locale.current)"#, .current),
            (#"environment(\.locale, Foundation.Locale.current)"#, .current),
            (#"environment(\.locale, .autoupdatingCurrent)"#, .autoupdatingCurrent),
            (#"environment(\.locale, Locale.autoupdatingCurrent)"#, .autoupdatingCurrent),
            (#"environment(\.locale, "de")"#, Locale(identifier: "de")),
            (#"environment(\EnvironmentValues.locale, Locale(identifier: "fr"))"#, Locale(identifier: "fr")),
        ]

        for entry in cases {
            let modifier = try parseEnvironmentModifier(entry.style)
            if case .locale(let parsed) = modifier {
                #expect(parsed == entry.expected, "Locale mismatch for '\(entry.style)'")
            } else {
                Issue.record("Expected .locale case for '\(entry.style)'")
            }
        }
    }

    @Test("EnvironmentModifier rejects empty locale identifiers and invalid types with ModifierParseError.invalidArgumentValue")
    func environmentModifierLocaleRejectsInvalidInputs() throws {
        let invalidStyles = [
            #"environment(\.locale, Locale(identifier: ""))"#,
            #"environment(\.locale, Locale(identifier: "   "))"#,
            #"environment(\.locale, Locale(""))"#,
            #"environment(\.locale, .init(identifier: ""))"#,
            #"environment(\.locale, "")"#,
            #"environment(\.locale, "  \t  ")"#,
            #"environment(\.locale, Locale())"#,
            #"environment(\.locale, Locale(region: "fr"))"#,
            #"environment(\.locale, Locale(identifier: "fr", extra: "en"))"#,
            #"environment(\.locale, Locale(identifier: 42))"#,
            #"environment(\.locale, 123)"#,
            #"environment(\.locale, true)"#,
            #"environment(\.locale, nil)"#,
            #"environment(\.locale, .dark)"#,
            #"environment(\.locale, Color.current)"#,
            #"environment(\.locale, Color("fr"))"#,
        ]

        let parser = ModifierParser(registry: .standard())
        for style in invalidStyles {
            let call = try parseEnvironmentCall(style)
            do {
                _ = try EnvironmentModifier(syntax: call)
                Issue.record("Expected EnvironmentModifier to reject '\(style)'")
            } catch let error as ModifierParseError {
                if case .invalidArgumentValue(let modifier, let argument, _) = error {
                    #expect(modifier == "EnvironmentModifier")
                    #expect(argument == "locale")
                } else {
                    Issue.record("Expected invalidArgumentValue for '\(style)', got: \(error)")
                }
            }

            let parsed = parser.parse(style)
            #expect(parsed.allAsViewModifiers.modifiers.isEmpty, "Expected no resolved view modifiers for '\(style)'")
            #expect(parsed.issues.contains { $0.code == "FYRE-MOD-002" }, "Expected FYRE-MOD-002 issue for '\(style)'")
        }
    }

    @Test("EnvironmentModifier propagates \\.locale into SwiftUI descendant views")
    func environmentModifierPropagatesLocaleToDescendants() throws {
        let recorder = LocaleRecorder()
        let registry = FyreElementRegistry.standard()
        registry.registerView("LocaleProbe") { node in
            let probeID = node.attributeValue(for: "id") ?? ""
            return LocaleProbeView { locale in
                recorder.values[probeID] = locale
            }
        }

        let vml = """
        <VStack style='environment(\\.locale, Locale(identifier: "fr"))'>
            <LocaleProbe id="fr-probe" />
            <VStack style='environment(\\.locale, "ja-JP")'>
                <LocaleProbe id="ja-probe" />
            </VStack>
        </VStack>
        """
        let root = try parseSingleRootElement(vml)
        let engine = FyreEngine(host: LocalVMLMockHost(), registry: registry)
        let renderer = ImageRenderer(
            content: NodeView(node: root)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 200, height: 200)
        )
        #expect(renderer.cgImage != nil)
        #expect(recorder.values["fr-probe"]?.identifier == "fr")
        #expect(recorder.values["ja-probe"]?.identifier == "ja-JP")
    }
}
