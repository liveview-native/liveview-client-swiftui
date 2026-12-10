//
//  ToolbarTitleMenu.swift
//  FyreSwiftUI
//

import SwiftUI

/// Toolbar element that opens a menu when the navigation title is tapped.
struct ToolbarTitleMenu: CustomizableToolbarContent {
    let node: FyreNode

    var body: some CustomizableToolbarContent {
        SwiftUI.ToolbarTitleMenu {
            node.childrenViews()
                .modifier(FyreUnwrappedElementModifier(node: node))
        }
    }
}
