//
//  TabView.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// Container that presents content across selectable tabs.
///
/// Reads selection from `node.controlState` (`.selection(values:)`) or the `selection` attribute,
/// and reports selection changes via `session.editControl(node.id, state: .selection(values: [newValue]))`.
struct TabView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var localSelection: String?
    @State private var hasLocalOverride: Bool = false

    init(node: FyreNode) {
        self.node = node
        let initial = Self.authoritativeSelection(for: node)
        self._localSelection = State(initialValue: initial)
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var tabEntries: [FyreNode] {
        Self.resolveTabEntries(in: node)
    }

    private var tabNodes: [FyreNode] {
        Self.resolveTabNodes(in: node)
    }

    private var fallbackTabChildren: [FyreNode] {
        node.renderableNonTemplateChildren()
    }

    private var availableTabValues: [String] {
        if !tabEntries.isEmpty {
            return tabNodes.map { Self.tabValue(for: $0) }
        }
        return fallbackTabChildren.map { Self.tabValue(for: $0) }
    }

    private var authoritativeSelection: String? {
        Self.authoritativeSelection(for: node)
    }

    private var currentSelection: String {
        Self.resolveSelection(
            authoritativeSelection: authoritativeSelection,
            localSelection: localSelection,
            hasLocalOverride: hasLocalOverride,
            isAttached: activeSession != nil,
            availableValues: availableTabValues
        )
    }

    private var selectionBinding: Binding<String> {
        Binding(
            get: { currentSelection },
            set: { newValue in
                let current = currentSelection
                guard newValue != current else { return }
                localSelection = newValue
                if activeSession == nil {
                    hasLocalOverride = true
                }
                FyreControlHelpers.editControl(
                    node,
                    state: .selection(values: [newValue]),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    var body: some View {
        tabContent
            .onChange(of: node.id) { _, _ in
                hasLocalOverride = false
                localSelection = Self.authoritativeSelection(for: node)
            }
            .onChange(of: authoritativeSelection) { _, newValue in
                hasLocalOverride = false
                if let newValue {
                    localSelection = newValue
                }
            }
            .onChange(of: availableTabValues) { oldValues, newValues in
                guard let fallback = newValues.first else { return }
                if let local = localSelection, oldValues.contains(local), !newValues.contains(local) {
                    localSelection = fallback
                }
                // Only coerce server selection back to `fallback` when the previously
                // mounted tab was actively removed — never during incremental tab insertion
                // before the server's target tab has been appended.
                if let authoritative = authoritativeSelection,
                   oldValues.contains(authoritative),
                   !newValues.contains(authoritative)
                {
                    localSelection = fallback
                    if activeSession == nil {
                        hasLocalOverride = true
                    }
                    FyreControlHelpers.editControl(
                        node,
                        state: .selection(values: [fallback]),
                        session: session,
                        fyreContext: fyreContext,
                        isFrozenSnapshot: isFrozenSnapshot
                    )
                }
            }
    }

    @ViewBuilder
    private var tabContent: some View {
        let entries = tabEntries
        if !entries.isEmpty {
            let _ = diagnoseDuplicateTabValues(in: tabNodes)
            SwiftUI.TabView(selection: selectionBinding) {
                ForEach(FyreNode.disambiguatedChildren(entries)) { item in
                    makeTabEntry(for: item.node)
                }
            }
        } else {
            let children = fallbackTabChildren
            let _ = diagnoseDuplicateTabValues(in: children)
            SwiftUI.TabView(selection: selectionBinding) {
                ForEach(FyreNode.disambiguatedChildren(children)) { item in
                    let child = item.node
                    if child.attributeValue(for: "value") == nil && child.hasExplicitStyleTag(using: activeModifierParser) {
                        NodeView(node: child)
                            .environment(\.fyreStackAxis, nil)
                    } else {
                        NodeView(node: child)
                            .environment(\.fyreStackAxis, nil)
                            .tag(Self.tabValue(for: child))
                    }
                }
            }
        }
    }

    @TabContentBuilder<String>
    private func makeTabEntry(for entryNode: FyreNode) -> some TabContent<String> {
        if entryNode.tagName == "TabSection" {
            makeTabSection(for: entryNode)
        } else {
            makeTab(for: entryNode)
        }
    }

    @TabContentBuilder<String>
    private func makeTabSection(for sectionNode: FyreNode) -> some TabContent<String> {
        let sectionTabs = Self.resolveSectionTabNodes(in: sectionNode)
        if sectionNode.hasTemplate("header") {
            SwiftUI.TabSection {
                ForEach(FyreNode.disambiguatedChildren(sectionTabs)) { item in
                    makeTab(for: item.node)
                }
            } header: {
                sectionNode.childrenViews(in: "header")
                    .environment(\.fyreStackAxis, nil)
            }
        } else if let headerTitle = Self.tabSectionHeader(for: sectionNode) {
            SwiftUI.TabSection(headerTitle) {
                ForEach(FyreNode.disambiguatedChildren(sectionTabs)) { item in
                    makeTab(for: item.node)
                }
            }
        } else {
            SwiftUI.TabSection {
                ForEach(FyreNode.disambiguatedChildren(sectionTabs)) { item in
                    makeTab(for: item.node)
                }
            }
        }
    }

    @TabContentBuilder<String>
    private func makeTab(for tabNode: FyreNode) -> some TabContent<String> {
        #if !os(tvOS) && !os(watchOS)
        if let rawBadge = tabNode.attributeValue(for: "badge"), !rawBadge.isEmpty {
            if let intBadge = Int(rawBadge.trimmingCharacters(in: .whitespacesAndNewlines)) {
                baseTab(for: tabNode)
                    .badge(intBadge)
            } else {
                baseTab(for: tabNode)
                    .badge(SwiftUI.Text(rawBadge))
            }
        } else {
            baseTab(for: tabNode)
        }
        #else
        baseTab(for: tabNode)
        #endif
    }

    @TabContentBuilder<String>
    private func baseTab(for tabNode: FyreNode) -> some TabContent<String> {
        let value = Self.tabValue(for: tabNode)
        let title = tabNode.attributeValue(for: "title") ?? ""
        let role = Self.tabRole(for: tabNode)

        if tabNode.hasTemplate("label") {
            SwiftUI.Tab(value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
                    .modifier(FyreUnwrappedElementModifier(node: tabNode))
            } label: {
                tabNode.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
                    .disabled(tabNode.isDisabled)
            }
        } else if let image = tabNode.attributeValue(for: "image"), !image.isEmpty {
            SwiftUI.Tab(title, image: image, value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
                    .modifier(FyreUnwrappedElementModifier(node: tabNode))
            }
        } else if let systemImage = tabNode.attributeValue(for: "systemImage"), !systemImage.isEmpty {
            SwiftUI.Tab(title, systemImage: systemImage, value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
                    .modifier(FyreUnwrappedElementModifier(node: tabNode))
            }
        } else if role != nil && title.isEmpty {
            SwiftUI.Tab(value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
                    .modifier(FyreUnwrappedElementModifier(node: tabNode))
            }
        } else {
            SwiftUI.Tab(value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
                    .modifier(FyreUnwrappedElementModifier(node: tabNode))
            } label: {
                SwiftUI.Text(title)
            }
        }
    }

    private func diagnoseDuplicateTabValues(in items: [FyreNode]) {
        var seen: Set<String> = []
        for item in items {
            let value = Self.tabValue(for: item)
            if !seen.insert(value).inserted {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Duplicate tab selection value \"\(value)\" in <TabView> — tab selection may behave unpredictably.",
                    hint: "Ensure each <Tab> or child inside <TabView> has a unique 'value' or 'id' attribute.",
                    node: item,
                    session: activeSession,
                    dedupeKey: "tabview-dup:\(node.id):\(item.id):\(value)",
                    deferSessionRecord: true
                )
            }
        }
    }

    // MARK: - Selection & Tab Value Helpers

    @MainActor
    static func resolveTabEntries(in node: FyreNode) -> [FyreNode] {
        node.nonTemplateChildren().filter {
            $0.kind == .element && ($0.tagName == "Tab" || $0.tagName == "TabSection")
        }
    }

    @MainActor
    static func resolveSectionTabNodes(in sectionNode: FyreNode) -> [FyreNode] {
        sectionNode.childNodes(in: "content", default: true).filter {
            $0.kind == .element && $0.tagName == "Tab"
        }
    }

    @MainActor
    static func resolveTabNodes(in node: FyreNode) -> [FyreNode] {
        var tabs: [FyreNode] = []
        for child in node.nonTemplateChildren() where child.kind == .element {
            if child.tagName == "Tab" {
                tabs.append(child)
            } else if child.tagName == "TabSection" {
                tabs.append(contentsOf: resolveSectionTabNodes(in: child))
            }
        }
        return tabs
    }

    @MainActor
    static func tabSectionHeader(for sectionNode: FyreNode) -> String? {
        if let header = sectionNode.attributeValue(for: "header"), !header.isEmpty {
            return header
        }
        if let title = sectionNode.attributeValue(for: "title"), !title.isEmpty {
            return title
        }
        return nil
    }

    @MainActor
    static func authoritativeSelection(for node: FyreNode) -> String? {
        if case .selection(let values) = node.controlState, let first = values.first {
            return first
        }
        guard let raw = node.attributeValue(for: "selection") else {
            return nil
        }
        return raw.isEmpty ? nil : raw
    }

    static func resolveSelection(
        authoritativeSelection: String?,
        localSelection: String?,
        hasLocalOverride: Bool,
        isAttached: Bool,
        availableValues: [String]
    ) -> String {
        let candidate: String
        if !isAttached, hasLocalOverride, let localSelection {
            candidate = localSelection
        } else if let authoritativeSelection {
            candidate = authoritativeSelection
        } else if let localSelection {
            candidate = localSelection
        } else {
            candidate = availableValues.first ?? ""
        }

        if !availableValues.isEmpty && !availableValues.contains(candidate) {
            return availableValues[0]
        }
        return candidate
    }

    @MainActor
    static func tabValue(for tabNode: FyreNode) -> String {
        if let explicitValue = tabNode.attributeValue(for: "value") {
            return explicitValue
        }
        if let explicitID = tabNode.explicitID, !explicitID.isEmpty {
            return explicitID
        }
        if let styleTag = tabNode.explicitStyleStringTag(), !styleTag.isEmpty {
            return styleTag
        }
        return String(tabNode.id)
    }

    @MainActor
    static func tabRole(for tabNode: FyreNode) -> TabRole? {
        guard let raw = tabNode.attributeValue(for: "role") else { return nil }
        switch FyreContainerParsing.normalizeToken(raw).lowercased() {
        case "search":
            return .search
        default:
            return nil
        }
    }
}
