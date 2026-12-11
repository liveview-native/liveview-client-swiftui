import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Test Doubles

private struct RegistryTestError: Error {}
private struct RegistryOverrideError: Error {}

@MainActor
private struct ThrowingBaseViewModifier: RuntimeViewModifier {
    static var baseName: String { "dualThrowMod" }
    init(syntax: ModifierCall) throws { throw RegistryTestError() }
    func body(content: Content) -> some View { content }
}

@MainActor
private struct ThrowingOverrideViewModifier: RuntimeViewModifier {
    static var baseName: String { "dualThrowMod" }
    init(syntax: ModifierCall) throws { throw RegistryOverrideError() }
    func body(content: Content) -> some View { content }
}

@MainActor
private struct CustomTagViewModifierA: RuntimeViewModifier {
    static var baseName: String { "customAccent" }
    let tag: String

    init(syntax: ModifierCall) throws {
        self.tag = "A"
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct CustomTagViewModifierB: RuntimeViewModifier {
    static var baseName: String { "customAccent" }
    let tag: String

    init(syntax: ModifierCall) throws {
        self.tag = "B"
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct StrictOverrideViewModifier: RuntimeViewModifier {
    static var baseName: String { "strictMod" }
    let matchedStrict: Bool

    init(syntax: ModifierCall) throws {
        guard !syntax.arguments.isEmpty else {
            throw RegistryTestError()
        }
        self.matchedStrict = true
    }

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct FallbackViewModifier: RuntimeViewModifier {
    static var baseName: String { "strictMod" }
    let isFallback: Bool = true

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private struct CustomTextModifierA: RuntimeTextModifier {
    static var baseName: String { "customTextMod" }
    let label: String

    init(syntax: ModifierCall) throws {
        self.label = "A"
    }

    func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        content.bold()
    }
}

@MainActor
private struct CustomTextModifierB: RuntimeTextModifier {
    static var baseName: String { "customTextMod" }
    let label: String

    init(syntax: ModifierCall) throws {
        self.label = "B"
    }

    func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        content.italic()
    }
}

@MainActor
private struct CustomImageModifierA: RuntimeImageModifier {
    static var baseName: String { "customImageMod" }

    init(syntax: ModifierCall) throws {}

    func imageBody(content: SwiftUI.Image) -> SwiftUI.Image {
        content.resizable()
    }
}

@MainActor
private struct CustomShapeModifierA: RuntimeShapeModifier {
    static var baseName: String { "customShapeMod" }

    init(syntax: ModifierCall) throws {}

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        .shape(content)
    }
}

private struct RegistryMockCapability: FyreCapabilityProvider {
    let capabilityID: String
    let version: Int
}

@Suite("FyreElementRegistry Tests")
@MainActor
struct FyreElementRegistryTests {
    // MARK: - Standard Built-In VML View Registration

    @Test("standard() registers built-in layout, container, navigation, and color VML views")
    func standardRegistryRegistersBuiltInLayoutAndNavViews() {
        let registry = FyreElementRegistry.standard()

        let expectedTags = [
            "VStack", "HStack", "ZStack",
            "LazyVStack", "LazyHStack", "LazyVGrid", "LazyHGrid",
            "Grid", "GridRow",
            "List", "Section", "Table", "TableColumn", "TableRow",
            "Form", "LabeledContent",
            "ControlGroup", "DisclosureGroup", "Group", "GroupBox",
            "ScrollView", "Spacer", "Divider", "ViewThatFits",
            "TabView", "Tab", "TabSection", "GlassEffectContainer",
            "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu",
            "NavigationStack", "NavigationSplitView", "NavigationLink",
            "Color", "NamespaceContext",
        ]

        for tag in expectedTags {
            #expect(registry.hasView(for: tag) == true, "Expected built-in view '\(tag)' to be registered")
            let node = FyreNode(id: 1, kind: .element, tagName: tag)
            #expect(registry.renderView(for: node) != nil, "Expected renderView for '\(tag)' to succeed")
        }

        #if os(macOS)
        #expect(registry.hasView(for: "HSplitView") == true)
        #expect(registry.hasView(for: "VSplitView") == true)
        #endif
    }

    @Test("standard() registers built-in controls, text, image, and shape VML views")
    func standardRegistryRegistersBuiltInControlTextImageAndShapeViews() {
        let registry = FyreElementRegistry.standard()

        let expectedTags = [
            "Button", "PasteButton",
            "ContentUnavailableView", "Gauge", "ProgressView",
            "Link", "ShareLink", "SharePreview", "TextFieldLink",
            "Menu",
            "ColorPicker", "DatePicker", "MultiDatePicker", "Picker",
            "Slider", "Stepper", "Toggle",
            "Label", "SecureField", "TextEditor", "TextField",
            "Text", "FontFace", "Image", "AsyncImage",
            "Rectangle", "RoundedRectangle", "Circle", "Capsule", "Ellipse", "UnevenRoundedRectangle",
        ]

        for tag in expectedTags {
            #expect(registry.hasView(for: tag) == true, "Expected built-in view '\(tag)' to be registered")
            let node = FyreNode(id: 1, kind: .element, tagName: tag)
            #expect(registry.renderView(for: node) != nil, "Expected renderView for '\(tag)' to succeed")
        }
    }

    @Test("standard() rejects lowercase and wrong-case tags (strict case-sensitive VML)")
    func standardRegistryRejectsLowercaseAndWrongCaseTags() {
        let registry = FyreElementRegistry.standard()

        let invalidCasingTags = [
            "vstack", "hstack", "zstack", "button", "text", "textfield",
            "image", "asyncimage", "scrollview", "navigationstack",
            "rectangle", "circle", "VSTACK", "BUTTON", "TEXT", "Vstack", "ToggleButton",
        ]

        for tag in invalidCasingTags {
            #expect(registry.hasView(for: tag) == false, "Lowercase/wrong-case tag '\(tag)' must be rejected")
            let node = FyreNode(id: 1, kind: .element, tagName: tag)
            #expect(registry.renderView(for: node) == nil)
        }
    }

    @Test("isContextSpecificModifierView returns true only for Text, Image, AsyncImage, and Shape tags")
    func contextSpecificModifierViewsExactSet() {
        let registry = FyreElementRegistry.standard()

        let contextSpecificTags = [
            "Text", "Image", "AsyncImage",
            "Rectangle", "Circle", "RoundedRectangle",
            "Capsule", "Ellipse", "UnevenRoundedRectangle",
        ]
        for tag in contextSpecificTags {
            #expect(
                registry.isContextSpecificModifierView(tag) == true,
                "Expected '\(tag)' to use context-specific modifiers"
            )
        }

        let genericViewTags = [
            "VStack", "HStack", "ZStack", "Button", "TextField",
            "ScrollView", "NavigationStack", "List", "Form", "Color",
            "Toggle", "Slider", "Picker",
            "text", "image", "rectangle",
        ]
        for tag in genericViewTags {
            #expect(
                registry.isContextSpecificModifierView(tag) == false,
                "Expected '\(tag)' to NOT use context-specific modifiers"
            )
        }
    }

    // MARK: - Custom View Registration & Override

    @Test("Custom add-on view registration works via both closure and typed generic View builder")
    func customAddOnViewRegistrationAndRender() {
        let registry = FyreElementRegistry.standard()
        let initialCount = registry.registeredViewCount

        #expect(registry.hasView(for: "SparklineChart") == false)
        #expect(registry.hasView(for: "MapCanvas") == false)

        var renderedChartNodeID: FyreNodeID?
        registry.registerView("SparklineChart") { node in
            renderedChartNodeID = node.id
            return SwiftUI.Text(node.attributeValue(for: "title") ?? "Chart")
        }

        var renderedMapTag: String?
        registry.registerView("MapCanvas", contextSpecificModifiers: true, builder: { node in
            renderedMapTag = node.tagName
            return SwiftUI.AnyView(SwiftUI.EmptyView())
        })

        #expect(registry.registeredViewCount == initialCount + 2)
        #expect(registry.hasView(for: "SparklineChart") == true)
        #expect(registry.hasView(for: "sparklinechart") == false)
        #expect(registry.isContextSpecificModifierView("SparklineChart") == false)
        #expect(registry.isContextSpecificModifierView("MapCanvas") == true)

        let chartNode = FyreNode(id: 42, kind: .element, tagName: "SparklineChart", attributes: ["title": "CPU"])
        let mapNode = FyreNode(id: 43, kind: .element, tagName: "MapCanvas")
        #expect(registry.renderView(for: chartNode) != nil)
        #expect(registry.renderView(for: mapNode) != nil)
        #expect(renderedChartNodeID == 42)
        #expect(renderedMapTag == "MapCanvas")
    }

    @Test("Custom view registration overrides existing tag and updates contextSpecificModifiers flag")
    func customViewOverrideAndContextSpecificFlagUpdate() {
        let registry = FyreElementRegistry.standard()
        let initialCount = registry.registeredViewCount
        #expect(registry.isContextSpecificModifierView("Button") == false)

        var customInvoked = false
        registry.registerView("Button", contextSpecificModifiers: true) { _ in
            customInvoked = true
            return SwiftUI.EmptyView()
        }

        #expect(registry.registeredViewCount == initialCount)
        #expect(registry.isContextSpecificModifierView("Button") == true)
        #expect(registry.renderView(for: FyreNode(id: 7, kind: .element, tagName: "Button")) != nil)
        #expect(customInvoked == true)

        // Re-registering with contextSpecificModifiers: false removes the tag from the set.
        registry.registerView("Button", contextSpecificModifiers: false) { _ in
            SwiftUI.EmptyView()
        }
        #expect(registry.isContextSpecificModifierView("Button") == false)
    }

    // MARK: - O(1) Modifier Registration, Resolution & Override Precedence

    @Test("standard() resolves built-in view modifiers in O(1) and returns nil for unknown names")
    func builtInViewModifierO1Resolution() {
        let registry = FyreElementRegistry.standard()
        #expect(registry.registeredViewModifierNamesCount > 100)

        #expect(registry.resolveViewModifier(named: "padding", syntax: ModifierCall(name: "padding")) != nil)
        #expect(registry.resolveViewModifier(named: "frame", syntax: ModifierCall(name: "frame")) != nil)
        #expect(registry.resolveViewModifier(named: "bold", syntax: ModifierCall(name: "bold")) != nil)
        let bodyFontArg = ModifierArgument(expression: .member(name: "body"))
        #expect(registry.resolveViewModifier(named: "font", syntax: ModifierCall(name: "font", arguments: [bodyFontArg])) != nil)
        #expect(registry.resolveViewModifier(named: "font", syntax: ModifierCall(name: "font")) == nil)
        #expect(registry.resolveViewModifier(named: "hidden", syntax: ModifierCall(name: "hidden")) != nil)
        #expect(registry.resolveViewModifier(named: "clipped", syntax: ModifierCall(name: "clipped")) != nil)
        #expect(registry.resolveViewModifier(named: "glassEffect", syntax: ModifierCall(name: "glassEffect")) != nil)
        #expect(
            registry.resolveViewModifier(
                named: "glassEffectID",
                syntax: ModifierCall(
                    name: "glassEffectID",
                    arguments: [
                        ModifierArgument(expression: .string("btn")),
                        ModifierArgument(label: "in", expression: .identifier("ns")),
                    ]
                )
            ) != nil
        )
        #expect(
            registry.resolveViewModifier(
                named: "glassEffectUnion",
                syntax: ModifierCall(
                    name: "glassEffectUnion",
                    arguments: [
                        ModifierArgument(label: "id", expression: .string("group")),
                        ModifierArgument(label: "namespace", expression: .identifier("ns")),
                    ]
                )
            ) != nil
        )

        #expect(registry.resolveViewModifier(named: "nonExistentModifier", syntax: ModifierCall(name: "nonExistentModifier")) == nil)
        #expect(registry.resolveViewModifier(named: "Padding", syntax: ModifierCall(name: "Padding")) == nil)
    }

    @Test("standard() resolves built-in text, image, and shape modifiers accurately")
    func builtInTextImageAndShapeModifierResolution() {
        let registry = FyreElementRegistry.standard()

        #expect(registry.resolveTextModifier(named: "bold", syntax: ModifierCall(name: "bold")) != nil)
        #expect(registry.resolveTextModifier(named: "italic", syntax: ModifierCall(name: "italic")) != nil)
        let bodyFontArg = ModifierArgument(expression: .member(name: "body"))
        #expect(registry.resolveTextModifier(named: "font", syntax: ModifierCall(name: "font", arguments: [bodyFontArg])) != nil)
        #expect(registry.resolveTextModifier(named: "underline", syntax: ModifierCall(name: "underline")) != nil)
        #expect(registry.resolveTextModifier(named: "padding", syntax: ModifierCall(name: "padding")) == nil)

        #expect(registry.resolveImageModifier(named: "resizable", syntax: ModifierCall(name: "resizable")) != nil)
        #expect(registry.resolveImageModifier(named: "padding", syntax: ModifierCall(name: "padding")) == nil)

        #expect(registry.resolveShapeModifier(named: "trim", syntax: ModifierCall(name: "trim")) != nil)
        #expect(registry.resolveShapeModifier(named: "fill", syntax: ModifierCall(name: "fill")) != nil)
        #expect(registry.resolveShapeModifier(named: "padding", syntax: ModifierCall(name: "padding")) == nil)
    }

    @Test("Custom view modifier registration overrides earlier registration for the same baseName")
    func customViewModifierRegistrationAndOverridePrecedence() throws {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(CustomTagViewModifierA.self)

        let call = ModifierCall(name: "customAccent")
        let firstResolved = try #require(registry.resolveViewModifier(named: "customAccent", syntax: call))
        let modA = try #require(firstResolved.modifier as? CustomTagViewModifierA)
        #expect(modA.tag == "A")

        // Register override B for the same baseName; B must take precedence.
        registry.registerViewModifier(CustomTagViewModifierB.self)
        let secondResolved = try #require(registry.resolveViewModifier(named: "customAccent", syntax: call))
        let modB = try #require(secondResolved.modifier as? CustomTagViewModifierB)
        #expect(modB.tag == "B")
    }

    @Test("Modifier resolution falls back to earlier registration when override initializer throws")
    func modifierOverrideFallsBackWhenLaterFactoryThrows() throws {
        let registry = FyreElementRegistry()
        registry.registerViewModifier(FallbackViewModifier.self)
        registry.registerViewModifier(StrictOverrideViewModifier.self)

        // With an argument, StrictOverrideViewModifier succeeds and wins.
        let arg = ModifierArgument(expression: .integer(1))
        let callWithArg = ModifierCall(name: "strictMod", arguments: [arg])
        let strictResolved = try #require(registry.resolveViewModifier(named: "strictMod", syntax: callWithArg))
        #expect((strictResolved.modifier as? StrictOverrideViewModifier)?.matchedStrict == true)

        // With no arguments, StrictOverrideViewModifier throws and resolution falls back to FallbackViewModifier.
        let emptyCall = ModifierCall(name: "strictMod")
        let fallbackResolved = try #require(registry.resolveViewModifier(named: "strictMod", syntax: emptyCall))
        #expect((fallbackResolved.modifier as? FallbackViewModifier)?.isFallback == true)

        // When both base and override throw, resolveViewModifierWithDiagnostic reports the override's error.
        registry.registerViewModifier(ThrowingBaseViewModifier.self)
        registry.registerViewModifier(ThrowingOverrideViewModifier.self)
        let diagResult = registry.resolveViewModifierWithDiagnostic(
            named: "dualThrowMod",
            syntax: ModifierCall(name: "dualThrowMod")
        )
        #expect(diagResult.modifier == nil)
        #expect(diagResult.lastError is RegistryOverrideError)
    }

    @Test("Custom text, image, and shape modifier registration and override precedence")
    func customTextImageAndShapeModifierRegistrationAndOverride() throws {
        let registry = FyreElementRegistry()

        registry.registerTextModifier(CustomTextModifierA.self)
        registry.registerTextModifier(CustomTextModifierB.self)
        let resolvedText = try #require(
            registry.resolveTextModifier(named: "customTextMod", syntax: ModifierCall(name: "customTextMod"))
        )
        _ = resolvedText.textBody(content: SwiftUI.Text("Hello"))

        registry.registerImageModifier(CustomImageModifierA.self)
        let resolvedImage = try #require(
            registry.resolveImageModifier(named: "customImageMod", syntax: ModifierCall(name: "customImageMod"))
        )
        _ = resolvedImage.imageBody(content: SwiftUI.Image(systemName: "star"))

        registry.registerShapeModifier(CustomShapeModifierA.self)
        let resolvedShape = try #require(
            registry.resolveShapeModifier(named: "customShapeMod", syntax: ModifierCall(name: "customShapeMod"))
        )
        if case .shape = resolvedShape.shapeBody(content: SwiftUI.Circle()) {
            // Expected shape-preserving result
        } else {
            Issue.record("Expected .shape result from CustomShapeModifierA")
        }
    }

    // MARK: - Native Functions

    @Test("Native function registration and invocation passes session, node, and argumentJSON")
    func nativeFunctionRegistrationAndInvocation() async throws {
        let registry = FyreElementRegistry()
        var capturedNodeID: FyreNodeID?
        var capturedArg: String?

        registry.registerFunction("scrollToTop") { session, node, argJSON in
            capturedNodeID = node.id
            capturedArg = argJSON
            return #"{"tab":\#(session.id),"ok":true}"#
        }

        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: registry)
        let session = try await engine.openTab()
        let node = FyreNode(id: 55, kind: .element, tagName: "ScrollView")

        let output = await registry.invokeFunction(
            "scrollToTop",
            session: session,
            node: node,
            argumentJSON: #"{"animated":true}"#
        )

        #expect(capturedNodeID == 55)
        #expect(capturedArg == #"{"animated":true}"#)
        #expect(output == #"{"tab":\#(session.id),"ok":true}"#)

        let nilArgOutput = await registry.invokeFunction(
            "scrollToTop",
            session: session,
            node: node,
            argumentJSON: nil
        )
        #expect(capturedArg == nil)
        #expect(nilArgOutput != nil)

        await engine.shutdown()
    }

    @Test("Native function override replaces handler and unregistered lookup returns nil")
    func nativeFunctionOverrideAndUnregisteredFallback() async throws {
        let registry = FyreElementRegistry()
        registry.registerFunction("measure") { _, _, _ in "v1" }
        registry.registerFunction("measure") { _, _, _ in "v2" }

        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: registry)
        let session = try await engine.openTab()
        let node = FyreNode(id: 1, kind: .element, tagName: "VStack")

        let result = await registry.invokeFunction("measure", session: session, node: node, argumentJSON: nil)
        #expect(result == "v2")

        let missing = await registry.invokeFunction("doesNotExist", session: session, node: node, argumentJSON: nil)
        #expect(missing == nil)

        await engine.shutdown()
    }

    // MARK: - Capabilities

    @Test("Capability registration, lookup, allCapabilities, and unregistration")
    func capabilityRegistrationLookupAndUnregistration() throws {
        let registry = FyreElementRegistry()
        #expect(registry.allCapabilities.isEmpty)
        #expect(registry.capability(for: "haptics") == nil)

        let haptics = RegistryMockCapability(capabilityID: "haptics", version: 1)
        let clipboard = RegistryMockCapability(capabilityID: "clipboard", version: 1)

        registry.registerCapability(haptics)
        registry.registerCapability(clipboard)

        #expect(registry.allCapabilities.count == 2)
        let lookedUp = try #require(registry.capability(for: "haptics") as? RegistryMockCapability)
        #expect(lookedUp.version == 1)

        registry.unregisterCapability(id: "haptics")
        #expect(registry.capability(for: "haptics") == nil)
        #expect(registry.allCapabilities.count == 1)
        #expect(registry.capability(for: "clipboard") != nil)
    }

    @Test("Registering capability with duplicate ID replaces previous provider without duplication")
    func capabilityOverrideReplacesExistingProvider() throws {
        let registry = FyreElementRegistry()
        registry.registerCapability(RegistryMockCapability(capabilityID: "share", version: 1))
        registry.registerCapability(RegistryMockCapability(capabilityID: "share", version: 2))

        #expect(registry.allCapabilities.count == 1)
        let resolved = try #require(registry.capability(for: "share") as? RegistryMockCapability)
        #expect(resolved.version == 2)
    }

    @Test("Empty FyreElementRegistry initializes with zero registrations and safe nil lookups")
    func emptyRegistryStartsClean() {
        let registry = FyreElementRegistry()
        #expect(registry.registeredViewCount == 0)
        #expect(registry.registeredViewModifierNamesCount == 0)
        #expect(registry.allCapabilities.isEmpty)
        #expect(registry.hasView(for: "VStack") == false)
        #expect(registry.isContextSpecificModifierView("Text") == false)
        #expect(registry.renderView(for: FyreNode(id: 1, kind: .element, tagName: "VStack")) == nil)
        #expect(registry.resolveViewModifier(named: "padding", syntax: ModifierCall(name: "padding")) == nil)
        #expect(registry.resolveTextModifier(named: "bold", syntax: ModifierCall(name: "bold")) == nil)
        #expect(registry.resolveImageModifier(named: "resizable", syntax: ModifierCall(name: "resizable")) == nil)
        #expect(registry.resolveShapeModifier(named: "fill", syntax: ModifierCall(name: "fill")) == nil)
    }

    @Test("renderViewResult distinguishes .rendered, .failedFallback, and .unknown")
    func renderViewResultDistinguishesOutcomes() {
        let registry = FyreElementRegistry()
        registry.registerView("Healthy") { _ in SwiftUI.Text("OK") }
        registry.registerThrowingView("Broken") { _ in throw RegistryTestError() }

        let healthyResult = registry.renderViewResult(for: FyreNode(id: 1, kind: .element, tagName: "Healthy"))
        if case .rendered = healthyResult {
            // Expected
        } else {
            Issue.record("Expected .rendered for Healthy")
        }

        var errorCaptured = false
        let brokenResult = registry.renderViewResult(for: FyreNode(id: 2, kind: .element, tagName: "Broken")) { _ in
            errorCaptured = true
        }
        #expect(errorCaptured == true)
        if case .failedFallback = brokenResult {
            // Expected
        } else {
            Issue.record("Expected .failedFallback for throwing Broken builder")
        }

        let unknownResult = registry.renderViewResult(for: FyreNode(id: 3, kind: .element, tagName: "Missing"))
        if case .unknown = unknownResult {
            // Expected
        } else {
            Issue.record("Expected .unknown for unregistered tag")
        }
    }

    @Test("suggestedViewTag resolves case mismatches in O(1) via lowercased index and returns nil for exact-case tags")
    func suggestedViewTagUsesLowercasedIndex() {
        let registry = FyreElementRegistry.standard()
        #expect(registry.suggestedViewTag(for: "vstack") == "VStack")
        #expect(registry.suggestedViewTag(for: "NAVIGATIONSTACK") == "NavigationStack")
        #expect(registry.suggestedViewTag(for: "textfield") == "TextField")
        #expect(registry.suggestedViewTag(for: "VStack") == nil)
        #expect(registry.suggestedViewTag(for: "CompletelyUnknownTag") == nil)
    }

    @Test("modifierGeneration increments on registration and re-registering same type deduplicates while keeping latest precedence")
    func modifierGenerationAndSameTypeDeduplication() throws {
        let registry = FyreElementRegistry()
        #expect(registry.modifierGeneration == 0)

        registry.registerViewModifier(CustomTagViewModifierA.self)
        #expect(registry.modifierGeneration == 1)

        registry.registerViewModifier(CustomTagViewModifierB.self)
        #expect(registry.modifierGeneration == 2)

        // Re-registering A moves A to top precedence without accumulating duplicates.
        registry.registerViewModifier(CustomTagViewModifierA.self)
        #expect(registry.modifierGeneration == 3)

        let call = ModifierCall(name: "customAccent")
        let resolved = try #require(registry.resolveViewModifier(named: "customAccent", syntax: call))
        #expect((resolved.modifier as? CustomTagViewModifierA)?.tag == "A")

        registry.registerTextModifier(CustomTextModifierA.self)
        registry.registerImageModifier(CustomImageModifierA.self)
        registry.registerShapeModifier(CustomShapeModifierA.self)
        #expect(registry.modifierGeneration == 6)
    }
}
