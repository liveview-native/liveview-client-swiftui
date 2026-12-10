//
//  ToolbarItemGroup.swift
//  FyreSwiftUI
//

import SwiftUI

/// Toolbar element for placing multiple items.
struct ToolbarItemGroup: ToolbarContent {
    let node: FyreNode

    private var placement: ToolbarItemPlacement {
        node.attributeValue(for: "placement", strategy: ToolbarItemPlacementParseStrategy()) ?? .automatic
    }

    var body: some ToolbarContent {
        if node.hasTemplate("label") {
            SwiftUI.ToolbarItemGroup(placement: placement) {
                node.childrenViews(in: "content", default: true)
            } label: {
                node.childrenViews(in: "label")
            }
        } else {
            SwiftUI.ToolbarItemGroup(placement: placement) {
                node.childrenViews(in: "content", default: true)
            }
        }
    }
}

struct ToolbarItemPlacementParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> ToolbarItemPlacement {
        let name = value.hasPrefix(".") ? String(value.dropFirst()) : value
        switch name {
        case "automatic":
            return .automatic
        #if !os(watchOS)
        case "principal":
            return .principal
        case "navigation":
            return .navigation
        #endif
        case "primaryAction":
            return .primaryAction
        #if !os(tvOS) && !os(watchOS)
        case "secondaryAction":
            return .secondaryAction
        #endif
        #if !os(watchOS)
        case "status":
            return .status
        #endif
        case "confirmationAction":
            return .confirmationAction
        case "cancellationAction":
            return .cancellationAction
        case "destructiveAction":
            return .destructiveAction
        #if os(iOS)
        case "keyboard":
            return .keyboard
        #endif
        #if os(iOS) || os(visionOS)
        case "topBarLeading", "navigationBarLeading":
            return .topBarLeading
        case "topBarTrailing", "navigationBarTrailing":
            return .topBarTrailing
        case "bottomBar":
            return .bottomBar
        #endif
        #if os(iOS)
        case "title":
            return .title
        case "largeTitle":
            if #available(iOS 26.0, *) {
                return .largeTitle
            }
            throw FyreContainerParseError.invalidValue(value)
        case "subtitle":
            if #available(iOS 26.0, *) {
                return .subtitle
            }
            throw FyreContainerParseError.invalidValue(value)
        case "largeSubtitle":
            if #available(iOS 26.0, *) {
                return .largeSubtitle
            }
            throw FyreContainerParseError.invalidValue(value)
        #endif
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
