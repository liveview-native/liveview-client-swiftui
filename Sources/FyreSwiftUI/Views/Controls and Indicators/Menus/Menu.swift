//
//  Menu.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Tappable element that expands to reveal a list of options.
///
/// ## Children
/// * `content` - Elements displayed when expanded (default slot).
/// * `label` - Describes the menu trigger.
struct Menu: View {
    let node: FyreNode

    var body: some View {
        #if !os(watchOS)
        SwiftUI.Menu {
            node.childrenViews(in: "content", default: true)
        } label: {
            if node.hasTemplate("label") {
                node.childrenViews(in: "label", default: false)
            } else if let labelText = node.attributeValue(for: "label") ?? node.attributeValue(for: "title") {
                SwiftUI.Text(labelText)
            } else {
                node.childrenViews(in: "label", default: false)
            }
        }
        #else
        EmptyView()
        #endif
    }
}
