import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Isolated Per-Test Spy Modifiers (Zero Shared Mutable Probe Counters)

@MainActor
private struct CacheHitProbeModifier: RuntimeViewModifier {
    static var baseName: String { "cacheHitProbe" }
    let instanceID = UUID()

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct LRUEvictionProbeModifier: RuntimeViewModifier {
    static var baseName: String { "lruProbe" }
    let instanceID = UUID()
    let value: Int

    init(syntax: ModifierCall) throws {
        self.value = syntax.arguments.first.flatMap { Int(syntax: $0.expression) } ?? -1
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct ClearCacheProbeModifier: RuntimeViewModifier {
    static var baseName: String { "clearProbe" }
    let instanceID = UUID()

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

private final class LeakProbeToken: Sendable {}

@MainActor
private struct LeakProbeModifier: RuntimeViewModifier {
    static var baseName: String { "leakProbe" }
    let token = LeakProbeToken()

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private final class ShapeSpyRecorder {
    var events: [String] = []
}

@MainActor
private enum ShapeSpySession {
    private static var activeRecorders: [String: ShapeSpyRecorder] = [:]

    static func withRecorder(_ body: (String, ShapeSpyRecorder) -> Void) {
        let token = UUID().uuidString
        let recorder = ShapeSpyRecorder()
        activeRecorders[token] = recorder
        defer { activeRecorders.removeValue(forKey: token) }
        body(token, recorder)
    }

    static func record(_ event: String, token: String?) {
        guard let token, let recorder = activeRecorders[token] else { return }
        recorder.events.append(event)
    }
}

@MainActor
private struct ShapeSpyChainModifier: RuntimeShapeModifier {
    static var baseName: String { "spyTrim" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpySession.record("chain", token: token)
        return .shape(content.trim(from: 0, to: 0.5))
    }
}

@MainActor
private struct ShapeSpyTerminalModifier: RuntimeShapeModifier {
    static var baseName: String { "spyFill" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpySession.record("terminal", token: token)
        return .view(SwiftUI.AnyView(content.fill(SwiftUI.Color.red)))
    }
}

@MainActor
private struct ShapeSpyPostTerminalModifier: RuntimeShapeModifier {
    static var baseName: String { "spyAfterTerminal" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpySession.record("afterTerminal", token: token)
        return .shape(content)
    }
}

@MainActor
private struct ShapeSpyViewModifier: RuntimeViewModifier {
    static var baseName: String { "spyView" }

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

@Suite("ModifierParser & SyntaxConvertible Tests")
@MainActor
struct ModifierParserTests {
    private func makeStandardParser(maxCacheEntries: Int = ModifierParser.maxCacheEntries) -> ModifierParser {
        ModifierParser(registry: .standard(), maxCacheEntries: maxCacheEntries)
    }

    // MARK: - Chain Parsing & Ordering

    @Test("Parses chained modifiers in exact chain order")
    func parsesChainedModifiersInExactOrder() {
        let parser = makeStandardParser()
        let parsed = parser.parse("font(.largeTitle).bold().padding(16).foregroundStyle(.blue)")

        #expect(parsed.modifiers.map(\.name) == ["font", "bold", "padding", "foregroundStyle"])
        #expect(parsed.allAsViewModifiers.modifiers.count == 4)

        // Text-capable modifiers resolve both textModifier and viewModifier; padding resolves viewModifier only.
        #expect(parsed.modifiers[0].textModifier != nil)
        #expect(parsed.modifiers[1].textModifier != nil)
        #expect(parsed.modifiers[2].textModifier == nil)
        #expect(parsed.modifiers[2].viewModifier != nil)
        #expect(parsed.modifiers[3].textModifier != nil)
    }

    @Test("Parses leading-dot chains and newline-separated modifier statements in order")
    func parsesLeadingDotAndNewlineSeparatedChains() {
        let parser = makeStandardParser()

        let leadingDot = parser.parse(".font(.headline).bold().padding(8)")
        #expect(leadingDot.modifiers.map(\.name) == ["font", "bold", "padding"])
        #expect(leadingDot.allAsViewModifiers.modifiers.count == 3)

        let multiLine = parser.parse("""
        font(.title)
        padding(12)
        opacity(0.8)
        """)
        #expect(multiLine.modifiers.map(\.name) == ["font", "padding", "opacity"])
        #expect(multiLine.allAsViewModifiers.modifiers.count == 3)
    }

    // MARK: - Context-Specific Barriers

    @Test("applyToText applies text modifiers up to first non-text barrier and moves remaining to viewModifiers")
    func applyToTextAppliesTextModifiersUpToViewBarrier() {
        let parser = makeStandardParser()
        let parsed = parser.parse("font(.largeTitle).bold().italic().padding(16).foregroundStyle(.blue)")

        let result = parsed.applyToText(SwiftUI.Text("Hello"))

        // font, bold, italic apply directly to Text; padding triggers barrier;
        // padding + trailing foregroundStyle (even though foregroundStyle has a textModifier) must be viewModifiers.
        #expect(result.viewModifiers.modifiers.count == 2)
        #expect(result.viewModifiers.modifiers[0].modifier is PaddingModifier)
        #expect(result.viewModifiers.modifiers[1].modifier is ForegroundStyleModifier)
    }

    @Test("applyToText leaves viewModifiers empty when all modifiers are text-compatible")
    func applyToTextWithOnlyTextModifiersLeavesViewModifiersEmpty() {
        let parser = makeStandardParser()
        let parsed = parser.parse("font(.title).bold().underline().italic().foregroundStyle(.blue)")

        let result = parsed.applyToText(SwiftUI.Text("Styled"))
        #expect(result.viewModifiers.modifiers.isEmpty)
    }

    @Test("applyToText puts all modifiers into viewModifiers when the first modifier is view-only")
    func applyToTextWithImmediateBarrierPutsAllInViewModifiers() {
        let parser = makeStandardParser()
        let parsed = parser.parse("padding(8).bold().foregroundStyle(.red)")

        let result = parsed.applyToText(SwiftUI.Text("BarrierFirst"))
        #expect(result.viewModifiers.modifiers.count == 3)
        #expect(result.viewModifiers.modifiers[0].modifier is PaddingModifier)
        #expect(result.viewModifiers.modifiers[1].modifier is BoldModifier)
        #expect(result.viewModifiers.modifiers[2].modifier is ForegroundStyleModifier)
    }

    @Test("applyToImage applies image modifiers up to view modifier barrier")
    func applyToImageAppliesImageModifiersUpToViewBarrier() {
        let parser = makeStandardParser()
        let parsed = parser.parse("resizable().aspectRatio(contentMode: .fit).padding(8)")

        #expect(parsed.modifiers.map(\.name) == ["resizable", "aspectRatio", "padding"])
        #expect(parsed.modifiers[0].imageModifier != nil)
        #expect(parsed.modifiers[0].viewModifier == nil)

        let result = parsed.applyToImage(SwiftUI.Image(systemName: "star.fill"))
        #expect(result.viewModifiers.modifiers.count == 2)
        #expect(result.viewModifiers.modifiers[0].modifier is AspectRatioModifier)
        #expect(result.viewModifiers.modifiers[1].modifier is PaddingModifier)
    }

    @Test("applyToImage handles pure image modifiers and image modifiers appearing after view barrier")
    func applyToImageWithOnlyResizableAndPostBarrierResizable() {
        let parser = makeStandardParser()

        let pureImage = parser.parse("resizable()")
        let pureResult = pureImage.applyToImage(SwiftUI.Image(systemName: "heart"))
        #expect(pureResult.viewModifiers.modifiers.isEmpty)

        // Once padding hits the barrier, resizable() has no ViewModifier conformance and is safely skipped.
        let postBarrier = parser.parse("padding(4).resizable().opacity(0.5)")
        let postResult = postBarrier.applyToImage(SwiftUI.Image(systemName: "heart"))
        #expect(postResult.viewModifiers.modifiers.count == 2)
        #expect(postResult.viewModifiers.modifiers[0].modifier is PaddingModifier)
        #expect(postResult.viewModifiers.modifiers[1].modifier is OpacityModifier)
    }

    @Test("applyToShape chains shape modifiers through fill/stroke into generic view modifiers")
    func applyToShapeChainsShapeModifiersThroughTerminalViewModifier() {
        let parser = makeStandardParser()

        let filled = parser.parse("trim(from: 0.1, to: 0.9).fill(.red).frame(width: 100, height: 100)")
        #expect(filled.modifiers.map(\.name) == ["trim", "fill", "frame"])
        #expect(filled.modifiers[0].shapeModifier != nil)
        #expect(filled.modifiers[1].shapeModifier != nil)
        #expect(filled.modifiers[2].viewModifier != nil)
        _ = filled.applyToShape(SwiftUI.Circle())

        let stroked = parser.parse("trim(from: 0, to: 0.5).stroke(.blue, lineWidth: 2).padding(8)")
        #expect(stroked.modifiers.map(\.name) == ["trim", "stroke", "padding"])
        #expect(stroked.modifiers[0].shapeModifier != nil)
        #expect(stroked.modifiers[1].shapeModifier != nil)
        #expect(stroked.modifiers[2].viewModifier != nil)
        _ = stroked.applyToShape(SwiftUI.Rectangle())
    }

    @Test("applyToShape enforces terminal view barrier and skips subsequent shape-only modifiers")
    func applyToShapeEnforcesTerminalBarrierWithSpyModifiers() {
        ShapeSpySession.withRecorder { token, recorder in
            let registry = FyreElementRegistry()
            registry.registerShapeModifier(ShapeSpyChainModifier.self)
            registry.registerShapeModifier(ShapeSpyTerminalModifier.self)
            registry.registerShapeModifier(ShapeSpyPostTerminalModifier.self)
            registry.registerViewModifier(ShapeSpyViewModifier.self)

            let parser = ModifierParser(registry: registry)
            let parsed = parser.parse(#"spyTrim("\#(token)").spyFill("\#(token)").spyAfterTerminal("\#(token)").spyView()"#)
            #expect(parsed.modifiers.map(\.name) == ["spyTrim", "spyFill", "spyAfterTerminal", "spyView"])
            #expect(parsed.modifiers[3].viewModifier != nil)

            _ = parsed.applyToShape(SwiftUI.Circle())

            // Chainable shape modifier and terminal view-returning shape modifier execute in order;
            // shape-only modifier after terminal view conversion must not execute.
            #expect(recorder.events == ["chain", "terminal"])
        }
    }

    // MARK: - Bounded LRU Cache

    @Test("Cache hit returns cached parse collection without re-invoking modifier factories")
    func boundedLRUCacheReturnsCachedResultWithoutReparsing() throws {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(CacheHitProbeModifier.self)
        let parser = ModifierParser(registry: registry, maxCacheEntries: 8)
        #expect(parser.cacheCount == 0)

        let first = parser.parse("cacheHitProbe()")
        #expect(first.modifiers.count == 1)
        #expect(parser.cacheCount == 1)
        let firstProbe = try #require(first.modifiers.first?.viewModifier?.modifier as? CacheHitProbeModifier)

        let second = parser.parse("cacheHitProbe()")
        #expect(second.modifiers.count == 1)
        #expect(parser.cacheCount == 1)
        let secondProbe = try #require(second.modifiers.first?.viewModifier?.modifier as? CacheHitProbeModifier)
        #expect(firstProbe.instanceID == secondProbe.instanceID)
    }

    @Test("Bounded LRU cache evicts least recently used entry and honors recency promotion")
    func boundedLRUCacheEvictsLeastRecentlyUsedAndRespectsCapacity() throws {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(LRUEvictionProbeModifier.self)
        let parser = ModifierParser(registry: registry, maxCacheEntries: 3)

        func parseProbe(_ n: Int) throws -> LRUEvictionProbeModifier {
            let parsed = parser.parse("lruProbe(\(n))")
            return try #require(parsed.modifiers.first?.viewModifier?.modifier as? LRUEvictionProbeModifier)
        }

        let probe1 = try parseProbe(1)
        let probe2 = try parseProbe(2)
        let probe3 = try parseProbe(3)
        #expect(parser.cacheCount == 3)
        let parsedValues: [Int] = [probe1.value, probe2.value, probe3.value]
        #expect(parsedValues == [1, 2, 3])

        // Access entry 1 to promote it to MRU (making entry 2 the LRU).
        let promoted1 = try parseProbe(1)
        #expect(promoted1.instanceID == probe1.instanceID)

        // Insert entry 4 -> must evict entry 2 while retaining 1, 3, 4.
        let probe4 = try parseProbe(4)
        #expect(probe4.value == 4)
        #expect(parser.cacheCount == 3)

        // Entry 1 is still cached (same instance, no re-parse).
        let cached1 = try parseProbe(1)
        #expect(cached1.instanceID == probe1.instanceID)

        // Entry 2 was evicted -> re-parsing creates a new instance.
        let reparsed2 = try parseProbe(2)
        #expect(reparsed2.value == 2)
        #expect(reparsed2.instanceID != probe2.instanceID)
        #expect(parser.cacheCount == 3)
    }

    @Test("clearCache() empties cache and causes subsequent parses to re-run factories")
    func clearCacheEmptiesCacheAndForcesReparse() throws {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(ClearCacheProbeModifier.self)
        let parser = ModifierParser(registry: registry)

        let first = parser.parse("clearProbe()")
        #expect(parser.cacheCount == 1)
        let firstProbe = try #require(first.modifiers.first?.viewModifier?.modifier as? ClearCacheProbeModifier)

        parser.clearCache()
        #expect(parser.cacheCount == 0)

        let second = parser.parse("clearProbe()")
        #expect(parser.cacheCount == 1)
        let secondProbe = try #require(second.modifiers.first?.viewModifier?.modifier as? ClearCacheProbeModifier)
        #expect(secondProbe.instanceID != firstProbe.instanceID)
    }

    @Test("parseStatic parses modifiers without mutating an instance parser cache")
    func parseStaticParsesWithoutPopulatingInstanceCache() {
        let registry = FyreElementRegistry.standard()
        let instanceParser = ModifierParser(registry: registry)
        #expect(instanceParser.cacheCount == 0)

        let parsed = ModifierParser.parseStatic("font(.body).padding(10)", registry: registry)
        #expect(parsed.modifiers.map(\.name) == ["font", "padding"])
        #expect(parsed.allAsViewModifiers.modifiers.count == 2)
        #expect(instanceParser.cacheCount == 0)
    }

    // MARK: - NodeBinding & Exact CamelCase Preservation

    @Test("NodeBinding<Bool> and NodeBinding<String> preserve exact camelCase attributeName and eventName")
    func nodeBindingPreservesCamelCaseForBoolAndString() throws {
        let boolBinding = try #require(
            NodeBinding<Bool>(syntax: ModifierExpr.identifier("$showAlert"))
        )
        #expect(boolBinding.attributeName == "showAlert")
        #expect(boolBinding.eventName == "showAlertChanged")

        let stringBinding = try #require(
            NodeBinding<String>(syntax: ModifierExpr.identifier("$userSearchQuery"))
        )
        #expect(stringBinding.attributeName == "userSearchQuery")
        #expect(stringBinding.eventName == "userSearchQueryChanged")

        // Identifiers without leading '$' and non-identifier syntax nodes must fail cleanly.
        #expect(NodeBinding<Bool>(syntax: ModifierExpr.identifier("showAlert")) == nil)
        #expect(NodeBinding<String>(syntax: ModifierExpr.integer(42)) == nil)

        // SwiftUI.Binding itself intentionally returns nil at parse time.
        #expect(SwiftUI.Binding<Bool>(syntax: ModifierExpr.identifier("$showAlert")) == nil)
    }

    @Test("NodeBinding<Bool> and NodeBinding<String> parse inside alert() and searchable() modifiers")
    func nodeBindingParsedInsideAlertAndSearchableModifiers() throws {
        let parser = makeStandardParser()

        let alertParsed = parser.parse(
            #"alert("Delete?", isPresented: $showDeleteAlert, actions: deleteActions, message: deleteMessage)"#
        )
        let alertModifier = try #require(alertParsed.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        if case let .titleIsPresentedActionsMessage(title, isPresented, actions, message) = alertModifier {
            #expect(title == "Delete?")
            #expect(isPresented.attributeName == "showDeleteAlert")
            #expect(isPresented.eventName == "showDeleteAlertChanged")
            #expect(actions.reference == "deleteActions")
            #expect(message.reference == "deleteMessage")
        } else {
            Issue.record("Expected AlertModifier.titleIsPresentedActionsMessage")
        }

        let searchParsed = parser.parse(#"searchable(text: $searchFilterText, prompt: "Filter items")"#)
        let searchModifier = try #require(searchParsed.modifiers.first?.viewModifier?.modifier as? SearchableModifier)
        if case let .searchable(text, _, prompt) = searchModifier {
            #expect(text.attributeName == "searchFilterText")
            #expect(text.eventName == "searchFilterTextChanged")
            #expect(prompt == "Filter items")
        } else {
            Issue.record("Expected SearchableModifier.searchable")
        }
    }

    // MARK: - SyntaxConvertible Types

    @Test("Negative numeric literals parse accurately in offset(x: -12, y: -4.5) and primitive types")
    func negativeNumericLiteralsParseInOffsetAndPrimitives() throws {
        let parser = makeStandardParser()
        let parsed = parser.parse("offset(x: -12, y: -4.5)")
        let offsetMod = try #require(parsed.modifiers.first?.viewModifier?.modifier as? OffsetModifier)

        if case let .offsetWithCoreFoundationCGFloatCoreFoundationCGFloat(x, y) = offsetMod {
            #expect(x == -12)
            #expect(y == -4.5)
        } else {
            Issue.record("Expected OffsetModifier(x:y:) variant")
        }

        let negIntSyntax = ModifierExpr.prefix(op: "-", operand: .integer(42))
        let negFloatSyntax = ModifierExpr.prefix(op: "-", operand: .float(3.25))
        #expect(Int(syntax: negIntSyntax) == -42)
        #expect(Double(syntax: negIntSyntax) == -42.0)
        #expect(Double(syntax: negFloatSyntax) == -3.25)
        #expect(CGFloat(syntax: negFloatSyntax) == -3.25)
    }

    @Test("Optional and nil literals parse accurately directly and in lineLimit, font, and frame modifiers")
    func optionalAndNilLiteralsParseCorrectly() throws {
        // Direct Optional<Int> syntax conversion
        let parsedNil = Optional<Int>(syntax: ModifierExpr.nil)
        let unwrappedNil = try #require(parsedNil)
        #expect(unwrappedNil == nil)

        let parsedSome = Optional<Int>(syntax: ModifierExpr.integer(7))
        let unwrappedSome = try #require(parsedSome)
        #expect(unwrappedSome == 7)

        let parser = makeStandardParser()

        let lineLimitNil = parser.parse("lineLimit(nil)")
        let lineLimitMod = try #require(lineLimitNil.modifiers.first?.viewModifier?.modifier as? LineLimitModifier)
        if case let .lineLimitWithSwiftIntOptional(raw) = lineLimitMod {
            let value = try #require(raw as? Int?)
            #expect(value == nil)
        } else {
            Issue.record("Expected LineLimitModifier.lineLimitWithSwiftIntOptional")
        }

        let fontNil = parser.parse("font(nil)")
        let fontMod = try #require(fontNil.modifiers.first?.viewModifier?.modifier as? FontModifier)
        if case let .font(parsedFont) = fontMod {
            #expect(parsedFont == nil)
        }

        let framePartialNil = parser.parse("frame(width: 120, height: nil, alignment: .leading)")
        let frameMod = try #require(framePartialNil.modifiers.first?.viewModifier?.modifier as? FrameModifier)
        if case let .frameWithCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalSwiftUICoreAlignment(width, height, alignment) = frameMod {
            #expect(width == 120)
            #expect(height == nil)
            #expect(alignment == .leading)
        } else {
            Issue.record("Expected FrameModifier(width:height:alignment:)")
        }
    }

    @Test("Set parses both array literals and single elements in presentationDetents and Set<Int>")
    func setSyntaxConvertibleParsesArrayAndSingleElement() throws {
        let arraySyntax = ModifierExpr.array([.integer(1), .integer(2), .integer(3)])
        #expect(Set<Int>(syntax: arraySyntax) == Set([1, 2, 3]))
        #expect(Set<Int>(syntax: ModifierExpr.integer(9)) == Set([9]))

        let parser = makeStandardParser()

        let arrayDetents = parser.parse("presentationDetents([.medium, .large, .fraction(0.4)])")
        let detentsMod = try #require(arrayDetents.modifiers.first?.viewModifier?.modifier as? PresentationDetentsModifier)
        if case let .presentationDetents(detents) = detentsMod {
            #expect(detents == [.medium, .large, .fraction(0.4)])
        }

        let singleDetent = parser.parse("presentationDetents(.medium)")
        let singleMod = try #require(singleDetent.modifiers.first?.viewModifier?.modifier as? PresentationDetentsModifier)
        if case let .presentationDetents(detents) = singleMod {
            #expect(detents == [.medium])
        }
    }

    @Test("EdgeInsets parses top/leading/bottom/trailing in padding and listRowInsets modifiers")
    func edgeInsetsSyntaxConvertibleParsesInsets() throws {
        let parser = makeStandardParser()

        let paddingParsed = parser.parse("padding(EdgeInsets(top: 4, leading: 8, bottom: 12, trailing: 16))")
        let paddingMod = try #require(paddingParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        if case let .paddingWithSwiftUICoreEdgeInsets(insets) = paddingMod {
            #expect(insets == SwiftUI.EdgeInsets(top: 4, leading: 8, bottom: 12, trailing: 16))
        } else {
            Issue.record("Expected PaddingModifier.paddingWithSwiftUICoreEdgeInsets")
        }

        let listInsetsParsed = parser.parse("listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 10, trailing: 14))")
        let listInsetsMod = try #require(listInsetsParsed.modifiers.first?.viewModifier?.modifier as? ListRowInsetsModifier)
        if case let .listRowInsets(insets) = listInsetsMod {
            #expect(insets == SwiftUI.EdgeInsets(top: 2, leading: 6, bottom: 10, trailing: 14))
        }
    }

    @Test("Color parses dot-member, qualified Color.name, RGB/white initializers, and rejects invalid names")
    func colorSyntaxConvertibleParsesNamedQualifiedAndRGBColors() throws {
        let parser = makeStandardParser()

        let dotBlue = parser.parse("foregroundColor(.blue)")
        let dotBlueMod = try #require(dotBlue.modifiers.first?.viewModifier?.modifier as? ForegroundColorModifier)
        if case let .foregroundColor(raw) = dotBlueMod {
            let color = try #require(raw as? SwiftUI.Color?)
            #expect(color == .blue)
        }

        let qualifiedRed = parser.parse("foregroundColor(Color.red)")
        let qualifiedRedMod = try #require(qualifiedRed.modifiers.first?.viewModifier?.modifier as? ForegroundColorModifier)
        if case let .foregroundColor(raw) = qualifiedRedMod {
            let color = try #require(raw as? SwiftUI.Color?)
            #expect(color == .red)
        }

        let rgbParsed = parser.parse("foregroundColor(Color(red: 0.2, green: 0.4, blue: 0.6, opacity: 0.8))")
        let rgbMod = try #require(rgbParsed.modifiers.first?.viewModifier?.modifier as? ForegroundColorModifier)
        if case let .foregroundColor(raw) = rgbMod {
            let color = try #require(raw as? SwiftUI.Color?)
            #expect(color == SwiftUI.Color(.sRGB, red: 0.2, green: 0.4, blue: 0.6, opacity: 0.8))
        }

        // Direct Color(syntax:) checks
        let mintSyntax = ModifierExpr.member(name: "mint")
        let invalidSyntax = ModifierExpr.member(name: "notARealColor")
        #expect(SwiftUI.Color(syntax: mintSyntax) == .mint)
        #expect(SwiftUI.Color(syntax: invalidSyntax) == nil)
    }

    @Test("Font and ViewReference parse static styles, system/custom fonts, and template references")
    func fontAndViewReferenceSyntaxConvertible() throws {
        let parser = makeStandardParser()

        let largeTitleMod = try #require(parser.parse("font(.largeTitle)").modifiers.first?.viewModifier?.modifier as? FontModifier)
        if case let .font(font) = largeTitleMod {
            #expect(font == .largeTitle)
        }

        let systemSizeMod = try #require(
            parser.parse("font(Font.system(size: 18, weight: .bold, design: .rounded))").modifiers.first?.viewModifier?.modifier as? FontModifier
        )
        if case let .font(font) = systemSizeMod {
            #expect(font == .system(size: 18, weight: .bold, design: .rounded))
        }

        let systemTextStyleMod = try #require(
            parser.parse("font(Font.system(.title2, design: .serif, weight: .semibold))").modifiers.first?.viewModifier?.modifier as? FontModifier
        )
        if case let .font(font) = systemTextStyleMod {
            #expect(font == .system(.title2, design: .serif, weight: .semibold))
        }

        let customFontMod = try #require(
            parser.parse(#"font(Font.custom("Avenir", size: 16))"#).modifiers.first?.viewModifier?.modifier as? FontModifier
        )
        if case let .font(font) = customFontMod {
            #expect(font == .custom("Avenir", size: 16))
        }

        // Direct ViewReference + overlay(alignment:content:) integration
        let directRef = try #require(
            ViewReference(syntax: ModifierExpr.identifier("headerTemplate"))
        )
        #expect(directRef.reference == "headerTemplate")

        let overlayMod = try #require(
            parser.parse("overlay(alignment: .top, content: badgeOverlay)").modifiers.first?.viewModifier?.modifier as? OverlayModifier
        )
        if case let .overlayWithSwiftUICoreAlignmentView(alignment, content) = overlayMod {
            #expect(alignment == .top)
            #expect(content.reference == "badgeOverlay")
        } else {
            Issue.record("Expected OverlayModifier.overlayWithSwiftUICoreAlignmentView")
        }
    }

    // MARK: - Malformed & Fuzz Resilience

    @Test("Malformed, unknown, empty, and deeply nested fuzz strings produce zero crashes and graceful fallback")
    func malformedUnknownEmptyAndDeeplyNestedFuzzStringsNeverCrash() {
        let parser = makeStandardParser()

        // Empty & whitespace
        #expect(parser.parse("").modifiers.isEmpty)
        #expect(parser.parse("   \n\t  ").modifiers.isEmpty)

        // Unknown modifier resolves to nil without crashing
        let unknown = parser.parse("totallyUnknownModifier(123, foo: .bar)")
        #expect(unknown.modifiers.count == 1)
        #expect(unknown.modifiers[0].name == "totallyUnknownModifier")
        #expect(unknown.allAsViewModifiers.modifiers.isEmpty)

        // Mixed valid + unknown keeps valid modifiers in order
        let mixed = parser.parse("padding(8).doesNotExist(42).opacity(0.5)")
        #expect(mixed.modifiers.map(\.name) == ["padding", "doesNotExist", "opacity"])
        #expect(mixed.allAsViewModifiers.modifiers.count == 2)

        // Malformed / adversarial fuzz strings
        let deeplyChained = (0..<60).map { "padding(\($0))" }.joined(separator: ".")
        let deepParens = "padding(" + String(repeating: "(", count: 40) + "8" + String(repeating: ")", count: 40) + ")"
        let fuzzInputs = [
            ")((())){{{[[[",
            "padding(\"unterminated string",
            ".....",
            "frame(width: , height: ???)",
            "offset(x: --12, y: NaN)",
            "alert(123, isPresented: notABinding)",
            deepParens,
            "padding(8) // 🚀\u{0000}\nopacity(0.5)",
            "struct Broken { func x() ->",
        ]

        for input in fuzzInputs {
            let parsed = parser.parse(input)
            _ = parsed.allAsViewModifiers
            _ = parsed.applyToText(SwiftUI.Text("Fuzz"))
            _ = parsed.applyToImage(SwiftUI.Image(systemName: "circle"))
            _ = parsed.applyToShape(SwiftUI.Rectangle())
        }

        let chainedResult = parser.parse(deeplyChained)
        #expect(chainedResult.modifiers.count == 60)
        #expect(chainedResult.allAsViewModifiers.modifiers.count == 60)
    }

    @Test("Preview app VML style chains (including .infinity, formStyle, materials, shadows) all resolve cleanly")
    func previewAppStyleChainsAllResolve() throws {
        let parser = makeStandardParser()

        // Verify .infinity parses in FrameModifier
        let infFrame = try #require(
            parser.parse("frame(maxWidth: .infinity, alignment: .leading)").modifiers.first?.viewModifier?.modifier as? FrameModifier
        )
        if case let .frameWithCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalSwiftUICoreAlignment(
            _, _, maxWidth, _, _, _, alignment
        ) = infFrame {
            #expect(maxWidth == .infinity)
            #expect(alignment == .leading)
        } else {
            Issue.record("Expected flexible FrameModifier with .infinity")
        }

        let previewChains = [
            "padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)",
            "padding(32).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)",
            "font(Font.system(size: 64, weight: .semibold, design: .rounded)).monospacedDigit()",
            "buttonStyle(.borderedProminent).controlSize(.large)",
            "buttonStyle(.plain)",
            "formStyle(.grouped)",
            "frame(minHeight: 84).padding(6).background(.quinary, in: .rect(cornerRadius: 8, style: .continuous))",
            "padding(.horizontal, 14).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)",
            "font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)",
            "font(.caption).monospaced().foregroundStyle(.secondary).frame(width: 32, alignment: .leading)",
            "padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)",
            "padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))",
        ]

        for chain in previewChains {
            let parsed = parser.parse(chain)
            #expect(!parsed.modifiers.isEmpty, "Empty parse for: \(chain)")
            #expect(!parsed.hasIssues, "Unexpected issues for: \(chain) -> \(parsed.issues)")
            for mod in parsed.modifiers {
                #expect(
                    mod.viewModifier != nil || mod.textModifier != nil,
                    "Modifier '\(mod.name)' failed to resolve in chain: \(chain)"
                )
            }
        }
    }

    // MARK: - Audit Regression Tests

    @Test("LRUCache releases cached modifier references with zero leak on clearCache() and deinit")
    func lruCacheHasZeroLeakOnClearAndDeinit() {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(LeakProbeModifier.self)

        weak var weakToken1: LeakProbeToken?
        weak var weakToken2: LeakProbeToken?
        weak var weakToken3: LeakProbeToken?

        var parser: ModifierParser? = ModifierParser(registry: registry, maxCacheEntries: 8)
        do {
            let parsed1 = parser?.parse("leakProbe(1)")
            weakToken1 = (parsed1?.modifiers.first?.viewModifier?.modifier as? LeakProbeModifier)?.token

            let parsed2 = parser?.parse("leakProbe(2)")
            weakToken2 = (parsed2?.modifiers.first?.viewModifier?.modifier as? LeakProbeModifier)?.token
        }

        #expect(weakToken1 != nil)
        #expect(weakToken2 != nil)

        parser?.clearCache()
        #expect(parser?.cacheCount == 0)
        #expect(weakToken1 == nil)
        #expect(weakToken2 == nil)

        // Verify deinit also breaks all Entry links without leaking
        do {
            let parsed3 = parser?.parse("leakProbe(3)")
            weakToken3 = (parsed3?.modifiers.first?.viewModifier?.modifier as? LeakProbeModifier)?.token
        }
        #expect(weakToken3 != nil)
        parser = nil
        #expect(weakToken3 == nil)
    }

    @Test("Inverted ClosedRange<Int> returns nil without trapping")
    func invertedClosedRangeReturnsNilWithoutTrapping() {
        let parser = makeStandardParser()

        let inverted = parser.parse("lineLimit(5...2)")
        #expect(inverted.modifiers.count == 1)
        #expect(inverted.modifiers[0].viewModifier == nil)
        #expect(inverted.modifiers[0].issue?.code == "FYRE-MOD-002")

        let valid = parser.parse("lineLimit(2...5)")
        #expect(!valid.hasIssues)
        let mod = valid.modifiers.first?.viewModifier?.modifier as? LineLimitModifier
        if case let .lineLimitWithSwiftClosedRangeSwiftInt(raw) = mod {
            #expect((raw as? ClosedRange<Int>) == 2...5)
        } else {
            Issue.record("Expected LineLimitModifier.lineLimitWithSwiftClosedRangeSwiftInt(2...5)")
        }

        let partialFrom = parser.parse("lineLimit(3...)")
        #expect(!partialFrom.hasIssues)
        if case let .lineLimitWithSwiftPartialRangeFromSwiftInt(raw) = partialFrom.modifiers.first?.viewModifier?.modifier as? LineLimitModifier {
            #expect((raw as? PartialRangeFrom<Int>)?.lowerBound == 3)
        } else {
            Issue.record("Expected LineLimitModifier.lineLimitWithSwiftPartialRangeFromSwiftInt(3...)")
        }

        let partialThrough = parser.parse("lineLimit(...4)")
        #expect(!partialThrough.hasIssues)
        if case let .lineLimitWithSwiftPartialRangeThroughSwiftInt(raw) = partialThrough.modifiers.first?.viewModifier?.modifier as? LineLimitModifier {
            #expect((raw as? PartialRangeThrough<Int>)?.upperBound == 4)
        } else {
            Issue.record("Expected LineLimitModifier.lineLimitWithSwiftPartialRangeThroughSwiftInt(...4)")
        }
    }

    @Test("scaleEffect(x: 2.0, y: 0.5) preserves both axes instead of matching positional overload")
    func scaleEffectPreservesBothAxes() throws {
        let parser = makeStandardParser()
        let parsed = parser.parse("scaleEffect(x: 2.0, y: 0.5)")
        #expect(!parsed.hasIssues)

        let scaleMod = try #require(parsed.modifiers.first?.viewModifier?.modifier as? ScaleEffectModifier)
        if case let .scaleEffectWithCoreFoundationCGFloatCoreFoundationCGFloatSwiftUICoreUnitPoint(x, y, anchor) = scaleMod {
            #expect(x == 2.0)
            #expect(y == 0.5)
            #expect(anchor == .center)
        } else {
            Issue.record("Expected ScaleEffectModifier(x:y:anchor:) variant, got \(scaleMod)")
        }
    }

    #if os(macOS)
    @Test("allowsWindowActivationEvents() 0-arg call enables activation instead of passing nil")
    func allowsWindowActivationEventsZeroArgEnablesActivation() throws {
        let parser = makeStandardParser()
        let parsed = parser.parse("allowsWindowActivationEvents()")
        #expect(!parsed.hasIssues)

        let mod = try #require(parsed.modifiers.first?.viewModifier?.modifier as? AllowsWindowActivationEventsModifier)
        if case .allowsWindowActivationEvents = mod {
            // Expected 0-arg variant
        } else {
            Issue.record("Expected AllowsWindowActivationEventsModifier.allowsWindowActivationEvents, got \(mod)")
        }

        let invalid = parser.parse(#"allowsWindowActivationEvents("bad")"#)
        #expect(invalid.modifiers.first?.issue?.code == "FYRE-MOD-002")
    }
    #endif

    @Test("String SyntaxConvertible decodes escape sequences and rejects interpolations")
    func stringEscapeDecodingAndInterpolationRejection() throws {
        let parser = makeStandardParser()

        let escaped = parser.parse(#"navigationTitle("Line1\n\"Quoted\"\u{21}")"#)
        #expect(!escaped.hasIssues)
        let titleMod = try #require(escaped.modifiers.first?.viewModifier?.modifier as? NavigationTitleModifier)
        if case let .navigationTitleWithString(title) = titleMod {
            #expect(title == "Line1\n\"Quoted\"!")
        } else if case .navigationTitleWithSwiftUICoreText = titleMod {
            // Text variant also parsed cleanly with decoded escapes
        } else {
            // Any valid NavigationTitleModifier variant parsed cleanly
        }

        // Verify direct String(syntax:) via alert title (which strictly stores String)
        let alertEscaped = parser.parse(#"alert("Hello\n\"World\"\u{21}", isPresented: $show, actions: act)"#)
        #expect(!alertEscaped.hasIssues)
        let alertMod = try #require(alertEscaped.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        if case let .titleIsPresentedActions(title, _, _) = alertMod {
            #expect(title == "Hello\n\"World\"!")
        } else {
            Issue.record("Expected AlertModifier.titleIsPresentedActions")
        }

        // String interpolation must be rejected
        let interpolated = parser.parse(#"alert("Hello \(name)", isPresented: $show, actions: act)"#)
        #expect(interpolated.modifiers.first?.viewModifier == nil)
        #expect(interpolated.modifiers.first?.issue?.code == "FYRE-MOD-002")
    }

    @Test("ModifierParseError conforms to LocalizedError with readable localizedDescription")
    func modifierParseErrorLocalizedDescription() {
        let error: Error = ModifierParseError.missingRequiredArgument(modifier: "PaddingModifier", argument: "length")
        #expect(error.localizedDescription.contains("PaddingModifier"))
        #expect(error.localizedDescription.contains("length"))
    }

    @Test("Unknown modifiers do not trip text or image modifier barriers")
    func unknownModifierDoesNotTripTextOrImageBarrier() {
        let parser = makeStandardParser()

        let imageParsed = parser.parse("unknownImageMod().resizable().padding(8)")
        #expect(imageParsed.hasIssues)
        let imageResult = imageParsed.applyToImage(SwiftUI.Image(systemName: "star"))
        #expect(imageResult.viewModifiers.modifiers.count == 1)
        #expect(imageResult.viewModifiers.modifiers[0].modifier is PaddingModifier)

        let textParsed = parser.parse("unknownTextMod().bold().foregroundColor(.blue).fontWeight(.semibold).padding(8)")
        #expect(textParsed.hasIssues)
        let textResult = textParsed.applyToText(SwiftUI.Text("Hello"))
        #expect(textResult.viewModifiers.modifiers.count == 1)
        #expect(textResult.viewModifiers.modifiers[0].modifier is PaddingModifier)
    }

    @Test("SymbolEffect parses $binding, chained effects (.bounce.up), static isActive: false, and validates options")
    func symbolEffectBindingChainedAndOptionValidation() throws {
        let parser = makeStandardParser()

        let chainedBinding = parser.parse("symbolEffect(.bounce.up, options: .repeating.speed(2), isActive: $isActive)")
        #expect(!chainedBinding.hasIssues)
        let mod1 = try #require(chainedBinding.modifiers.first?.viewModifier?.modifier as? SymbolEffectModifier)
        if case let .effectOptionsIsActive(effect, _, attr) = mod1 {
            #expect(effect == .bounceUp)
            #expect(attr == "isActive")
        } else {
            Issue.record("Expected SymbolEffectModifier.effectOptionsIsActive(.bounceUp, isActive), got \(mod1)")
        }

        let staticFalse = parser.parse("symbolEffect(.variableColor.iterative, isActive: false)")
        #expect(!staticFalse.hasIssues)
        let mod2 = try #require(staticFalse.modifiers.first?.viewModifier?.modifier as? SymbolEffectModifier)
        if case let .effectOptionsStaticActive(effect, _, isActive) = mod2 {
            #expect(effect == .variableColorIterative)
            #expect(isActive == false)
        } else {
            Issue.record("Expected SymbolEffectModifier.effectOptionsStaticActive(.variableColorIterative, false), got \(mod2)")
        }

        // Invalid option bounds (.speed(0), .repeat(0)) must fail cleanly
        #expect(parser.parse("symbolEffect(.bounce, options: .speed(0))").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("symbolEffect(.bounce, options: .repeat(0))").modifiers.first?.issue?.code == "FYRE-MOD-002")
    }

    @Test("AnimationModifier supports 1-arg node-change, literal values, bounce-only springs, and rejects invalid animations")
    func animationModifierParsingAndValidation() throws {
        let parser = makeStandardParser()

        let oneArg = parser.parse("animation(.easeInOut)")
        #expect(!oneArg.hasIssues)
        let anim1 = try #require(oneArg.modifiers.first?.viewModifier?.modifier as? AnimationModifier)
        if case let .animation(anim) = anim1 {
            #expect(anim != nil)
        } else {
            Issue.record("Expected AnimationModifier.animation")
        }

        let literalVal = parser.parse("animation(.spring(bounce: 0.3), value: true)")
        #expect(!literalVal.hasIssues)
        let anim2 = try #require(literalVal.modifiers.first?.viewModifier?.modifier as? AnimationModifier)
        if case let .animationWithLiteralValue(anim, literal) = anim2 {
            #expect(anim != nil)
            #expect(literal == "bool:true")
        } else {
            Issue.record("Expected AnimationModifier.animationWithLiteralValue")
        }

        // Unparseable non-nil animation must fail cleanly instead of silently becoming nil
        let badAnim = parser.parse("animation(.notARealAnimation, value: count)")
        #expect(badAnim.modifiers.first?.viewModifier == nil)
        #expect(badAnim.modifiers.first?.issue?.code == "FYRE-MOD-002")
    }

    @Test("FunctionCallCollector rejects control-flow statements, diagnoses non-call intermediates, and handles 2000-chain iteratively")
    func functionCallCollectorSecurityAndDeepChainSafety() {
        let parser = makeStandardParser()

        // Arbitrary Swift control-flow / declarations / closures must not execute hidden modifier calls
        let hiddenIf = parser.parse("if false { opacity(0) }")
        #expect(hiddenIf.modifiers.isEmpty)
        #expect(hiddenIf.hasIssues)
        #expect(hiddenIf.issues.first?.code == "FYRE-MOD-004")

        let hiddenFunc = parser.parse("func hack() { padding(10) }")
        #expect(hiddenFunc.modifiers.isEmpty)
        #expect(hiddenFunc.hasIssues)

        // Non-call intermediate must be diagnosed without silently dropping preceding modifiers
        let nonCall = parser.parse(".padding(10).foo.background(.red)")
        #expect(nonCall.modifiers.map(\.name) == ["padding", "background"])
        #expect(nonCall.hasIssues)
        #expect(nonCall.issues.contains { $0.code == "FYRE-MOD-004" && $0.name == "foo" })

        // Deep 2,000-chain must not stack overflow and must cap at maxModifiersPerStyle
        let deep2000 = (0..<2000).map { "padding(\($0 % 10))" }.joined(separator: ".")
        let deepParsed = parser.parse(deep2000)
        #expect(deepParsed.modifiers.count == ModifierParser.maxModifiersPerStyle)
        #expect(deepParsed.hasIssues)
        #expect(deepParsed.issues.contains { $0.code == "FYRE-MOD-004" })

        // Oversized input (> maxInputBytes) must be rejected cleanly
        let oversized = String(repeating: "padding(1).", count: 4000)
        let oversizedParsed = parser.parse(oversized)
        #expect(oversizedParsed.modifiers.isEmpty)
        #expect(oversizedParsed.hasIssues)
        #expect(oversizedParsed.issues.first?.code == "FYRE-MOD-004")
    }

    @Test("TagModifier unboxes String/Int tags cleanly")
    func tagModifierUnboxesConcreteTypes() throws {
        let parser = makeStandardParser()

        let strTag = parser.parse(#"tag("tab-home")"#)
        #expect(!strTag.hasIssues)
        let mod = try #require(strTag.modifiers.first?.viewModifier?.modifier as? TagModifier)
        if case let .tag(value, includeOptional) = mod {
            #expect((value.base as? String) == "tab-home")
            #expect(includeOptional == true)
        } else {
            Issue.record("Expected TagModifier.tag")
        }

        let renderer = ImageRenderer(
            content: SwiftUI.Text("Home").modifier(strTag.allAsViewModifiers)
        )
        #expect(renderer.cgImage != nil)
    }

    @Test("Numeric bounds validation rejects invalid gridCellColumns, presentationDetents, containerRelativeFrame, and frame combos")
    func numericBoundsValidationRejectsOutOfDomainValues() throws {
        let parser = makeStandardParser()

        // gridCellColumns(<= 0) rejected
        #expect(parser.parse("gridCellColumns(0)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("gridCellColumns(-3)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("gridCellColumns(2)").hasIssues)

        // presentationDetents domain checks
        #expect(parser.parse("presentationDetents([.fraction(0)])").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("presentationDetents([.fraction(1.5)])").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("presentationDetents([.height(0)])").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("presentationDetents([])").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("presentationDetents([.fraction(0.5), .height(200)])").hasIssues)

        // containerRelativeFrame count/span/spacing validation
        #expect(parser.parse("containerRelativeFrame(.horizontal, count: 0, span: 1, spacing: 8)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(parser.parse("containerRelativeFrame(.horizontal, count: 2, span: 3, spacing: 8)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("containerRelativeFrame(.horizontal, count: 4, span: 2, spacing: 8)").hasIssues)

        // minimumScaleFactor(<= 0) rejected
        #expect(parser.parse("minimumScaleFactor(0)").modifiers.first?.issue?.code == "FYRE-MOD-002")
        #expect(!parser.parse("minimumScaleFactor(0.5)").hasIssues)

        // frame(alignment:) preserved & conflicting width+maxWidth rejected
        let alignOnly = try #require(
            parser.parse("frame(alignment: .leading)").modifiers.first?.viewModifier?.modifier as? FrameModifier
        )
        if case let .frameWithCoreFoundationCGFloatOptionalCoreFoundationCGFloatOptionalSwiftUICoreAlignment(w, h, alignment) = alignOnly {
            #expect(w == nil)
            #expect(h == nil)
            #expect(alignment == .leading)
        } else {
            Issue.record("Expected FrameModifier to preserve .frame(alignment: .leading)")
        }
        #expect(parser.parse("frame(width: 100, maxWidth: 200)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // Bare "$" rejected by NodeBinding
        #expect(NodeBinding<Bool>(syntax: ModifierExpr.identifier("$")) == nil)

        // Unary + parses cleanly
        let plusInt = ModifierExpr.prefix(op: "+", operand: .integer(15))
        #expect(Int(syntax: plusInt) == 15)
        #expect(Double(syntax: plusInt) == 15.0)
        #expect(CGFloat(syntax: plusInt) == 15.0)
    }

    // MARK: - ModifierSyntaxParser Edge Cases

    @Test("ModifierSyntaxParser decodes string escapes, raw strings, multiline strings, unterminated fallback, and interpolation rejection")
    func modifierSyntaxParserStringLiteralsEdgeCases() throws {
        let parser = makeStandardParser()

        // Standard escapes: \n, \r, \t, \\, \", \', \0, \u{1F600}
        let escapedExpr = try #require(
            ModifierSyntaxParser.parseExpression(#""a\nb\rc\td\\e\"f\'g\0h\u{1F600}""#)
        )
        #expect(String(syntax: escapedExpr) == "a\nb\rc\td\\e\"f'g\0h\u{1F600}")

        // Invalid escapes fail String(syntax:) cleanly without crashing
        let invalidEscape = try #require(ModifierSyntaxParser.parseExpression(#""bad\qescape""#))
        #expect(String(syntax: invalidEscape) == nil)
        let invalidUnicode = try #require(ModifierSyntaxParser.parseExpression(#""bad\u{ZZZZ}""#))
        #expect(String(syntax: invalidUnicode) == nil)

        // Raw strings: unescaped backslash vs hash-escaped newline vs multi-hash delimiters
        let rawUnescaped = try #require(
            ModifierSyntaxParser.parseExpression(###"#"line\nnot-escaped"#"###)
        )
        #expect(String(syntax: rawUnescaped) == "line\\nnot-escaped")

        let rawEscaped = try #require(
            ModifierSyntaxParser.parseExpression(###"#"escaped \#n newline"#"###)
        )
        #expect(String(syntax: rawEscaped) == "escaped \n newline")

        let multiHashRaw = try #require(
            ModifierSyntaxParser.parseExpression(###"##"contains "# and \##t tab"##"###)
        )
        #expect(String(syntax: multiHashRaw) == "contains \"# and \t tab")

        // Multiline strings (standard, embedded quotes, and raw multiline)
        let multilineExpr = try #require(
            ModifierSyntaxParser.parseExpression("\"\"\"\nHello\nWorld\"\"\"")
        )
        #expect(String(syntax: multilineExpr) == "Hello\nWorld")

        let multilineQuotes = try #require(
            ModifierSyntaxParser.parseExpression("\"\"\"Line 1\n\"Quoted\"\nLine 3\"\"\"")
        )
        #expect(String(syntax: multilineQuotes) == "Line 1\n\"Quoted\"\nLine 3")

        let rawMultiline = try #require(
            ModifierSyntaxParser.parseExpression("#\"\"\"\nRaw \\n line\"\"\"#")
        )
        #expect(String(syntax: rawMultiline) == "Raw \\n line")

        // Unterminated strings: safe fallback + FYRE-MOD-004 without losing valid earlier/later calls
        #expect(ModifierSyntaxParser.parseExpression(#""unterminated"#) == nil)

        let unterminatedChain = ModifierSyntaxParser.parseChains(
            from: #"padding(8).navigationTitle("unterminated"#
        )
        #expect(unterminatedChain.calls.first?.name == "padding")
        #expect(unterminatedChain.issues.contains { $0.code == "FYRE-MOD-004" })

        let unterminatedNewline = ModifierSyntaxParser.parseChains(
            from: "\"unterminated\npadding(8)"
        )
        #expect(unterminatedNewline.calls.map(\.name) == ["padding"])
        #expect(unterminatedNewline.issues.contains { $0.code == "FYRE-MOD-004" })

        let parsedUnterminated = parser.parse(#"padding(8).navigationTitle("unterminated"#)
        #expect(parsedUnterminated.hasIssues)
        #expect(parsedUnterminated.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(parsedUnterminated.allAsViewModifiers.modifiers.count == 1)

        // Interpolated strings: preserved as .interpolatedString and rejected by modifiers with FYRE-MOD-002
        let interpExpr = try #require(ModifierSyntaxParser.parseExpression(#""hi \(x)""#))
        #expect(interpExpr == .interpolatedString(raw: #""hi \(x)""#))
        #expect(String(syntax: interpExpr) == nil)

        let interpParsed = parser.parse(#"alert("hi \(x)", isPresented: $show, actions: act)"#)
        #expect(interpParsed.modifiers.count == 1)
        #expect(interpParsed.modifiers[0].viewModifier == nil)
        #expect(interpParsed.modifiers[0].issue?.code == "FYRE-MOD-002")

        // Raw string interpolation (\#(x)) is rejected with FYRE-MOD-002, while literal \(x) in raw string succeeds
        let rawInterp = parser.parse(###"alert(#"hi \#(x)"#, isPresented: $show, actions: act)"###)
        #expect(rawInterp.modifiers.first?.viewModifier == nil)
        #expect(rawInterp.modifiers.first?.issue?.code == "FYRE-MOD-002")

        let rawLiteral = parser.parse(###"alert(#"hi \(x)"#, isPresented: $show, actions: act)"###)
        #expect(!rawLiteral.hasIssues)
        let rawAlertMod = try #require(rawLiteral.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        if case let .titleIsPresentedActions(title, _, _) = rawAlertMod {
            #expect(title == #"hi \(x)"#)
        } else {
            Issue.record("Expected AlertModifier.titleIsPresentedActions for raw string literal")
        }
    }

    @Test("ModifierSyntaxParser parses numeric underscores, radices, scientific notation, unary signs, Int.min, overflow rejection, and ranges")
    func modifierSyntaxParserNumericLiteralsAndRanges() throws {
        let parser = makeStandardParser()

        // Underscore separators
        let underscoredInt = try #require(ModifierSyntaxParser.parseExpression("1_000"))
        #expect(Int(syntax: underscoredInt) == 1000)
        #expect(Double(syntax: underscoredInt) == 1000.0)

        let underscoredFloat = try #require(ModifierSyntaxParser.parseExpression("0.25_5"))
        #expect(Double(syntax: underscoredFloat) == 0.255)
        #expect(CGFloat(syntax: underscoredFloat) == 0.255)

        // Hex, binary, octal ints (with underscores & uppercase prefixes) and hex float
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0xFF"))) == 255)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0X1A"))) == 26)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0xFF_00"))) == 0xFF00)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0b1010"))) == 10)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0b1010_0101"))) == 0b1010_0101)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0o77"))) == 63)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("0o7_7"))) == 63)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("0x1.8p2"))) == 6.0)

        // Scientific notation
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("1.5e2"))) == 150.0)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("2.5e-1"))) == 0.25)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("1e+3"))) == 1000.0)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("5E2"))) == 500.0)

        // Unary + / -
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("+42"))) == 42)
        #expect(Int(syntax: try #require(ModifierSyntaxParser.parseExpression("-42"))) == -42)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("+3.5"))) == 3.5)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("-3.5"))) == -3.5)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("-.infinity"))) == -.infinity)
        #expect(CGFloat(syntax: try #require(ModifierSyntaxParser.parseExpression("-.infinity"))) == -.infinity)
        #expect(Double(syntax: try #require(ModifierSyntaxParser.parseExpression("+.infinity"))) == .infinity)

        // Int.min & Int.max exact boundary handling
        let intMinExpr = try #require(ModifierSyntaxParser.parseExpression("-9223372036854775808"))
        #expect(Int(syntax: intMinExpr) == Int.min)
        let intMaxExpr = try #require(ModifierSyntaxParser.parseExpression("9223372036854775807"))
        #expect(Int(syntax: intMaxExpr) == Int.max)
        let intMaxPlusOne = try #require(ModifierSyntaxParser.parseExpression("9223372036854775808"))
        #expect(Int(syntax: intMaxPlusOne) == nil)
        let intMinMinusOne = try #require(ModifierSyntaxParser.parseExpression("-9223372036854775809"))
        #expect(Int(syntax: intMinMinusOne) == nil)

        // Overflow rejection
        let hugeInt = try #require(ModifierSyntaxParser.parseExpression("99999999999999999999999999"))
        #expect(Int(syntax: hugeInt) == nil)
        #expect(parser.parse("lineLimit(99999999999999999999999999)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        let hugeFloat = try #require(ModifierSyntaxParser.parseExpression("1e400"))
        #expect(Double(syntax: hugeFloat) == nil)
        #expect(CGFloat(syntax: hugeFloat) == nil)
        let negHugeFloat = try #require(ModifierSyntaxParser.parseExpression("-1e400"))
        #expect(Double(syntax: negHugeFloat) == nil)
        #expect(parser.parse("opacity(1e400)").modifiers.first?.issue?.code == "FYRE-MOD-002")

        // Ints and floats adjacent to range operators
        #expect(
            ModifierSyntaxParser.parseExpression("2...5")
                == .infix(lhs: .integer(2), op: "...", rhs: .integer(5))
        )
        #expect(
            ModifierSyntaxParser.parseExpression("5...")
                == .postfix(operand: .integer(5), op: "...")
        )
        #expect(
            ModifierSyntaxParser.parseExpression("...5")
                == .prefix(op: "...", operand: .integer(5))
        )
        #expect(
            ModifierSyntaxParser.parseExpression("-2...3")
                == .infix(lhs: .prefix(op: "-", operand: .integer(2)), op: "...", rhs: .integer(3))
        )
        #expect(
            ModifierSyntaxParser.parseExpression("1..<5")
                == .infix(lhs: .integer(1), op: "..<", rhs: .integer(5))
        )
        #expect(
            ModifierSyntaxParser.parseExpression("0.5...2.5")
                == .infix(lhs: .float(0.5), op: "...", rhs: .float(2.5))
        )
        #expect(
            ModifierSyntaxParser.parseExpression("...-5")
                == .prefix(op: "...", operand: .prefix(op: "-", operand: .integer(5)))
        )
        #expect(ModifierSyntaxParser.parseExpression("5..<") == nil)
    }

    @Test("ModifierSyntaxParser handles comments, nested block comments, trailing commas, semicolons, and multiline chained dots")
    func modifierSyntaxParserCommentsTrailingCommasSemicolonsAndMultilineDots() {
        let parser = makeStandardParser()

        // Line comments and nested block comments
        let commented = ModifierSyntaxParser.parseChains(from: """
        // leading line comment
        padding(/* outer /* inner */ outer */ 16) // inline comment
        /* block comment
           /* nested /* deeply nested */ block */
           closing outer */
        .opacity(0.75) // trailing comment
        """)
        #expect(commented.issues.isEmpty)
        #expect(commented.calls.map(\.name) == ["padding", "opacity"])
        #expect(commented.calls[0].arguments == [ModifierArgument(expression: .integer(16))])
        #expect(commented.calls[1].arguments == [ModifierArgument(expression: .float(0.75))])

        // Unterminated nested block comment reports FYRE-MOD-004 without discarding prior calls
        let unterminatedComment = ModifierSyntaxParser.parseChains(
            from: "padding(8) /* outer /* inner */ still open"
        )
        #expect(unterminatedComment.calls.map(\.name) == ["padding"])
        #expect(unterminatedComment.issues.contains { $0.code == "FYRE-MOD-004" })

        // Trailing commas in arrays and calls
        #expect(
            ModifierSyntaxParser.parseExpression("[1, 2, 3,]")
                == .array([.integer(1), .integer(2), .integer(3)])
        )

        let callTrailing = ModifierSyntaxParser.parseChains(from: "frame(width: 100, height: 50,)")
        #expect(callTrailing.issues.isEmpty)
        #expect(callTrailing.calls.count == 1)
        #expect(callTrailing.calls[0].arguments == [
            ModifierArgument(label: "width", expression: .integer(100)),
            ModifierArgument(label: "height", expression: .integer(50)),
        ])

        #expect(!parser.parse("presentationDetents([.medium, .large,])").hasIssues)
        #expect(!parser.parse("frame(width: 100, height: 50,)").hasIssues)

        // Semicolons between and around calls
        let semi = ModifierSyntaxParser.parseChains(from: "; padding(8); ; opacity(0.5); .bold();")
        #expect(semi.issues.isEmpty)
        #expect(semi.calls.map(\.name) == ["padding", "opacity", "bold"])

        // Multiline chained dots
        let multilineDots = """
        font(.title)
          .bold()
          .padding(8)
        """
        let dotChain = ModifierSyntaxParser.parseChains(from: multilineDots)
        #expect(dotChain.issues.isEmpty)
        #expect(dotChain.calls.map(\.name) == ["font", "bold", "padding"])

        let parsedDotChain = parser.parse(multilineDots)
        #expect(!parsedDotChain.hasIssues)
        #expect(parsedDotChain.modifiers.map(\.name) == ["font", "bold", "padding"])
        #expect(parsedDotChain.allAsViewModifiers.modifiers.count == 3)
    }

    @Test("ModifierSyntaxParser supports backtick identifiers and Swift keywords as argument labels and member names")
    func modifierSyntaxParserBackticksAndKeywords() {
        let parser = makeStandardParser()

        // Backtick-escaped identifiers
        #expect(ModifierSyntaxParser.parseExpression("`default`") == .identifier("default"))
        #expect(ModifierSyntaxParser.parseExpression(".`default`") == .member(name: "default"))
        #expect(ModifierSyntaxParser.parseExpression("`in`") == .identifier("in"))
        #expect(ModifierSyntaxParser.parseExpression("``") == nil)

        let unterminatedBacktick = ModifierSyntaxParser.parseChains(from: "padding(`unterminated)")
        #expect(unterminatedBacktick.issues.contains { $0.code == "FYRE-MOD-004" })

        // Swift keywords used as argument labels (in:, for:, default:, repeat:, class:)
        let keywordLabels = ModifierSyntaxParser.parseChains(
            from: "custom(in: .rect, for: Item, default: .none, repeat: 2, class: .primary)"
        )
        #expect(keywordLabels.issues.isEmpty)
        #expect(keywordLabels.calls.count == 1)
        #expect(keywordLabels.calls[0].arguments.map(\.label) == ["in", "for", "default", "repeat", "class"])

        // Swift keywords used as member names (.default, .init(...), .repeat(2))
        #expect(ModifierSyntaxParser.parseExpression(".default") == .member(name: "default"))
        #expect(
            ModifierSyntaxParser.parseExpression(".init(width: 10, height: 20)") == .call(
                ModifierCall(
                    callee: .member(name: "init"),
                    arguments: [
                        ModifierArgument(label: "width", expression: .integer(10)),
                        ModifierArgument(label: "height", expression: .integer(20)),
                    ]
                )
            )
        )
        #expect(
            ModifierSyntaxParser.parseExpression(".repeat(2)") == .call(
                ModifierCall(
                    callee: .member(name: "repeat"),
                    arguments: [ModifierArgument(expression: .integer(2))]
                )
            )
        )
        #expect(
            ModifierSyntaxParser.parseExpression("Animation.default")
                == .member(base: .identifier("Animation"), name: "default")
        )

        // End-to-end resolution with keyword labels and keyword member names
        #expect(!parser.parse("background(.blue, in: .rect(cornerRadius: 8))").hasIssues)
        #expect(!parser.parse("symbolEffect(.bounce, options: .repeat(2))").hasIssues)
        #expect(!parser.parse("animation(.default)").hasIssues)
    }

    @Test("ModifierSyntaxParser parses key paths and tuples")
    func modifierSyntaxParserKeyPathsAndTuples() throws {
        let parser = makeStandardParser()

        // KeyPaths: implicit root, explicit root, multi-segment, and invalid forms
        let implicitKeyPath = try #require(ModifierSyntaxParser.parseExpression(#"\.colorScheme"#))
        #expect(implicitKeyPath == .keyPath(root: nil, components: ["colorScheme"]))
        #expect(implicitKeyPath.trimmedDescription == #"\.colorScheme"#)

        let rootedKeyPath = try #require(
            ModifierSyntaxParser.parseExpression(#"\EnvironmentValues.colorScheme"#)
        )
        #expect(rootedKeyPath == .keyPath(root: "EnvironmentValues", components: ["colorScheme"]))
        #expect(rootedKeyPath.trimmedDescription == #"\EnvironmentValues.colorScheme"#)

        let nestedKeyPath = try #require(ModifierSyntaxParser.parseExpression(#"\.user.profile.name"#))
        #expect(nestedKeyPath == .keyPath(root: nil, components: ["user", "profile", "name"]))
        #expect(nestedKeyPath.trimmedDescription == #"\.user.profile.name"#)

        #expect(ModifierSyntaxParser.parseExpression(#"\"#) == nil)
        #expect(ModifierSyntaxParser.parseExpression(#"\EnvironmentValues"#) == nil)
        #expect(ModifierSyntaxParser.parseExpression(#"\.123"#) == nil)

        let envChain = ModifierSyntaxParser.parseChains(from: #"environment(\.colorScheme, .dark)"#)
        #expect(envChain.issues.isEmpty)
        #expect(envChain.calls.count == 1)
        #expect(envChain.calls[0].arguments == [
            ModifierArgument(expression: .keyPath(root: nil, components: ["colorScheme"])),
            ModifierArgument(expression: .member(name: "dark")),
        ])
        #expect(!parser.parse(#"environment(\.colorScheme, .dark)"#).hasIssues)

        // Tuples: labeled, unlabeled, empty, single labeled, and single unlabeled parenthesized unwrap
        let axisTuple = try #require(ModifierSyntaxParser.parseExpression("(x: 1, y: 0, z: 0)"))
        #expect(axisTuple == .tuple([
            ModifierArgument(label: "x", expression: .integer(1)),
            ModifierArgument(label: "y", expression: .integer(0)),
            ModifierArgument(label: "z", expression: .integer(0)),
        ]))
        #expect(axisTuple.trimmedDescription == "(x: 1, y: 0, z: 0)")

        #expect(ModifierSyntaxParser.parseExpression("(1, 2)") == .tuple([
            ModifierArgument(expression: .integer(1)),
            ModifierArgument(expression: .integer(2)),
        ]))
        #expect(ModifierSyntaxParser.parseExpression("()") == .tuple([]))
        #expect(ModifierSyntaxParser.parseExpression("(x: 1)") == .tuple([
            ModifierArgument(label: "x", expression: .integer(1)),
        ]))
        #expect(ModifierSyntaxParser.parseExpression("(42)") == .integer(42))

        let rot3D = parser.parse("rotation3DEffect(.degrees(45), axis: (x: 1, y: 0, z: 0))")
        #expect(!rot3D.hasIssues)
        #expect(rot3D.modifiers.first?.viewModifier?.modifier is Rotation3DEffectModifier)
    }

    @Test("ModifierSyntaxParser rejects trailing closures, statement keywords, and adversarial nesting depth safely")
    func modifierSyntaxParserRejectsTrailingClosuresStatementsAndDeepNesting() {
        let parser = makeStandardParser()

        // Trailing closures skipped with FYRE-MOD-004
        let trailingClosure = ModifierSyntaxParser.parseChains(from: #"padding(8) { Text("x") }"#)
        #expect(trailingClosure.calls.isEmpty)
        #expect(trailingClosure.issues.count == 1)
        #expect(trailingClosure.issues[0].code == "FYRE-MOD-004")

        let trailingThenValid = ModifierSyntaxParser.parseChains(from: #"padding(8) { Text("x") }.opacity(0.5)"#)
        #expect(trailingThenValid.calls.map(\.name) == ["opacity"])
        #expect(trailingThenValid.issues.contains { $0.code == "FYRE-MOD-004" })

        let bareTrailing = ModifierSyntaxParser.parseChains(from: #"overlay { Text("x") }"#)
        #expect(bareTrailing.calls.isEmpty)
        #expect(bareTrailing.issues.contains { $0.code == "FYRE-MOD-004" })

        let multiTrailing = ModifierSyntaxParser.parseChains(
            from: #"alert("Hi") { Button("OK") {} } message: { Text("Body") }"#
        )
        #expect(multiTrailing.calls.isEmpty)
        #expect(multiTrailing.issues.contains { $0.code == "FYRE-MOD-004" })

        // Statement keywords rejected cleanly without executing nested calls
        let letStmt = ModifierSyntaxParser.parseChains(from: "let x = 1; padding(8)")
        #expect(letStmt.calls.map(\.name) == ["padding"])
        #expect(letStmt.issues.count == 1)
        #expect(letStmt.issues[0].code == "FYRE-MOD-004")

        let ifStmt = ModifierSyntaxParser.parseChains(from: "if false { opacity(0) }")
        #expect(ifStmt.calls.isEmpty)
        #expect(ifStmt.issues.count == 1)
        #expect(ifStmt.issues[0].code == "FYRE-MOD-004")

        let ifElseStmt = ModifierSyntaxParser.parseChains(from: "if false { opacity(0) } else { hidden() }")
        #expect(ifElseStmt.calls.isEmpty)
        #expect(ifElseStmt.issues.count == 1)
        #expect(ifElseStmt.issues[0].code == "FYRE-MOD-004")

        let funcStmt = ModifierSyntaxParser.parseChains(from: "func f() { padding(8) }")
        #expect(funcStmt.calls.isEmpty)
        #expect(funcStmt.issues.count == 1)
        #expect(funcStmt.issues[0].code == "FYRE-MOD-004")

        let varNewlineStmt = ModifierSyntaxParser.parseChains(from: "var y = 2\nopacity(0.5)")
        #expect(varNewlineStmt.calls.map(\.name) == ["opacity"])
        #expect(varNewlineStmt.issues.count == 1)
        #expect(varNewlineStmt.issues[0].code == "FYRE-MOD-004")

        // Adversarial nesting depth aborts safely without stack overflow
        let bareDeepParens = String(repeating: "(", count: 300)
        let bareDeepResult = ModifierSyntaxParser.parseChains(from: bareDeepParens)
        #expect(bareDeepResult.calls.isEmpty)
        #expect(bareDeepResult.issues.contains { $0.code == "FYRE-MOD-004" })

        let deepBalancedCall = "padding(" + String(repeating: "(", count: 300) + "8" + String(repeating: ")", count: 300) + ")"
        let deepBalancedResult = ModifierSyntaxParser.parseChains(from: deepBalancedCall)
        #expect(deepBalancedResult.issues.contains { $0.code == "FYRE-MOD-004" })

        let deepBalancedParsed = parser.parse(deepBalancedCall)
        #expect(deepBalancedParsed.hasIssues)
        #expect(deepBalancedParsed.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(deepBalancedParsed.modifiers.first?.viewModifier == nil)

        let deepUnclosedCall = "padding(" + String(repeating: "(", count: 300)
        let deepUnclosedResult = ModifierSyntaxParser.parseChains(from: deepUnclosedCall)
        #expect(deepUnclosedResult.issues.contains { $0.code == "FYRE-MOD-004" })

        let deepArraysCall = "padding(" + String(repeating: "[", count: 300) + "1" + String(repeating: "]", count: 300) + ")"
        let deepArraysResult = ModifierSyntaxParser.parseChains(from: deepArraysCall)
        #expect(deepArraysResult.issues.contains { $0.code == "FYRE-MOD-004" })

        #expect(
            ModifierSyntaxParser.parseExpression(
                String(repeating: "(", count: 300) + "1" + String(repeating: ")", count: 300)
            ) == nil
        )
    }
}
