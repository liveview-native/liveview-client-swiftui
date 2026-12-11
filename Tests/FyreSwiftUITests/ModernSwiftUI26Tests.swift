import Foundation
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

@Suite("Modern SwiftUI 26 APIs Tests", .serialized)
@MainActor
struct ModernSwiftUI26Tests {

    // MARK: - Helpers

    private func parseSingleViewModifier(_ source: String) -> (any RuntimeViewModifier)? {
        let parsed = ModifierParser.parseStatic(source)
        guard parsed.issues.isEmpty, parsed.modifiers.count == 1 else {
            return nil
        }
        return parsed.modifiers[0].viewModifier?.modifier
    }

    private func waitForCondition(
        timeoutAttempts: Int = 200,
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        for attempt in 0..<timeoutAttempts {
            if condition() { return true }
            await Task.yield()
            if attempt >= 20 {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        return condition()
    }

    private func findNode(in root: FyreNode?, explicitID: String) -> FyreNode? {
        guard let root else { return nil }
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            if current.explicitID == explicitID {
                return current
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    /// Hosts a SwiftUI view inside a real offscreen `NSWindow` + `NSHostingView` on macOS
    /// (avoiding `ImageRenderer`'s AppKit `NSTabView` update-cycle bug) and verifies layout succeeds.
    private func hostAndLayout<V: View>(_ view: V, width: CGFloat = 480, height: CGFloat = 320) async {
        #if os(macOS)
        _ = NSApplication.shared
        let hosting = NSHostingView(rootView: view.frame(width: width, height: height))
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: width, height: height),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderFront(nil)
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        await Task.yield()
        #expect(hosting.fittingSize.width >= 0)
        #expect(hosting.fittingSize.height >= 0)
        window.contentView = nil
        window.orderOut(nil)
        #else
        let renderer = ImageRenderer(content: view.frame(width: width, height: height))
        #expect(renderer.cgImage != nil)
        #endif
    }

    // MARK: - 1. Liquid Glass: GlassEffectModifier

    @Test("GlassEffectModifier parses default, .regular, .clear, .identity, qualified Glass.*, chained .tint/.interactive, and in: shapes")
    func glassEffectModifierParsesAllVariants() throws {
        // Default: glassEffect()
        let defaultMod = try #require(parseSingleViewModifier("glassEffect()") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: let shape) = defaultMod {
            #expect(spec.base == .regular)
            #expect(spec.transforms.isEmpty)
            #expect(spec.tintColor == nil)
            #expect(spec.isInteractive == false)
            #expect(shape == nil)
        }

        // .clear
        let clearMod = try #require(parseSingleViewModifier("glassEffect(.clear)") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: let shape) = clearMod {
            #expect(spec.base == .clear)
            #expect(spec.transforms.isEmpty)
            #expect(shape == nil)
        }

        // .identity
        let identityMod = try #require(parseSingleViewModifier("glassEffect(.identity)") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: let shape) = identityMod {
            #expect(spec.base == .identity)
            #expect(shape == nil)
        }

        // Qualified Glass.regular and SwiftUI.Glass.clear
        let qualifiedMod = try #require(parseSingleViewModifier("glassEffect(Glass.regular)") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: _) = qualifiedMod {
            #expect(spec.base == .regular)
        }
        let swiftUIQualifiedMod = try #require(parseSingleViewModifier("glassEffect(SwiftUI.Glass.clear)") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: _) = swiftUIQualifiedMod {
            #expect(spec.base == .clear)
        }

        // Chained .regular.tint(.blue).interactive()
        let chainedMod = try #require(
            parseSingleViewModifier("glassEffect(.regular.tint(.blue).interactive())") as? GlassEffectModifier
        )
        if case .glassEffect(let spec, in: let shape) = chainedMod {
            #expect(spec.base == .regular)
            #expect(spec.transforms == [.tint(.blue), .interactive(true)])
            #expect(spec.tintColor == .blue)
            #expect(spec.isInteractive == true)
            #expect(shape == nil)
        }

        // Chained with explicit Bool and nil tint + in: .capsule / .circle / .rect(cornerRadius: 16)
        let interactiveFalseMod = try #require(
            parseSingleViewModifier("glassEffect(.clear.interactive(false).tint(nil), in: .capsule)") as? GlassEffectModifier
        )
        if case .glassEffect(let spec, in: let shape) = interactiveFalseMod {
            #expect(spec.base == .clear)
            #expect(spec.transforms == [.interactive(false), .tint(nil)])
            #expect(spec.tintColor == nil)
            #expect(spec.isInteractive == false)
            #expect(shape != nil)
        }

        let inOnlyMod = try #require(parseSingleViewModifier("glassEffect(in: .circle)") as? GlassEffectModifier)
        if case .glassEffect(let spec, in: let shape) = inOnlyMod {
            #expect(spec.base == .regular)
            #expect(shape != nil)
        }

        let rectShapeMod = try #require(
            parseSingleViewModifier("glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 16))") as? GlassEffectModifier
        )
        if case .glassEffect(let spec, in: let shape) = rectShapeMod {
            #expect(spec.base == .regular)
            #expect(spec.tintColor == .blue)
            #expect(spec.isInteractive == true)
            #expect(shape != nil)
        }

        // Verify fallbackBody renders cleanly for both .regular (material) and .identity (passthrough).
        let regularFallback = ImageRenderer(
            content: rectShapeMod.fallbackBody(
                content: SwiftUI.Text("Glass"),
                spec: GlassEffectModifier.Spec(base: .regular, transforms: [.tint(.blue), .interactive(true)]),
                shape: AnyShape(RoundedRectangle(cornerRadius: 16))
            )
            .padding()
        )
        #expect(regularFallback.cgImage != nil)

        let identityFallback = ImageRenderer(
            content: identityMod.fallbackBody(
                content: SwiftUI.Text("Identity"),
                spec: GlassEffectModifier.Spec(base: .identity),
                shape: nil
            )
            .padding()
        )
        #expect(identityFallback.cgImage != nil)
    }

    @Test("GlassEffectModifier rejects unknown variants, unrelated base types, and invalid shapes")
    func glassEffectModifierRejectsInvalidSyntax() {
        #expect(parseSingleViewModifier("glassEffect(.bogus)") == nil)
        #expect(parseSingleViewModifier("glassEffect(Color.regular)") == nil)
        #expect(parseSingleViewModifier("glassEffect(.regular.unknown())") == nil)
        #expect(parseSingleViewModifier("glassEffect(.regular, in: .bogus)") == nil)
        #expect(parseSingleViewModifier("glassEffect(unknown: .regular)") == nil)
    }

    // MARK: - 2. Liquid Glass: GlassEffectIDModifier, GlassEffectUnionModifier, GlassEffectContainer

    @Test("GlassEffectIDModifier parses string, numeric, identifier, and nil IDs with identifier or string namespace")
    func glassEffectIDModifierParsesVariants() throws {
        let stringNS = try #require(
            parseSingleViewModifier(#"glassEffectID("hero", in: glassNS)"#) as? GlassEffectIDModifier
        )
        if case .glassEffectID(let id, let ns) = stringNS {
            #expect(id == AnyHashableSendable("hero"))
            #expect(ns == "glassNS")
        }

        let intAndStringNS = try #require(
            parseSingleViewModifier(#"glassEffectID(42, in: "glassNS")"#) as? GlassEffectIDModifier
        )
        if case .glassEffectID(let id, let ns) = intAndStringNS {
            #expect(id == AnyHashableSendable(42))
            #expect(ns == "glassNS")
        }

        let nilID = try #require(
            parseSingleViewModifier("glassEffectID(nil, in: glassNS)") as? GlassEffectIDModifier
        )
        if case .glassEffectID(let id, let ns) = nilID {
            #expect(id == nil)
            #expect(ns == "glassNS")
        }

        // Missing id or missing/invalid in: must fail.
        #expect(parseSingleViewModifier("glassEffectID(in: glassNS)") == nil)
        #expect(parseSingleViewModifier(#"glassEffectID("hero")"#) == nil)
        #expect(parseSingleViewModifier(#"glassEffectID("hero", in: 123)"#) == nil)
    }

    @Test("GlassEffectUnionModifier parses id and namespace variants and rejects invalid arguments")
    func glassEffectUnionModifierParsesVariants() throws {
        let unionMod = try #require(
            parseSingleViewModifier(#"glassEffectUnion(id: "controls", namespace: glassNS)"#) as? GlassEffectUnionModifier
        )
        if case .glassEffectUnion(let id, let ns) = unionMod {
            #expect(id == AnyHashableSendable("controls"))
            #expect(ns == "glassNS")
        }

        let nilIDUnion = try #require(
            parseSingleViewModifier(#"glassEffectUnion(id: nil, namespace: "glassNS")"#) as? GlassEffectUnionModifier
        )
        if case .glassEffectUnion(let id, let ns) = nilIDUnion {
            #expect(id == nil)
            #expect(ns == "glassNS")
        }

        let intIDUnion = try #require(
            parseSingleViewModifier("glassEffectUnion(id: 7, namespace: glassNS)") as? GlassEffectUnionModifier
        )
        if case .glassEffectUnion(let id, let ns) = intIDUnion {
            #expect(id == AnyHashableSendable(7))
            #expect(ns == "glassNS")
        }

        // Missing or invalid namespace must fail.
        #expect(parseSingleViewModifier(#"glassEffectUnion(id: "controls")"#) == nil)
        #expect(parseSingleViewModifier(#"glassEffectUnion(id: "controls", namespace: 99)"#) == nil)
        #expect(parseSingleViewModifier(#"glassEffectUnion("controls", namespace: glassNS)"#) == nil)
    }

    @Test("GlassEffectContainer parses spacing and renders children with glassEffect, glassEffectID, and glassEffectUnion")
    func glassEffectContainerAndModifiersRenderEndToEnd() async throws {
        let validSpacingNode = FyreNode(id: 1, kind: .element, tagName: "GlassEffectContainer", attributes: ["spacing": "24"])
        #expect(GlassEffectContainer.resolvedSpacing(for: validSpacingNode) == 24)

        let zeroSpacingNode = FyreNode(id: 2, kind: .element, tagName: "GlassEffectContainer", attributes: ["spacing": "0"])
        #expect(GlassEffectContainer.resolvedSpacing(for: zeroSpacingNode) == 0)

        let negativeSpacingNode = FyreNode(id: 3, kind: .element, tagName: "GlassEffectContainer", attributes: ["spacing": "-8"])
        #expect(GlassEffectContainer.resolvedSpacing(for: negativeSpacingNode) == nil)

        let invalidSpacingNode = FyreNode(id: 4, kind: .element, tagName: "GlassEffectContainer", attributes: ["spacing": "wide"])
        #expect(GlassEffectContainer.resolvedSpacing(for: invalidSpacingNode) == nil)

        let vml = """
        <NamespaceContext id="glassNS">
            <GlassEffectContainer spacing="20">
                <HStack spacing="12">
                    <Text style='padding(12).glassEffect(.regular.tint(.blue).interactive(), in: .capsule).glassEffectID("play", in: glassNS).glassEffectUnion(id: "bar", namespace: glassNS)'>Play</Text>
                    <Text style='padding(12).glassEffect(.clear, in: .circle).glassEffectID("pause", in: glassNS).glassEffectUnion(id: "bar", namespace: glassNS)'>Pause</Text>
                    <Text style="padding(12).glassEffect(.identity)">Plain</Text>
                </HStack>
            </GlassEffectContainer>
        </NamespaceContext>
        """

        let host = LocalVMLMockHost()
        host.registerRoute("/glass", vml: vml)
        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/glass"))
        let session = try await engine.openTab(url: url)
        #expect(await waitForCondition { session.store.root != nil } == true)

        let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 320, height: 120))
        #expect(renderer.cgImage != nil)

        await engine.shutdown()
    }

    // MARK: - 3. Modern Tab, TabSection, and AnyTabViewStyle

    @Test("TabView resolves direct <Tab>, role='search', and nested <TabSection> tabs while preserving legacy compatibility")
    func tabViewTabAndTabSectionResolution() async throws {
        let homeTab = FyreNode(
            id: 101,
            kind: .element,
            tagName: "Tab",
            attributes: ["title": "Home", "systemImage": "house", "value": "home"],
            children: [FyreNode(id: 102, kind: .element, tagName: "Text", children: [FyreNode(id: 103, kind: .text, textValue: "Home Screen")])]
        )
        let albumsTab = FyreNode(
            id: 104,
            kind: .element,
            tagName: "Tab",
            attributes: ["title": "Albums", "systemImage": "square.stack", "value": "albums"],
            children: [FyreNode(id: 105, kind: .element, tagName: "Text", children: [FyreNode(id: 106, kind: .text, textValue: "Albums")])]
        )
        let artistsTab = FyreNode(
            id: 107,
            kind: .element,
            tagName: "Tab",
            attributes: ["title": "Artists", "systemImage": "music.mic", "value": "artists"],
            children: [FyreNode(id: 108, kind: .element, tagName: "Text", children: [FyreNode(id: 109, kind: .text, textValue: "Artists")])]
        )
        let librarySection = FyreNode(
            id: 110,
            kind: .element,
            tagName: "TabSection",
            attributes: ["header": "Library"],
            children: [albumsTab, artistsTab]
        )
        let searchTab = FyreNode(
            id: 111,
            kind: .element,
            tagName: "Tab",
            attributes: ["value": "search", "role": "search"],
            children: [FyreNode(id: 112, kind: .element, tagName: "Text", children: [FyreNode(id: 113, kind: .text, textValue: "Search")])]
        )

        let tabViewNode = FyreNode(
            id: 100,
            kind: .element,
            tagName: "TabView",
            attributes: ["selection": "albums"],
            children: [homeTab, librarySection, searchTab]
        )

        let entries = TabView.resolveTabEntries(in: tabViewNode)
        #expect(entries.map(\.id) == [101, 110, 111])

        let sectionTabs = TabView.resolveSectionTabNodes(in: librarySection)
        #expect(sectionTabs.map(\.id) == [104, 107])

        let flattenedTabs = TabView.resolveTabNodes(in: tabViewNode)
        #expect(flattenedTabs.map(\.id) == [101, 104, 107, 111])
        #expect(flattenedTabs.map { TabView.tabValue(for: $0) } == ["home", "albums", "artists", "search"])

        #expect(TabView.tabSectionHeader(for: librarySection) == "Library")
        #expect(TabView.tabRole(for: searchTab) == .search)
        #expect(TabView.tabRole(for: homeTab) == nil)
        #expect(TabView.authoritativeSelection(for: tabViewNode) == "albums")

        // Selection round-trip through FyreEngine / LocalVMLMockHost
        let vml = """
        <TabView id="main-tabs" selection="albums" style="tabViewStyle(.sidebarAdaptable)">
            <Tab title="Home" systemImage="house" value="home">
                <Text>Home Content</Text>
            </Tab>
            <TabSection header="Library">
                <Tab title="Albums" systemImage="square.stack" value="albums">
                    <Text>Albums Content</Text>
                </Tab>
                <Tab value="artists">
                    <Label template="label" title="Artists" systemImage="music.mic" />
                    <Text>Artists Content</Text>
                </Tab>
            </TabSection>
            <Tab value="search" role="search">
                <Text>Search Content</Text>
            </Tab>
        </TabView>
        """

        let host = LocalVMLMockHost()
        host.registerRoute("/tabs", vml: vml)
        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/tabs"))
        let session = try await engine.openTab(url: url)
        #expect(await waitForCondition { session.store.root != nil } == true)

        let mountedTabView = try #require(findNode(in: session.store.root, explicitID: "main-tabs"))
        #expect(TabView.authoritativeSelection(for: mountedTabView) == "albums")
        #expect(TabView.resolveTabNodes(in: mountedTabView).map { TabView.tabValue(for: $0) } == ["home", "albums", "artists", "search"])

        // Simulate user switching selection to the search tab.
        session.editControl(mountedTabView.id, state: .selection(values: ["search"]))
        #expect(TabView.authoritativeSelection(for: mountedTabView) == "search")

        // Switch selection to a tab inside TabSection.
        session.editControl(mountedTabView.id, state: .selection(values: ["artists"]))
        #expect(TabView.authoritativeSelection(for: mountedTabView) == "artists")

        await hostAndLayout(FyreView(session: session), width: 480, height: 320)

        // Backwards compatibility: legacy TabView with plain children (no <Tab>/<TabSection>)
        let legacyVML = """
        <TabView id="legacy-tabs" selection="second">
            <Text id="legacy-first" value="first">First</Text>
            <Text id="legacy-second" value="second">Second</Text>
        </TabView>
        """
        host.registerRoute("/legacy-tabs", vml: legacyVML)
        let legacyURL = try #require(URL(string: "https://fyre.local/legacy-tabs"))
        let legacySession = try await engine.openTab(url: legacyURL)
        #expect(await waitForCondition { legacySession.store.root != nil } == true)

        let legacyNode = try #require(findNode(in: legacySession.store.root, explicitID: "legacy-tabs"))
        #expect(TabView.resolveTabEntries(in: legacyNode).isEmpty)
        #expect(TabView.resolveTabNodes(in: legacyNode).isEmpty)
        #expect(TabView.authoritativeSelection(for: legacyNode) == "second")
        await hostAndLayout(FyreView(session: legacySession), width: 320, height: 200)

        await engine.shutdown()
    }

    @Test("AnyTabViewStyle parses implicit members, qualified TabViewStyle.* members, and concrete style initializers")
    func anyTabViewStyleParsesAllForms() async throws {
        func parseStyle(_ expr: String) -> AnyTabViewStyle? {
            guard let mod = parseSingleViewModifier("tabViewStyle(\(expr))") as? TabViewStyleModifier else {
                return nil
            }
            switch mod {
            case .tabViewStyle(let style):
                return style
            }
        }

        // Implicit member syntax
        let autoImplicit = try #require(parseStyle(".automatic"))
        let sidebarImplicit = try #require(parseStyle(".sidebarAdaptable"))
        let pageImplicit = try #require(parseStyle(".page"))
        let tabBarOnlyImplicit = try #require(parseStyle(".tabBarOnly"))
        let verticalPageImplicit = try #require(parseStyle(".verticalPage"))
        let groupedImplicit = try #require(parseStyle(".grouped"))

        // Qualified TabViewStyle.* and SwiftUI.TabViewStyle.* member syntax
        #expect(parseStyle("TabViewStyle.automatic") == autoImplicit)
        #expect(parseStyle("SwiftUI.TabViewStyle.automatic") == autoImplicit)
        #expect(parseStyle("TabViewStyle.sidebarAdaptable") == sidebarImplicit)
        #expect(parseStyle("SwiftUI.TabViewStyle.sidebarAdaptable") == sidebarImplicit)
        #expect(parseStyle("SidebarAdaptableTabViewStyle.sidebarAdaptable") == sidebarImplicit)
        #expect(parseStyle("TabViewStyle.page") == pageImplicit)
        #expect(parseStyle("PageTabViewStyle.page") == pageImplicit)
        #expect(parseStyle("TabViewStyle.tabBarOnly") == tabBarOnlyImplicit)
        #expect(parseStyle("TabViewStyle.verticalPage") == verticalPageImplicit)
        #expect(parseStyle("TabViewStyle.grouped") == groupedImplicit)

        // Concrete style initializers
        #expect(parseStyle("AutomaticTabViewStyle()") == autoImplicit)
        #expect(parseStyle("DefaultTabViewStyle()") == autoImplicit)
        #expect(parseStyle("SwiftUI.DefaultTabViewStyle()") == autoImplicit)
        #expect(parseStyle("SidebarAdaptableTabViewStyle()") == sidebarImplicit)
        #expect(parseStyle("SwiftUI.SidebarAdaptableTabViewStyle()") == sidebarImplicit)
        #expect(parseStyle("PageTabViewStyle()") == pageImplicit)
        #expect(parseStyle("TabBarOnlyTabViewStyle()") == tabBarOnlyImplicit)
        #expect(parseStyle("VerticalPageTabViewStyle()") == verticalPageImplicit)
        #expect(parseStyle("GroupedTabViewStyle()") == groupedImplicit)

        // Page indexDisplayMode arguments
        let pageAlways = try #require(parseStyle(".page(indexDisplayMode: .always)"))
        #expect(parseStyle("TabViewStyle.page(indexDisplayMode: .always)") == pageAlways)
        #expect(parseStyle("PageTabViewStyle(indexDisplayMode: .always)") == pageAlways)
        #expect(parseStyle("PageTabViewStyle(indexDisplayMode: PageTabViewStyle.IndexDisplayMode.always)") == pageAlways)
        #expect(pageAlways != pageImplicit)

        // Invalid bases & arguments must be rejected
        #expect(parseStyle("Color.sidebarAdaptable") == nil)
        #expect(parseStyle("PageTabViewStyle.sidebarAdaptable") == nil)
        #expect(parseStyle("SidebarAdaptableTabViewStyle(extra: 1)") == nil)
        #expect(parseStyle("PageTabViewStyle(indexDisplayMode: .invalid)") == nil)
        #expect(parseStyle(".nonExistentStyle") == nil)

        // Applying every parsed style to a view compiles and renders cleanly without warnings/crashes
        for style in [autoImplicit, sidebarImplicit, pageImplicit, pageAlways, tabBarOnlyImplicit, verticalPageImplicit, groupedImplicit] {
            let styledView = SwiftUI.TabView {
                SwiftUI.Text("Tab 1")
            }
            .tabViewStyle(style)
            await hostAndLayout(styledView, width: 240, height: 160)
        }
    }

    // MARK: - 4. Rich TextEditor (Markdown <-> AttributedString)

    @Test("TextEditor detects rich mode via rich='true' or format='markdown' and defaults to plain mode")
    func textEditorRichModeDetection() {
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 1, kind: .element, tagName: "TextEditor")) == false)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 2, kind: .element, tagName: "TextEditor", attributes: ["value": "plain"])) == false)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 3, kind: .element, tagName: "TextEditor", attributes: ["rich": "true"])) == true)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 4, kind: .element, tagName: "TextEditor", attributes: ["rich": ""])) == true)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 5, kind: .element, tagName: "TextEditor", attributes: ["rich": "false"])) == false)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 6, kind: .element, tagName: "TextEditor", attributes: ["format": "markdown"])) == true)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 7, kind: .element, tagName: "TextEditor", attributes: ["format": " MARKDOWN "])) == true)
        #expect(TextEditor.isRichTextMode(for: FyreNode(id: 8, kind: .element, tagName: "TextEditor", attributes: ["format": "plain"])) == false)
    }

    @Test("Rich TextEditor Markdown <-> AttributedString round-trips bold, italic, code, strikethrough, links, and newlines")
    func textEditorMarkdownAttributedStringRoundTrip() throws {
        // Core requirement example: "**Hello** *Fyre*"
        let sample = "**Hello** *Fyre*"
        let attributed = TextEditor.attributedString(fromMarkdown: sample)
        #expect(String(attributed.characters) == "Hello Fyre")

        let runs = Array(attributed.runs)
        #expect(runs.count == 3)
        #expect(String(attributed[runs[0].range].characters) == "Hello")
        #expect(runs[0].inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
        #expect(String(attributed[runs[1].range].characters) == " ")
        #expect(String(attributed[runs[2].range].characters) == "Fyre")
        #expect(runs[2].inlinePresentationIntent?.contains(.emphasized) == true)

        #expect(TextEditor.markdown(from: attributed) == sample)

        // Additional Markdown constructs
        let roundTripCases = [
            "",
            "Plain notes without formatting",
            "***BoldItalic***",
            "~~removed~~ and `let x = 1`",
            "Visit [Fyre](https://fyre.dev) now",
            "Line 1\n\n**Line 2**\n*Line 3*",
        ]
        for markdown in roundTripCases {
            let parsed = TextEditor.attributedString(fromMarkdown: markdown)
            #expect(TextEditor.markdown(from: parsed) == markdown)
        }

        // Coalescing adjacent runs with identical Markdown formatting + trailing whitespace outside delimiters
        var coalesced = AttributedString("He")
        coalesced.inlinePresentationIntent = .stronglyEmphasized
        var secondHalf = AttributedString("llo ")
        secondHalf.inlinePresentationIntent = .stronglyEmphasized
        secondHalf.foregroundColor = .red // Non-Markdown attribute splits runs in SwiftUI TextEditor
        coalesced.append(secondHalf)
        #expect(TextEditor.markdown(from: coalesced) == "**Hello** ")

        // SwiftUI strikethroughStyle attribute serializes to ~~...~~
        var struck = AttributedString("deprecated")
        struck.strikethroughStyle = .single
        #expect(TextEditor.markdown(from: struck) == "~~deprecated~~")
    }

    @Test("Rich and plain TextEditor nodes mount, render, and sync FyreControlState.text cleanly")
    func textEditorRichAndPlainSessionRoundTrip() async throws {
        let vml = """
        <VStack>
            <TextEditor id="rich-editor" rich="true" value="**Hello** *Fyre*" />
            <TextEditor id="md-editor" format="markdown" value="Draft `code`" />
            <TextEditor id="plain-editor" value="Plain fallback" />
        </VStack>
        """

        let host = LocalVMLMockHost()
        host.registerRoute("/editor", vml: vml)
        let engine = FyreEngine(host: host, registry: .standard())
        let url = try #require(URL(string: "https://fyre.local/editor"))
        let session = try await engine.openTab(url: url)
        #expect(await waitForCondition { session.store.root != nil } == true)

        let richNode = try #require(findNode(in: session.store.root, explicitID: "rich-editor"))
        let mdNode = try #require(findNode(in: session.store.root, explicitID: "md-editor"))
        let plainNode = try #require(findNode(in: session.store.root, explicitID: "plain-editor"))

        #expect(TextEditor.isRichTextMode(for: richNode) == true)
        #expect(TextEditor.isRichTextMode(for: mdNode) == true)
        #expect(TextEditor.isRichTextMode(for: plainNode) == false)
        #expect(TextEditor.resolveText(for: richNode) == "**Hello** *Fyre*")
        #expect(TextEditor.resolveText(for: plainNode) == "Plain fallback")

        // Authoritative controlState.text update round-trips as Markdown single source of truth.
        session.editControl(richNode.id, state: .text(value: "**Updated** *Markdown*"))
        #expect(TextEditor.resolveText(for: richNode) == "**Updated** *Markdown*")
        let updatedAttr = TextEditor.attributedString(fromMarkdown: TextEditor.resolveText(for: richNode))
        #expect(String(updatedAttr.characters) == "Updated Markdown")
        #expect(TextEditor.markdown(from: updatedAttr) == "**Updated** *Markdown*")

        let renderer = ImageRenderer(content: FyreView(session: session).frame(width: 400, height: 320))
        #expect(renderer.cgImage != nil)

        await engine.shutdown()
    }
}
