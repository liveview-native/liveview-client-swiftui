//
//  ContainerNavShapeViewRegistration.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

extension FyreElementRegistry {
    func registerBuiltInContainerNavShapeViews() {
        registerView("VStack") { VStack(node: $0) }
        registerView("HStack") { HStack(node: $0) }
        registerView("ZStack") { ZStack(node: $0) }
        registerView("LazyVStack") { LazyVStack(node: $0) }
        registerView("LazyHStack") { LazyHStack(node: $0) }
        registerView("LazyVGrid") { LazyVGrid(node: $0) }
        registerView("LazyHGrid") { LazyHGrid(node: $0) }
        registerView("Grid") { Grid(node: $0) }
        registerView("GridRow") { GridRow(node: $0) }
        registerView("List") { List(node: $0) }
        registerView("Section") { Section(node: $0) }
        registerView("Table") { Table(node: $0) }
        registerView("TableColumn") { _ in EmptyView() }
        registerView("TableRow") { _ in EmptyView() }
        registerView("Form") { Form(node: $0) }
        registerView("LabeledContent") { LabeledContent(node: $0) }
        registerView("ControlGroup") { ControlGroup(node: $0) }
        registerView("DisclosureGroup") { DisclosureGroup(node: $0) }
        registerView("Group") { Group(node: $0) }
        registerView("GroupBox") { GroupBox(node: $0) }
        registerView("ScrollView") { ScrollView(node: $0) }
        registerView("Spacer") { Spacer(node: $0) }
        registerView("Divider") { _ in SwiftUI.Divider() }
        registerView("ViewThatFits") { ViewThatFits(node: $0) }
        registerView("TabView") { TabView(node: $0) }
        registerView("Tab") { _ in EmptyView() }
        registerView("TabSection") { _ in EmptyView() }
        registerView("GlassEffectContainer") { GlassEffectContainer(node: $0) }
        registerView("ToolbarItem") { _ in EmptyView() }
        registerView("ToolbarItemGroup") { _ in EmptyView() }
        registerView("ToolbarTitleMenu") { _ in EmptyView() }
        registerView("NavigationStack") { NavigationStack(node: $0) }
        registerView("NavigationSplitView") { NavigationSplitView(node: $0) }
        registerView("NavigationLink") { NavigationLink(node: $0) }
        #if os(macOS)
        registerView("HSplitView") { HSplitView(node: $0) }
        registerView("VSplitView") { VSplitView(node: $0) }
        #else
        registerView("HSplitView") { HStack(node: $0) }
        registerView("VSplitView") { VStack(node: $0) }
        #endif
        registerView("Color") { ColorView(node: $0) }
        registerView("NamespaceContext") { NamespaceContext(node: $0) }
        registerView("Rectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("RoundedRectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Circle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Capsule", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Ellipse", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("UnevenRoundedRectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        #if os(visionOS)
        registerView("RealityView") { RealityView(node: $0) }
        registerView("Model3D") { Model3D(node: $0) }
        registerView("Box") { _ in EmptyView() }
        registerView("Sphere") { _ in EmptyView() }
        registerView("Cylinder") { _ in EmptyView() }
        registerView("Cone") { _ in EmptyView() }
        registerView("Text3D") { _ in EmptyView() }
        #endif
    }
}

// MARK: - Shared Container Parsing & Child Helpers

enum FyreContainerParsing {
    /// Trims surrounding whitespace/newlines and strips a single optional leading `.`.
    static func normalizeToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
    }

    /// Parses a SwiftUI `Alignment` after normalizing surrounding whitespace and an optional leading `.`.
    static func parseAlignment(_ raw: String?) -> Alignment? {
        guard let raw else { return nil }
        let normalized = normalizeToken(raw)
        guard !normalized.isEmpty else { return nil }
        return try? AlignmentParseStrategy().parse(normalized)
    }

    /// Splits a comma-separated option-set string (optionally enclosed in `[...]`) into normalized tokens.
    static func splitOptionTokens(_ raw: String) -> [String] {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return [] }
        return trimmed.split(separator: ",").map { normalizeToken(String($0)) }
    }
}

extension FyreNode {
    /// Returns `true` when this node represents meaningful renderable content
    /// (excluding `.comment`, `.template`, and whitespace-only `.text` nodes).
    var isRenderableInContainer: Bool {
        switch kind {
        case .comment, .template:
            return false
        case .text:
            return !textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .element, .document, .documentFragment, .documentType:
            return true
        }
    }

    /// Returns `true` when `style` declares a parsed `tag(...)` view modifier so enclosing
    /// containers (`Picker`, `List`, `Section`, `Group`, `TabView`) do not overwrite it.
    @MainActor
    func hasExplicitStyleTag(using parser: ModifierParser? = nil) -> Bool {
        guard let style, !style.isEmpty, style.contains("tag(") else { return false }
        let parsed = parser?.parse(style, resolvingAttributesOf: self)
            ?? ModifierParser.parseStatic(style, resolvingAttributesOf: self)
        return parsed.modifiers.contains { $0.viewModifier?.modifier is TagModifier }
    }

    /// Extracts the string tag declared via `style="tag(...)"`, if any.
    @MainActor
    func explicitStyleStringTag(using parser: ModifierParser? = nil) -> String? {
        guard let style, !style.isEmpty, style.contains("tag(") else { return nil }
        let parsed = parser?.parse(style, resolvingAttributesOf: self)
            ?? ModifierParser.parseStatic(style, resolvingAttributesOf: self)
        var resolved: String?
        for entry in parsed.modifiers {
            if case .tag(let value, _) = entry.viewModifier?.modifier as? TagModifier {
                if let str = value.base as? String {
                    resolved = str
                } else {
                    resolved = String(describing: value.base)
                }
            }
        }
        return resolved
    }
}
