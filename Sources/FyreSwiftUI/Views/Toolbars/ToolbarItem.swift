//
//  ToolbarItem.swift
//  FyreSwiftUI
//

import SwiftUI

/// Toolbar element for placing items.
struct ToolbarItem: ToolbarContent {
    let node: FyreNode

    private var placement: ToolbarItemPlacement {
        node.attributeValue(for: "placement", strategy: ToolbarItemPlacementParseStrategy()) ?? .automatic
    }

    var body: some ToolbarContent {
        SwiftUI.ToolbarItem(placement: placement) {
            node.childrenViews()
        }
    }
}

/// Customizable toolbar element for placing items in a customizable toolbar.
struct CustomizableToolbarItem: CustomizableToolbarContent {
    let node: FyreNode

    var placement: ToolbarItemPlacement {
        node.attributeValue(for: "placement", strategy: ToolbarItemPlacementParseStrategy()) ?? .automatic
    }

    private var itemID: String {
        if let id = node.attributeValue(for: "id"), !id.isEmpty {
            return id
        }
        return "toolbar-item-\(node.id)"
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
            node.childrenViews()
        }
        .defaultCustomization(defaultVisibility, options: alwaysAvailable ? .alwaysAvailable : [])
        .customizationBehavior(customizationBehavior)
    }
}

struct VisibilityParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> Visibility {
        switch value {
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
        switch value {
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
