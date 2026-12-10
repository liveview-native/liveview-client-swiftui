import Foundation
import SwiftSyntax
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Isolated Per-Test Spy Modifiers

@MainActor
private struct CacheHitProbeModifier: RuntimeViewModifier {
    static var baseName: String { "cacheHitProbe" }
    static var initCount: Int = 0

    init(syntax: FunctionCallExprSyntax) throws {
        Self.initCount += 1
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct LRUEvictionProbeModifier: RuntimeViewModifier {
    static var baseName: String { "lruProbe" }
    static var parsedValues: [Int] = []

    init(syntax: FunctionCallExprSyntax) throws {
        let value = syntax.arguments.first.flatMap { Int(syntax: $0.expression) } ?? -1
        Self.parsedValues.append(value)
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct ClearCacheProbeModifier: RuntimeViewModifier {
    static var baseName: String { "clearProbe" }
    static var initCount: Int = 0

    init(syntax: FunctionCallExprSyntax) throws {
        Self.initCount += 1
    }

    func body(content: Content) -> some View {
        content
    }
}

private final class LeakProbeToken: Sendable {}

@MainActor
private struct LeakProbeModifier: RuntimeViewModifier {
    static var baseName: String { "leakProbe" }
    static var lastCreatedToken: (() -> LeakProbeToken)?
    let token: LeakProbeToken

    init(syntax: FunctionCallExprSyntax) throws {
        self.token = Self.lastCreatedToken?() ?? LeakProbeToken()
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private enum ShapeSpyLog {
    static var events: [String] = []
}

@MainActor
private struct ShapeSpyChainModifier: RuntimeShapeModifier {
    static var baseName: String { "spyTrim" }

    init(syntax: FunctionCallExprSyntax) throws {}

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpyLog.events.append("chain")
        return .shape(content.trim(from: 0, to: 0.5))
    }
}

@MainActor
private struct ShapeSpyTerminalModifier: RuntimeShapeModifier {
    static var baseName: String { "spyFill" }

    init(syntax: FunctionCallExprSyntax) throws {}

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpyLog.events.append("terminal")
        return .view(SwiftUI.AnyView(content.fill(SwiftUI.Color.red)))
    }
}

@MainActor
private struct ShapeSpyPostTerminalModifier: RuntimeShapeModifier {
    static var baseName: String { "spyAfterTerminal" }

    init(syntax: FunctionCallExprSyntax) throws {}

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        ShapeSpyLog.events.append("afterTerminal")
        return .shape(content)
    }
}

@MainActor
private struct ShapeSpyViewModifier: RuntimeViewModifier {
    static var baseName: String { "spyView" }

    init(syntax: FunctionCallExprSyntax) throws {}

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
        ShapeSpyLog.events = []

        let registry = FyreElementRegistry()
        registry.registerShapeModifier(ShapeSpyChainModifier.self)
        registry.registerShapeModifier(ShapeSpyTerminalModifier.self)
        registry.registerShapeModifier(ShapeSpyPostTerminalModifier.self)
        registry.registerViewModifier(ShapeSpyViewModifier.self)

        let parser = ModifierParser(registry: registry)
        let parsed = parser.parse("spyTrim().spyFill().spyAfterTerminal().spyView()")
        #expect(parsed.modifiers.map(\.name) == ["spyTrim", "spyFill", "spyAfterTerminal", "spyView"])
        #expect(parsed.modifiers[3].viewModifier != nil)

        _ = parsed.applyToShape(SwiftUI.Circle())

        // Chainable shape modifier and terminal view-returning shape modifier execute in order;
        // shape-only modifier after terminal view conversion must not execute.
        #expect(ShapeSpyLog.events == ["chain", "terminal"])
    }

    // MARK: - Bounded LRU Cache

    @Test("Cache hit returns cached parse collection without re-invoking modifier factories")
    func boundedLRUCacheReturnsCachedResultWithoutReparsing() {
        CacheHitProbeModifier.initCount = 0

        let registry = FyreElementRegistry()
        registry.registerViewModifier(CacheHitProbeModifier.self)
        let parser = ModifierParser(registry: registry, maxCacheEntries: 8)
        #expect(parser.cacheCount == 0)

        let first = parser.parse("cacheHitProbe()")
        #expect(first.modifiers.count == 1)
        #expect(parser.cacheCount == 1)
        #expect(CacheHitProbeModifier.initCount == 1)

        let second = parser.parse("cacheHitProbe()")
        #expect(second.modifiers.count == 1)
        #expect(parser.cacheCount == 1)
        #expect(CacheHitProbeModifier.initCount == 1)
    }

    @Test("Bounded LRU cache evicts least recently used entry and honors recency promotion")
    func boundedLRUCacheEvictsLeastRecentlyUsedAndRespectsCapacity() {
        LRUEvictionProbeModifier.parsedValues = []

        let registry = FyreElementRegistry()
        registry.registerViewModifier(LRUEvictionProbeModifier.self)
        let parser = ModifierParser(registry: registry, maxCacheEntries: 3)

        _ = parser.parse("lruProbe(1)")
        _ = parser.parse("lruProbe(2)")
        _ = parser.parse("lruProbe(3)")
        #expect(parser.cacheCount == 3)
        #expect(LRUEvictionProbeModifier.parsedValues == [1, 2, 3])

        // Access entry 1 to promote it to MRU (making entry 2 the LRU).
        _ = parser.parse("lruProbe(1)")
        #expect(LRUEvictionProbeModifier.parsedValues == [1, 2, 3])

        // Insert entry 4 -> must evict entry 2 while retaining 1, 3, 4.
        _ = parser.parse("lruProbe(4)")
        #expect(parser.cacheCount == 3)
        #expect(LRUEvictionProbeModifier.parsedValues == [1, 2, 3, 4])

        // Entry 1 is still cached (no new parse).
        _ = parser.parse("lruProbe(1)")
        #expect(LRUEvictionProbeModifier.parsedValues == [1, 2, 3, 4])

        // Entry 2 was evicted -> re-parsing invokes factory again.
        _ = parser.parse("lruProbe(2)")
        #expect(LRUEvictionProbeModifier.parsedValues == [1, 2, 3, 4, 2])
        #expect(parser.cacheCount == 3)
    }

    @Test("clearCache() empties cache and causes subsequent parses to re-run factories")
    func clearCacheEmptiesCacheAndForcesReparse() {
        ClearCacheProbeModifier.initCount = 0

        let registry = FyreElementRegistry()
        registry.registerViewModifier(ClearCacheProbeModifier.self)
        let parser = ModifierParser(registry: registry)

        _ = parser.parse("clearProbe()")
        #expect(parser.cacheCount == 1)
        #expect(ClearCacheProbeModifier.initCount == 1)

        parser.clearCache()
        #expect(parser.cacheCount == 0)

        _ = parser.parse("clearProbe()")
        #expect(parser.cacheCount == 1)
        #expect(ClearCacheProbeModifier.initCount == 2)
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
            NodeBinding<Bool>(syntax: DeclReferenceExprSyntax(baseName: .identifier("$showAlert")))
        )
        #expect(boolBinding.attributeName == "showAlert")
        #expect(boolBinding.eventName == "showAlertChanged")

        let stringBinding = try #require(
            NodeBinding<String>(syntax: DeclReferenceExprSyntax(baseName: .identifier("$userSearchQuery")))
        )
        #expect(stringBinding.attributeName == "userSearchQuery")
        #expect(stringBinding.eventName == "userSearchQueryChanged")

        // Identifiers without leading '$' and non-identifier syntax nodes must fail cleanly.
        #expect(NodeBinding<Bool>(syntax: DeclReferenceExprSyntax(baseName: .identifier("showAlert"))) == nil)
        #expect(NodeBinding<String>(syntax: IntegerLiteralExprSyntax(literal: .integerLiteral("42"))) == nil)

        // SwiftUI.Binding itself intentionally returns nil at parse time.
        #expect(SwiftUI.Binding<Bool>(syntax: DeclReferenceExprSyntax(baseName: .identifier("$showAlert"))) == nil)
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

        let negIntSyntax = PrefixOperatorExprSyntax(
            operator: .prefixOperator("-"),
            expression: IntegerLiteralExprSyntax(literal: .integerLiteral("42"))
        )
        let negFloatSyntax = PrefixOperatorExprSyntax(
            operator: .prefixOperator("-"),
            expression: FloatLiteralExprSyntax(literal: .floatLiteral("3.25"))
        )
        #expect(Int(syntax: negIntSyntax) == -42)
        #expect(Double(syntax: negIntSyntax) == -42.0)
        #expect(Double(syntax: negFloatSyntax) == -3.25)
        #expect(CGFloat(syntax: negFloatSyntax) == -3.25)
    }

    @Test("Optional and nil literals parse accurately directly and in lineLimit, font, and frame modifiers")
    func optionalAndNilLiteralsParseCorrectly() throws {
        // Direct Optional<Int> syntax conversion
        let parsedNil = Optional<Int>(syntax: NilLiteralExprSyntax())
        let unwrappedNil = try #require(parsedNil)
        #expect(unwrappedNil == nil)

        let parsedSome = Optional<Int>(syntax: IntegerLiteralExprSyntax(literal: .integerLiteral("7")))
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
        let arraySyntax = ArrayExprSyntax(
            elements: ArrayElementListSyntax([
                ArrayElementSyntax(
                    expression: IntegerLiteralExprSyntax(literal: .integerLiteral("1")),
                    trailingComma: .commaToken()
                ),
                ArrayElementSyntax(
                    expression: IntegerLiteralExprSyntax(literal: .integerLiteral("2")),
                    trailingComma: .commaToken()
                ),
                ArrayElementSyntax(
                    expression: IntegerLiteralExprSyntax(literal: .integerLiteral("3"))
                ),
            ])
        )
        #expect(Set<Int>(syntax: arraySyntax) == Set([1, 2, 3]))
        #expect(Set<Int>(syntax: IntegerLiteralExprSyntax(literal: .integerLiteral("9"))) == Set([9]))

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
        let mintSyntax = MemberAccessExprSyntax(
            period: .periodToken(),
            declName: DeclReferenceExprSyntax(baseName: .identifier("mint"))
        )
        let invalidSyntax = MemberAccessExprSyntax(
            period: .periodToken(),
            declName: DeclReferenceExprSyntax(baseName: .identifier("notARealColor"))
        )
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
            ViewReference(syntax: DeclReferenceExprSyntax(baseName: .identifier("headerTemplate")))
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
            let t1 = LeakProbeToken()
            weakToken1 = t1
            LeakProbeModifier.lastCreatedToken = { t1 }
            _ = parser?.parse("leakProbe(1)")

            let t2 = LeakProbeToken()
            weakToken2 = t2
            LeakProbeModifier.lastCreatedToken = { t2 }
            _ = parser?.parse("leakProbe(2)")
            LeakProbeModifier.lastCreatedToken = nil
        }

        #expect(weakToken1 != nil)
        #expect(weakToken2 != nil)

        parser?.clearCache()
        #expect(parser?.cacheCount == 0)
        #expect(weakToken1 == nil)
        #expect(weakToken2 == nil)

        // Verify deinit also breaks all Entry links without leaking
        do {
            let t3 = LeakProbeToken()
            weakToken3 = t3
            LeakProbeModifier.lastCreatedToken = { t3 }
            _ = parser?.parse("leakProbe(3)")
            LeakProbeModifier.lastCreatedToken = nil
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
        #expect(NodeBinding<Bool>(syntax: DeclReferenceExprSyntax(baseName: .identifier("$"))) == nil)

        // Unary + parses cleanly
        let plusInt = PrefixOperatorExprSyntax(
            operator: .prefixOperator("+"),
            expression: IntegerLiteralExprSyntax(literal: .integerLiteral("15"))
        )
        #expect(Int(syntax: plusInt) == 15)
        #expect(Double(syntax: plusInt) == 15.0)
        #expect(CGFloat(syntax: plusInt) == 15.0)
    }
}
