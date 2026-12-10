//
//  ToolbarItem.swift
//  FyreSwiftUI
//

import Foundation
import FyreBridge
import SwiftUI

/// Dynamic `ToolbarContent` bridge that resolves a named template slot on the enclosing `FyreNode`
/// and dispatches `<ToolbarItem>`, `<ToolbarItemGroup>`, and `<ToolbarTitleMenu>` children to
/// real SwiftUI toolbar primitives while wrapping plain view children in `.automatic` toolbar items.
@MainActor
public struct FyreToolbarContent: ToolbarContent {
    @Environment(FyreNode.self) private var envNode: FyreNode?
    @Environment(FyreTabSession.self) private var envSession: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    public let reference: String?
    private let explicitNode: FyreNode?
    private let explicitSession: FyreTabSession?

    public init(reference: String?, node: FyreNode? = nil, session: FyreTabSession? = nil) {
        self.reference = reference
        self.explicitNode = node
        self.explicitSession = session
    }

    private var resolvedNode: FyreNode? {
        explicitNode ?? envNode ?? fyreContext.node
    }

    private var resolvedSession: FyreTabSession? {
        explicitSession ?? envSession ?? fyreContext.session
    }

    private var resolvedItems: [FyreNode] {
        Self.resolveToolbarItems(
            reference: reference,
            node: resolvedNode,
            session: resolvedSession
        )
    }

    @ToolbarContentBuilder
    public var body: some ToolbarContent {
        ForEach(FyreNode.disambiguatedChildren(resolvedItems)) { item in
            FyreToolbarChildContent(child: item.node)
        }
    }

    /// Resolves renderable toolbar child nodes for `reference` on `node`, unwrapping transparent
    /// `<Group>` wrappers around toolbar items and excluding comments / whitespace-only text.
    static func resolveToolbarItems(
        reference: String?,
        node: FyreNode?,
        session: FyreTabSession?
    ) -> [FyreNode] {
        guard let reference else { return [] }
        guard let node else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Cannot resolve toolbar template slot '\(reference)' because enclosing FyreNode is missing from SwiftUI environment.",
                hint: "Ensure the toolbar modifier is applied inside a Fyre NodeView hierarchy.",
                session: session,
                dedupeKey: "toolbar-slot-no-node:\(reference)",
                deferSessionRecord: true
            )
            return []
        }

        let direct = node.childNodes(in: reference, default: false)
        if direct.isEmpty {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .tag,
                code: "FYRE-TAG-003",
                message: "Toolbar modifier referenced template slot '\(reference)', but no direct child with template=\"\(reference)\" was found.",
                hint: "Add a child element (such as <ToolbarItem template=\"\(reference)\">) inside <\(node.tagName)>.",
                node: node,
                session: session,
                dedupeKey: "toolbar-slot-missing:\(node.id):\(reference)",
                deferSessionRecord: true
            )
            return []
        }

        var result: [FyreNode] = []
        var stack: [FyreNode] = []
        stack.reserveCapacity(direct.count)
        for child in direct.reversed() {
            stack.append(child)
        }

        while let child = stack.popLast() {
            switch child.kind {
            case .comment, .template:
                continue
            case .text:
                if child.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
                result.append(child)
            case .element:
                if child.tagName == "Group",
                   (child.style == nil || child.style?.isEmpty == true),
                   !child.isDisabled,
                   Self.containsToolbarPrimitive(in: child.nonTemplateChildren())
                {
                    let nested = child.nonTemplateChildren()
                    for item in nested.reversed() {
                        stack.append(item)
                    }
                } else {
                    result.append(child)
                }
            case .document, .documentFragment, .documentType:
                let nested = child.children
                for item in nested.reversed() {
                    stack.append(item)
                }
            }
        }
        return result
    }

    private static func containsToolbarPrimitive(in nodes: [FyreNode]) -> Bool {
        var stack: [FyreNode] = []
        stack.reserveCapacity(nodes.count)
        for node in nodes.reversed() {
            stack.append(node)
        }

        while let child = stack.popLast() {
            guard child.kind == .element else { continue }
            switch child.tagName {
            case "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu":
                return true
            case "Group":
                let nested = child.nonTemplateChildren()
                for item in nested.reversed() {
                    stack.append(item)
                }
            default:
                continue
            }
        }
        return false
    }
}

/// Dynamic `CustomizableToolbarContent` bridge for `.toolbar(id:content:)` customizable toolbars.
@MainActor
public struct FyreCustomizableToolbarContent: CustomizableToolbarContent {
    @Environment(FyreNode.self) private var envNode: FyreNode?
    @Environment(FyreTabSession.self) private var envSession: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    public let reference: String?
    private let explicitNode: FyreNode?
    private let explicitSession: FyreTabSession?

    public init(reference: String?, node: FyreNode? = nil, session: FyreTabSession? = nil) {
        self.reference = reference
        self.explicitNode = node
        self.explicitSession = session
    }

    private var resolvedNode: FyreNode? {
        explicitNode ?? envNode ?? fyreContext.node
    }

    private var resolvedSession: FyreTabSession? {
        explicitSession ?? envSession ?? fyreContext.session
    }

    private var resolvedItems: [FyreNode] {
        FyreToolbarContent.resolveToolbarItems(
            reference: reference,
            node: resolvedNode,
            session: resolvedSession
        )
    }

    @ToolbarContentBuilder
    public var body: some CustomizableToolbarContent {
        ForEach(FyreNode.disambiguatedChildren(resolvedItems)) { item in
            FyreCustomizableToolbarChildContent(child: item.node, session: resolvedSession)
        }
    }
}

@MainActor
private struct FyreToolbarChildContent: ToolbarContent {
    let child: FyreNode

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        if child.kind == .element {
            switch child.tagName {
            case "ToolbarItem":
                ToolbarItem(node: child)
            case "ToolbarItemGroup":
                ToolbarItemGroup(node: child)
            case "ToolbarTitleMenu":
                ToolbarTitleMenu(node: child)
            default:
                SwiftUI.ToolbarItem(placement: .automatic) {
                    NodeView(node: child)
                        .environment(\.fyreStackAxis, nil)
                }
            }
        } else {
            SwiftUI.ToolbarItem(placement: .automatic) {
                NodeView(node: child)
                    .environment(\.fyreStackAxis, nil)
            }
        }
    }
}

@MainActor
private struct FyreCustomizableToolbarChildContent: CustomizableToolbarContent {
    let child: FyreNode
    let session: FyreTabSession?

    @ToolbarContentBuilder
    var body: some CustomizableToolbarContent {
        if child.kind == .element {
            switch child.tagName {
            case "ToolbarItem", "ToolbarItemGroup":
                CustomizableToolbarItem(node: child, session: session)
            case "ToolbarTitleMenu":
                ToolbarTitleMenu(node: child)
            default:
                SwiftUI.ToolbarItem(
                    id: CustomizableToolbarItem.resolvedItemID(for: child, session: session),
                    placement: .automatic
                ) {
                    NodeView(node: child)
                        .environment(\.fyreStackAxis, nil)
                }
            }
        } else {
            SwiftUI.ToolbarItem(
                id: CustomizableToolbarItem.resolvedItemID(for: child, session: session),
                placement: .automatic
            ) {
                NodeView(node: child)
                    .environment(\.fyreStackAxis, nil)
            }
        }
    }
}

/// Toolbar element for placing items.
struct ToolbarItem: ToolbarContent {
    let node: FyreNode

    var placement: ToolbarItemPlacement {
        node.attributeValue(for: "placement", strategy: ToolbarItemPlacementParseStrategy()) ?? .automatic
    }

    var body: some ToolbarContent {
        SwiftUI.ToolbarItem(placement: placement) {
            node.childrenViews()
                .modifier(FyreUnwrappedElementModifier(node: node))
        }
    }
}

/// Customizable toolbar element for placing items in a customizable toolbar.
struct CustomizableToolbarItem: CustomizableToolbarContent {
    let node: FyreNode
    var session: FyreTabSession? = nil

    var placement: ToolbarItemPlacement {
        node.attributeValue(for: "placement", strategy: ToolbarItemPlacementParseStrategy()) ?? .automatic
    }

    var itemID: String {
        Self.resolvedItemID(for: node, session: session)
    }

    private var defaultVisibility: Visibility {
        node.attributeValue(for: "defaultVisibility", strategy: VisibilityParseStrategy()) ?? .automatic
    }

    private var alwaysAvailable: Bool {
        node.boolAttribute("alwaysAvailable")
    }

    private var customizationBehavior: ToolbarCustomizationBehavior {
        node.attributeValue(for: "customizationBehavior", strategy: ToolbarCustomizationBehaviorParseStrategy()) ?? .default
    }

    var body: some CustomizableToolbarContent {
        SwiftUI.ToolbarItem(id: itemID, placement: placement) {
            node.childrenViews(in: "content", default: true)
                .modifier(FyreUnwrappedElementModifier(node: node))
        }
        .defaultCustomization(defaultVisibility, options: alwaysAvailable ? .alwaysAvailable : [])
        .customizationBehavior(customizationBehavior)
    }

    static func resolvedItemID(for node: FyreNode, session: FyreTabSession?) -> String {
        if let id = node.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !id.isEmpty
        {
            return id
        }
        FyreDiagnostics.emit(
            severity: .warning,
            category: .attribute,
            code: "FYRE-ATTR-001",
            message: "Customizable <\(node.tagName)> is missing a stable 'id' attribute — falling back to ephemeral node ID '\(node.id)', which breaks persisted toolbar customization.",
            hint: "Add a stable, unique id=\"...\" attribute to <\(node.tagName)> inside customizable toolbars.",
            node: node,
            session: session,
            dedupeKey: "toolbar-custom-missing-id:\(node.id)",
            deferSessionRecord: true
        )
        return "toolbar-item-\(node.id)"
    }
}

struct VisibilityParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> Visibility {
        switch FyreContainerParsing.normalizeToken(value) {
        case "automatic":
            return .automatic
        case "hidden":
            return .hidden
        case "visible":
            return .visible
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}

struct ToolbarCustomizationBehaviorParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> ToolbarCustomizationBehavior {
        switch FyreContainerParsing.normalizeToken(value) {
        case "default":
            return .default
        case "disabled":
            return .disabled
        case "reorderable":
            return .reorderable
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
