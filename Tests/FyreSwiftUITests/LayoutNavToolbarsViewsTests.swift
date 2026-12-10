import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

@MainActor
private final class AxisRecorder {
    var values: [String: Axis?] = [:]
}

private struct AxisProbeView: View {
    let onRead: @MainActor (Axis?) -> Void
    @Environment(\.fyreStackAxis) private var axis

    var body: some View {
        let _ = onRead(axis)
        SwiftUI.Color.clear.frame(width: 12, height: 12)
    }
}

@Suite("Layout, Navigation & Toolbars Views Tests", .serialized)
@MainActor
struct LayoutNavToolbarsViewsTests {

    // MARK: - Helper

    private func captureDiagnostics(
        _ body: @MainActor () throws -> Void
    ) async rethrows -> [FyreDiagnosticEvent] {
        try await TestGlobalStateGate.withDiagnosticsIsolation(
            minimumSeverity: .warning,
            resetDeduplication: true
        ) {
            var events: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { events.append($0) }
            defer {
                FyreDiagnostics.removeObserver(token)
            }
            try body()
            await Task.yield()
            await Task.yield()
            return events
        }
    }

    // MARK: - 1. GridItemParseStrategy & LazyVGrid / LazyHGrid

    @Test("GridItemParseStrategy rejects JSON Bool / CFBoolean values instead of coercing to numbers")
    func gridItemRejectsCFBoolean() throws {
        let strategy = GridItemParseStrategy()

        let adaptiveBool = try strategy.parse(#"[{"size": {"adaptive": {"minimum": true}}}]"#)
        #expect(adaptiveBool.isEmpty)

        let fixedBool = try strategy.parse(#"[{"size": {"fixed": true}}, {"size": {"fixed": false}}]"#)
        #expect(fixedBool.isEmpty)

        let flexibleBoolMin = try strategy.parse(#"[{"size": {"flexible": {"minimum": true}}}]"#)
        #expect(flexibleBoolMin.isEmpty)

        let flexibleBoolMax = try strategy.parse(#"[{"size": {"flexible": {"minimum": 40, "maximum": true}}}]"#)
        #expect(flexibleBoolMax.isEmpty)

        let spacingBool = try strategy.parse(#"[{"size": {"fixed": 80}, "spacing": true}]"#)
        #expect(spacingBool.count == 1)
        #expect(spacingBool[0].spacing == nil)
    }

    @Test("GridItemParseStrategy enforces adaptive minimum >= 1.0, finite upper bound, and rejects negative spacing")
    func gridItemAdaptiveFloorAndSpacingSafety() throws {
        let strategy = GridItemParseStrategy()

        // Sub-pixel adaptive minimum is floored to 1.0 (never hangs SwiftUI layout).
        let tinySimple = try strategy.parse("adaptive(0.0001)")
        #expect(tinySimple.count == 1)
        if case .adaptive(let minimum, let maximum) = tinySimple[0].size {
            #expect(minimum >= 1.0)
            #expect(maximum == .infinity)
        } else {
            Issue.record("Expected .adaptive grid item")
        }

        let tinyJSON = try strategy.parse(#"[{"size": {"adaptive": {"minimum": 0.05}}, "spacing": -20}]"#)
        #expect(tinyJSON.count == 1)
        if case .adaptive(let minimum, _) = tinyJSON[0].size {
            #expect(minimum >= 1.0)
        } else {
            Issue.record("Expected .adaptive grid item")
        }
        // Negative spacing must be rejected.
        #expect(tinyJSON[0].spacing == nil)

        // Zero or negative adaptive minimum is rejected outright.
        #expect(try strategy.parse("adaptive(0)").isEmpty)
        #expect(try strategy.parse("adaptive(-12)").isEmpty)

        // Huge finite value is clamped to maxFiniteDimension.
        let hugeJSON = try strategy.parse(#"[{"size": {"adaptive": {"minimum": 999999999}}}]"#)
        #expect(hugeJSON.count == 1)
        if case .adaptive(let minimum, _) = hugeJSON[0].size {
            #expect(minimum.isFinite)
            #expect(minimum <= GridItemParseStrategy.maxFiniteDimension)
        } else {
            Issue.record("Expected .adaptive grid item")
        }

        // Non-negative spacing is preserved.
        let validSpacing = try strategy.parse(#"[{"size": {"adaptive": {"minimum": 60}}, "spacing": 12}]"#)
        #expect(validSpacing.count == 1)
        #expect(validSpacing[0].spacing == 12)
    }

    @Test("GridItemParseStrategy parses commas inside parens, parameter labels, multiline input, and falls back when empty")
    func gridItemSimpleFormatAndFallback() async throws {
        let strategy = GridItemParseStrategy()

        let labeled = try strategy.parse("""
            flexible(minimum: 50, maximum: 150),
            adaptive(minimum: 80),
            fixed(120),
            .flexible
            """)
        #expect(labeled.count == 4)

        if case .flexible(let min0, let max0) = labeled[0].size {
            #expect(min0 == 50)
            #expect(max0 == 150)
        } else {
            Issue.record("Expected labeled .flexible(minimum: 50, maximum: 150)")
        }

        if case .adaptive(let min1, let max1) = labeled[1].size {
            #expect(min1 == 80)
            #expect(max1 == .infinity)
        } else {
            Issue.record("Expected labeled .adaptive(minimum: 80)")
        }

        if case .fixed(let size2) = labeled[2].size {
            #expect(size2 == 120)
        } else {
            Issue.record("Expected .fixed(120)")
        }

        if case .flexible = labeled[3].size {
            // ok
        } else {
            Issue.record("Expected .flexible")
        }

        // Legacy colon syntax remains supported.
        let legacy = try strategy.parse("flexible(40:120), adaptive(60:200)")
        #expect(legacy.count == 2)
        if case .flexible(let minL, let maxL) = legacy[0].size {
            #expect(minL == 40)
            #expect(maxL == 120)
        } else {
            Issue.record("Expected legacy flexible")
        }
        if case .adaptive(let minA, let maxA) = legacy[1].size {
            #expect(minA == 60)
            #expect(maxA == 200)
        } else {
            Issue.record("Expected legacy adaptive")
        }

        // Empty / invalid attribute falls back to single flexible column and emits FYRE-ATTR-001.
        let badNode = FyreNode(
            id: 101,
            kind: .element,
            tagName: "LazyVGrid",
            attributes: ["columns": "[not-valid-json"]
        )
        var resolved: [GridItem] = []
        let events = await captureDiagnostics {
            resolved = GridItemParseStrategy.resolveGridItems(attributeName: "columns", on: badNode, session: nil)
        }
        #expect(resolved.count == 1)
        if case .flexible = resolved[0].size {
            // ok
        } else {
            Issue.record("Expected single .flexible() fallback")
        }
        #expect(events.contains { $0.code == "FYRE-ATTR-001" })

        // Absent attribute falls back silently to single flexible item without emitting diagnostics.
        let absentNode = FyreNode(id: 102, kind: .element, tagName: "LazyHGrid")
        let silentEvents = await captureDiagnostics {
            resolved = GridItemParseStrategy.resolveGridItems(attributeName: "rows", on: absentNode, session: nil)
        }
        #expect(resolved.count == 1)
        let absentNodeEvents = silentEvents.filter { $0.nodeSummary == FyreDiagnostics.describe(absentNode) }
        #expect(absentNodeEvents.isEmpty)
    }

    // MARK: - 2. Toolbars Subsystem & ToolbarModifier

    @Test("ToolbarItemPlacementParseStrategy normalizes tokens and handles cross-platform placements")
    func toolbarItemPlacementParseStrategy() throws {
        let strategy = ToolbarItemPlacementParseStrategy()

        _ = try strategy.parse("  .automatic  ")
        _ = try strategy.parse("primaryAction")
        _ = try strategy.parse(".confirmationAction")
        _ = try strategy.parse("cancellationAction")
        _ = try strategy.parse("destructiveAction")

        #if !os(watchOS)
        _ = try strategy.parse("principal")
        _ = try strategy.parse("navigation")
        _ = try strategy.parse("status")
        #endif

        #if !os(tvOS) && !os(watchOS)
        _ = try strategy.parse("secondaryAction")
        #endif

        #if os(iOS) || os(macOS)
        _ = try strategy.parse(" .keyboard ")
        #endif

        #if !os(macOS)
        _ = try strategy.parse("topBarLeading")
        _ = try strategy.parse("topBarTrailing")
        _ = try strategy.parse("bottomBar")
        _ = try strategy.parse("navigationBarLeading")
        _ = try strategy.parse("navigationBarTrailing")
        #endif

        #if os(visionOS)
        _ = try strategy.parse("bottomOrnament")
        #endif

        #expect(throws: (any Error).self) {
            _ = try strategy.parse("nonExistentPlacement")
        }
    }

    @Test("ToolbarModifier wires FyreToolbarContent, unwraps Group, and CustomizableToolbarItem diagnoses missing id")
    func toolbarModifierAndContentWiring() async throws {
        let parsedStandard = ModifierParser.parseStatic("toolbar(content: actions)")
        #expect(parsedStandard.issues.isEmpty)
        #expect(parsedStandard.modifiers.count == 1)

        let parsedCustom = ModifierParser.parseStatic(#"toolbar(id: "main-toolbar", content: actions)"#)
        #expect(parsedCustom.issues.isEmpty)
        #expect(parsedCustom.modifiers.count == 1)

        // Verify FyreToolbarContent resolves <ToolbarItem>, <ToolbarItemGroup>, <ToolbarTitleMenu>,
        // unwraps transparent <Group>, and filters comments / whitespace text nodes.
        let item1 = FyreNode(
            id: 201,
            kind: .element,
            tagName: "ToolbarItem",
            attributes: ["placement": "primaryAction"],
            children: [FyreNode(id: 202, kind: .element, tagName: "Text", children: [FyreNode(id: 203, kind: .text, textValue: "Save")])]
        )
        let groupItem = FyreNode(
            id: 204,
            kind: .element,
            tagName: "ToolbarItemGroup",
            attributes: ["placement": "automatic"],
            children: [FyreNode(id: 205, kind: .element, tagName: "Text", children: [FyreNode(id: 206, kind: .text, textValue: "A")])]
        )
        let titleMenu = FyreNode(
            id: 207,
            kind: .element,
            tagName: "ToolbarTitleMenu",
            children: [FyreNode(id: 208, kind: .element, tagName: "Text", children: [FyreNode(id: 209, kind: .text, textValue: "Rename")])]
        )
        let wrapperGroup = FyreNode(
            id: 210,
            kind: .element,
            tagName: "Group",
            attributes: ["template": "actions"],
            children: [
                FyreNode(id: 211, kind: .comment, textValue: "ignored comment"),
                FyreNode(id: 212, kind: .text, textValue: "   \n  "),
                item1,
                groupItem,
                titleMenu,
            ]
        )
        let hostNode = FyreNode(
            id: 200,
            kind: .element,
            tagName: "VStack",
            attributes: ["style": "toolbar(content: actions)"],
            children: [wrapperGroup]
        )

        let resolved = FyreToolbarContent.resolveToolbarItems(reference: "actions", node: hostNode, session: nil)
        #expect(resolved.map(\.tagName) == ["ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu"])

        // CustomizableToolbarItem missing explicit id emits FYRE-ATTR-001 diagnostic.
        let missingIDItem = FyreNode(id: 220, kind: .element, tagName: "ToolbarItem")
        var fallbackID = ""
        let events = await captureDiagnostics {
            fallbackID = CustomizableToolbarItem.resolvedItemID(for: missingIDItem, session: nil)
        }
        #expect(fallbackID == "toolbar-item-220")
        #expect(events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("id") })

        // Explicit id produces no diagnostic.
        let explicitIDItem = FyreNode(id: 221, kind: .element, tagName: "ToolbarItem", attributes: ["id": "save-btn"])
        var stableID = ""
        let cleanEvents = await captureDiagnostics {
            stableID = CustomizableToolbarItem.resolvedItemID(for: explicitIDItem, session: nil)
        }
        #expect(stableID == "save-btn")
        let explicitItemEvents = cleanEvents.filter { $0.nodeSummary == FyreDiagnostics.describe(explicitIDItem) }
        #expect(explicitItemEvents.isEmpty)
    }

    // MARK: - 3. LabeledContent Formatting Without Double Style

    @Test("LabeledContent formats value directly without echoing label children or instantiating TextView")
    func labeledContentFormattedWithoutDoubleStyle() throws {
        // Number format
        let numberNode = FyreNode(
            id: 301,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["value": "42.5", "format": "number", "style": "padding(12)"],
            children: [FyreNode(id: 302, kind: .element, tagName: "Text", children: [FyreNode(id: 303, kind: .text, textValue: "Score")])]
        )
        #expect(LabeledContent.resolveFormattedValue(for: numberNode) == .number(42.5))

        // Currency format
        let currencyNode = FyreNode(
            id: 304,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["value": "19.99", "format": "currency", "currencyCode": "USD"],
            children: [FyreNode(id: 305, kind: .element, tagName: "Text", children: [FyreNode(id: 306, kind: .text, textValue: "Price")])]
        )
        #expect(LabeledContent.resolveFormattedValue(for: currencyNode) == .currency(19.99, code: "USD"))

        // Percent format
        let percentNode = FyreNode(
            id: 307,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["value": "0.75", "format": "percent"]
        )
        #expect(LabeledContent.resolveFormattedValue(for: percentNode) == .percent(0.75))

        // URL format
        let urlNode = FyreNode(
            id: 308,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["value": "https://example.com", "format": "url"]
        )
        #expect(LabeledContent.resolveFormattedValue(for: urlNode) == .url(URL(string: "https://example.com")!))

        // Missing value attribute must NOT echo child label text as the value.
        let missingValueNode = FyreNode(
            id: 309,
            kind: .element,
            tagName: "LabeledContent",
            attributes: ["format": "number"],
            children: [FyreNode(id: 310, kind: .element, tagName: "Text", children: [FyreNode(id: 311, kind: .text, textValue: "Label Only")])]
        )
        #expect(LabeledContent.resolveFormattedValue(for: missingValueNode) == .empty)

        // Renders cleanly via NodeView + ImageRenderer with style applied once.
        let registry = FyreElementRegistry.standard()
        let engine = FyreEngine(host: LocalVMLMockHost(), registry: registry)
        let renderer = ImageRenderer(
            content: NodeView(node: numberNode)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 240, height: 60)
        )
        #expect(renderer.cgImage != nil)
    }

    // MARK: - 4. List & Table Selection Clearing, Strict JSON, Row Deduplication & Comments

    @Test("List single selection clears to nil on empty array, validates JSON strictly, and tags rows")
    func listSelectionClearingAndTagging() async {
        // Empty authoritative array [] MUST clear selection to nil instead of preserving stale localSelection.
        let cleared = List.resolveSingleSelection(
            authoritativeValues: [],
            localSelection: "row1",
            hasLocalOverride: false,
            isAttached: true
        )
        #expect(cleared == nil)

        // Detached local override wins when detached.
        let detached = List.resolveSingleSelection(
            authoritativeValues: ["row1"],
            localSelection: "row2",
            hasLocalOverride: true,
            isAttached: false
        )
        #expect(detached == "row2")

        // Explicit selectionMode="single" / allowsMultipleSelection="false" prevents multi-select flip.
        let explicitSingle = FyreNode(
            id: 401,
            kind: .element,
            tagName: "List",
            attributes: ["selectionMode": "single", "selection": #"["a","b"]"#],
            controlState: .selection(values: ["a", "b"])
        )
        #expect(List.resolvedAllowsMultipleSelection(for: explicitSingle, latchedMultiSelect: false) == false)

        // Transient values.count > 1 does NOT flip allowsMultipleSelection when not latched or explicit.
        let transientMulti = FyreNode(
            id: 402,
            kind: .element,
            tagName: "List",
            attributes: ["selection": "row1"],
            controlState: .selection(values: ["row1", "row2"])
        )
        #expect(List.resolvedAllowsMultipleSelection(for: transientMulti, latchedMultiSelect: false) == false)

        // Malformed JSON array returns [] and emits FYRE-ATTR-001 instead of literal "[broken".
        var parsedBroken: [String] = []
        let events = await captureDiagnostics {
            parsedBroken = List.parseSelectionValues("[broken", node: transientMulti, session: nil)
        }
        #expect(parsedBroken.isEmpty)
        #expect(events.contains { $0.code == "FYRE-ATTR-001" })

        // Valid JSON array parses cleanly.
        let parsedValid = List.parseSelectionValues(#"["row1", "row2"]"#)
        #expect(parsedValid == ["row1", "row2"])

        // Row tag priority: tag > value > id > node.id
        let byTag = FyreNode(id: 410, kind: .element, tagName: "Text", attributes: ["tag": "t1", "value": "v1", "id": "i1"])
        let byValue = FyreNode(id: 411, kind: .element, tagName: "Text", attributes: ["value": "v1", "id": "i1"])
        let byID = FyreNode(id: 412, kind: .element, tagName: "Text", attributes: ["id": "i1"])
        let byFallback = FyreNode(id: 413, kind: .element, tagName: "Text", attributes: ["id": ""])
        #expect(List.rowTag(for: byTag) == "t1")
        #expect(List.rowTag(for: byValue) == "v1")
        #expect(List.rowTag(for: byID) == "i1")
        #expect(List.rowTag(for: byFallback) == "413")
    }

    @Test("Table deduplicates row IDs, handles empty id, unwraps nested Groups, and excludes comments from cells")
    func tableRowDeduplicationGroupUnwrappingAndComments() async {
        let row1 = FyreNode(
            id: 501,
            kind: .element,
            tagName: "TableRow",
            attributes: ["id": "dup"],
            children: [
                FyreNode(id: 510, kind: .comment, textValue: "leading comment"),
                FyreNode(id: 511, kind: .text, textValue: "   \n "),
                FyreNode(id: 512, kind: .element, tagName: "Text", children: [FyreNode(id: 513, kind: .text, textValue: "Cell A")]),
                FyreNode(id: 514, kind: .comment, textValue: "middle comment"),
                FyreNode(id: 515, kind: .element, tagName: "Text", children: [FyreNode(id: 516, kind: .text, textValue: "Cell B")]),
            ]
        )
        let row2 = FyreNode(
            id: 502,
            kind: .element,
            tagName: "TableRow",
            attributes: ["id": "dup"],
            children: [
                FyreNode(id: 517, kind: .element, tagName: "Text", children: [FyreNode(id: 518, kind: .text, textValue: "Cell C")]),
            ]
        )
        let rowEmptyID = FyreNode(
            id: 503,
            kind: .element,
            tagName: "TableRow",
            attributes: ["id": ""],
            children: []
        )
        let innerGroup = FyreNode(id: 504, kind: .element, tagName: "Group", children: [row2, rowEmptyID])
        let outerGroup = FyreNode(id: 505, kind: .element, tagName: "Group", children: [row1, innerGroup])

        let col1 = FyreNode(id: 506, kind: .element, tagName: "TableColumn", attributes: ["title": "Col 1"])
        let col2 = FyreNode(id: 507, kind: .element, tagName: "TableColumn", attributes: ["title": "Col 2"])
        let colGroup = FyreNode(id: 508, kind: .element, tagName: "Group", children: [col1, col2])

        let tableNode = FyreNode(
            id: 500,
            kind: .element,
            tagName: "Table",
            children: [colGroup, outerGroup]
        )

        var builtRows: [FyreTableRowItem] = []
        let events = await captureDiagnostics {
            builtRows = Table.buildRows(from: tableNode, session: nil)
        }

        // Columns unwrapped from nested Group.
        let resolvedColumns = Table.resolveColumnNodes(in: tableNode)
        #expect(resolvedColumns.count == 2)

        // Rows unwrapped, duplicate IDs suffixed with "#<node.id>", empty id treated as absent.
        #expect(builtRows.map(\.id) == ["dup", "dup#502", "503"])
        #expect(events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("Duplicate <TableRow>") })

        // Comment and whitespace-only text nodes are excluded from precomputed row cells.
        #expect(builtRows[0].cells.count == 2)
        #expect(builtRows[0].cells[0].id == 512)
        #expect(builtRows[0].cells[1].id == 515)
    }

    // MARK: - 5. TabView Empty selection="" & value="" & Dynamic Removal

    @Test("TabView treats selection=\"\" as nil, supports value=\"\", and coerces removed selected tab")
    func tabViewEmptySelectionAndDynamicCoercion() {
        let tabEmptyValue = FyreNode(id: 601, kind: .element, tagName: "Tab", attributes: ["value": "", "title": "All"])
        let tabSecond = FyreNode(id: 602, kind: .element, tagName: "Tab", attributes: ["value": "favorites", "title": "Favorites"])
        let templateChild = FyreNode(id: 603, kind: .element, tagName: "Tab", attributes: ["template": "other", "value": "ignored"])

        let tabViewNode = FyreNode(
            id: 600,
            kind: .element,
            tagName: "TabView",
            attributes: ["selection": ""],
            children: [tabEmptyValue, tabSecond, templateChild]
        )

        // Non-template <Tab> elements only.
        let tabs = TabView.resolveTabNodes(in: tabViewNode)
        #expect(tabs.map(\.id) == [601, 602])

        // Empty selection="" attribute resolves to nil (falls back to defaultSelection).
        #expect(TabView.authoritativeSelection(for: tabViewNode) == nil)

        // Explicit value="" is preserved as a selectable tab value.
        #expect(TabView.tabValue(for: tabEmptyValue) == "")
        #expect(TabView.tabValue(for: tabSecond) == "favorites")

        // When localSelection is Optional("") (not nil), value="" stays selected!
        let selectedEmpty = TabView.resolveSelection(
            authoritativeSelection: nil,
            localSelection: "",
            hasLocalOverride: false,
            isAttached: true,
            availableValues: ["favorites", ""]
        )
        #expect(selectedEmpty == "")

        // When selection="" attribute is absent/nil and localSelection is nil, falls back to first tab.
        let fallbackFirst = TabView.resolveSelection(
            authoritativeSelection: nil,
            localSelection: nil,
            hasLocalOverride: false,
            isAttached: true,
            availableValues: ["favorites", "settings"]
        )
        #expect(fallbackFirst == "favorites")

        // When currently selected tab is dynamically removed, coerces to first remaining tab.
        let coerced = TabView.resolveSelection(
            authoritativeSelection: "removed-tab",
            localSelection: "removed-tab",
            hasLocalOverride: false,
            isAttached: true,
            availableValues: ["overview", "settings"]
        )
        #expect(coerced == "overview")
    }

    // MARK: - 6. NavigationLink, NavigationStack & NavigationSplitView

    @Test("NavigationLink.resolveURL trims whitespace, uses modal base URL, and ignores comments when choosing label vs title")
    func navigationLinkURLAndLabelResolution() throws {
        let coordinator = NavigationCoordinator()
        let rootURL = try #require(URL(string: "https://fyre.local/app/home"))
        let pushedURL = try #require(URL(string: "https://fyre.local/app/items/list"))
        let sheetURL = try #require(URL(string: "https://fyre.local/modal/step1"))
        let coverURL = try #require(URL(string: "https://fyre.local/cover/intro"))

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: rootURL, entryIndex: 0, entryKey: "root"),
            currentRoot: nil
        )
        #expect(NavigationLink.activeBaseURL(for: coordinator) == rootURL)

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: pushedURL, entryIndex: 1, entryKey: "push1", presentationHint: .push),
            currentRoot: nil
        )
        #expect(NavigationLink.activeBaseURL(for: coordinator) == pushedURL)

        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: sheetURL, entryIndex: 2, entryKey: "sheet1", presentationHint: .sheet),
            currentRoot: nil
        )
        #expect(NavigationLink.activeBaseURL(for: coordinator) == sheetURL)

        // Relative URL from sheet resolves against sheetURL and trims surrounding whitespace.
        let resolvedFromSheet = NavigationLink.resolveURL("  step2?tab=info \n", baseURL: NavigationLink.activeBaseURL(for: coordinator))
        #expect(resolvedFromSheet?.absoluteString == "https://fyre.local/modal/step2?tab=info")

        // Full-screen cover takes highest precedence over sheet.
        coordinator.handleNavigationEvent(
            FyreNavigationEvent(tabID: 1, kind: .committed, url: coverURL, entryIndex: 3, entryKey: "cover1", presentationHint: .fullScreenCover),
            currentRoot: nil
        )
        #expect(NavigationLink.activeBaseURL(for: coordinator) == coverURL)
        let resolvedFromCover = NavigationLink.resolveURL("  finish ", baseURL: NavigationLink.activeBaseURL(for: coordinator))
        #expect(resolvedFromCover?.absoluteString == "https://fyre.local/cover/finish")

        // Whitespace-only destination returns nil.
        #expect(NavigationLink.resolveURL("   \n\t  ", baseURL: coverURL) == nil)

        // Comment and whitespace-only text children do NOT hide title="..." fallback.
        let linkNode = FyreNode(
            id: 700,
            kind: .element,
            tagName: "NavigationLink",
            attributes: ["title": "Open Details", "destination": "/details"],
            children: [
                FyreNode(id: 701, kind: .comment, textValue: "explanatory comment"),
                FyreNode(id: 702, kind: .text, textValue: "  \n  "),
            ]
        )
        #expect(NavigationLink.hasRenderableLabelChildren(in: linkNode) == false)
    }

    @Test("NavigationSplitView excludes comments and whitespace text in positional child fallback")
    func navigationSplitViewCommentExclusion() {
        let sidebar = FyreNode(id: 801, kind: .element, tagName: "List")
        let detail = FyreNode(id: 802, kind: .element, tagName: "VStack")
        let splitNode = FyreNode(
            id: 800,
            kind: .element,
            tagName: "NavigationSplitView",
            children: [
                FyreNode(id: 803, kind: .comment, textValue: "sidebar comment"),
                FyreNode(id: 804, kind: .text, textValue: "\n  "),
                sidebar,
                FyreNode(id: 805, kind: .comment, textValue: "detail comment"),
                detail,
            ]
        )

        let positional = NavigationSplitView.positionalChildren(for: splitNode)
        #expect(positional.map(\.id) == [801, 802])
    }

    @Test("NavigationStackLookup does not fall back to a stack with a different explicit id and FrozenSnapshotMaterializer caches node")
    func navigationStackLookupAndFrozenSnapshotCache() {
        let otherStack = FyreNode(id: 901, kind: .element, tagName: "NavigationStack", attributes: ["id": "sidebar-nav"])
        let rootWithOtherID = FyreNode(id: 900, kind: .element, tagName: "VStack", children: [otherStack])

        // Must NOT match sidebar-nav when preferredID is detail-nav.
        #expect(NavigationStackLookup.find(in: rootWithOtherID, preferredID: "detail-nav") == nil)
        // Exact match succeeds.
        #expect(NavigationStackLookup.find(in: rootWithOtherID, preferredID: "sidebar-nav")?.id == 901)

        // Anonymous stack (no id) is an allowed fallback.
        let anonStack = FyreNode(id: 902, kind: .element, tagName: "NavigationStack")
        let rootWithAnon = FyreNode(id: 903, kind: .element, tagName: "VStack", children: [anonStack])
        #expect(NavigationStackLookup.find(in: rootWithAnon, preferredID: "detail-nav")?.id == 902)

        // FrozenSnapshotMaterializer returns the exact same cached FyreNode on repeated materializations.
        let snapshot1 = FyreNodeSnapshot(
            id: 1,
            kind: .element,
            tagName: "VStack",
            children: [FyreNodeSnapshot(id: 2, kind: .text, textValue: "Page A")]
        )
        let snapshot2 = FyreNodeSnapshot(
            id: 1,
            kind: .element,
            tagName: "VStack",
            children: [FyreNodeSnapshot(id: 2, kind: .text, textValue: "Page B")]
        )
        let materializer = FrozenSnapshotMaterializer()
        let first = materializer.materialize(snapshot1)
        let second = materializer.materialize(snapshot1)
        #expect(first === second)

        let third = materializer.materialize(snapshot2)
        #expect(third !== first)
    }

    // MARK: - 7. Spacer fyreStackAxis Isolation Across GridRow & ScrollView

    @Test("fyreStackAxis propagates vertical in VStack/Grid, horizontal in GridRow, and resets to nil in ScrollView")
    func spacerStackAxisIsolationAcrossGridRowAndScrollView() throws {
        let recorder = AxisRecorder()

        let registry = FyreElementRegistry.standard()
        registry.registerView("AxisProbe") { node in
            let probeID = node.attributeValue(for: "id") ?? ""
            return AxisProbeView { axis in
                recorder.values[probeID] = axis
            }
        }

        var nextID: FyreNodeID = 1
        let vml = """
        <VStack>
            <AxisProbe id="in-vstack" />
            <Grid>
                <AxisProbe id="in-grid" />
                <GridRow>
                    <AxisProbe id="in-gridrow" />
                </GridRow>
            </Grid>
            <ScrollView>
                <AxisProbe id="in-scrollview" />
            </ScrollView>
        </VStack>
        """
        let subtree = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        let root = FyreNode(subtree: subtree)

        let engine = FyreEngine(host: LocalVMLMockHost(), registry: registry)
        let renderer = ImageRenderer(
            content: NodeView(node: root)
                .environment(engine)
                .environment(engine.modifierParser)
                .frame(width: 320, height: 320)
        )
        #expect(renderer.cgImage != nil)

        #expect(recorder.values["in-vstack"] == .some(.vertical))
        #expect(recorder.values["in-grid"] == .some(.vertical))
        #expect(recorder.values["in-gridrow"] == .some(.horizontal))
        #expect(recorder.values.keys.contains("in-scrollview"))
        #expect(recorder.values["in-scrollview"] == .some(nil))
    }

    // MARK: - 8. Normalized Container Parse Strategies

    @Test("Container parse strategies normalize whitespace, leading dots, and comma-separated option sets")
    func containerParseStrategiesNormalization() throws {
        let axisStrategy = AxisSetParseStrategy()
        #expect(try axisStrategy.parse(" .horizontal ") == .horizontal)
        #expect(try axisStrategy.parse("horizontal, vertical") == [.horizontal, .vertical])
        #expect(try axisStrategy.parse("[.horizontal, .vertical]") == [.horizontal, .vertical])

        let unitPointStrategy = UnitPointParseStrategy()
        #expect(try unitPointStrategy.parse(" .topLeading ") == .topLeading)
        #expect(try unitPointStrategy.parse("0.25, 0.75") == UnitPoint(x: 0.25, y: 0.75))
        #expect(try unitPointStrategy.parse("(x: 0.5, y: 0.2)") == UnitPoint(x: 0.5, y: 0.2))

        let pinnedStrategy = PinnedScrollableViewsParseStrategy()
        #expect(try pinnedStrategy.parse(" .sectionHeaders ") == .sectionHeaders)
        #expect(try pinnedStrategy.parse("[.sectionHeaders, .sectionFooters]") == [.sectionHeaders, .sectionFooters])

        let vAlignStrategy = VerticalAlignmentParseStrategy()
        #expect(try vAlignStrategy.parse(" .firstTextBaseline ") == .firstTextBaseline)

        let hAlignStrategy = HorizontalAlignmentParseStrategy()
        #expect(try hAlignStrategy.parse(" .leading ") == .leading)

        let splitVisStrategy = NavigationSplitViewVisibilityParseStrategy()
        #expect(try splitVisStrategy.parse(" .doubleColumn ") == .doubleColumn)

        let visStrategy = VisibilityParseStrategy()
        #expect(try visStrategy.parse(" .hidden ") == .hidden)

        let customBehaviorStrategy = ToolbarCustomizationBehaviorParseStrategy()
        _ = try customBehaviorStrategy.parse(" .reorderable ")
        _ = try customBehaviorStrategy.parse("default")
        _ = try customBehaviorStrategy.parse(".disabled")
        #expect(throws: (any Error).self) {
            _ = try customBehaviorStrategy.parse("invalidBehavior")
        }

        #expect(FyreContainerParsing.parseAlignment(" .bottomTrailing ") == .bottomTrailing)
    }
}
