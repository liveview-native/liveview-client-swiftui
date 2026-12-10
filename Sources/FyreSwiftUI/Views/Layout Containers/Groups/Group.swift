//
//  Group.swift
//  FyreSwiftUI
//

import SwiftUI

/// A collection of elements.
struct Group: View {
    let node: FyreNode

    @Environment(\.fyreListTagDirectRows) private var tagDirectListRows

    var body: some View {
        SwiftUI.Group {
            if tagDirectListRows {
                ForEach(node.renderableNonTemplateChildren(), id: \.stableRenderID) { child in
                    if child.kind == .element && (child.tagName == "Section" || child.tagName == "Group") {
                        NodeView(node: child)
                            .environment(\.fyreListTagDirectRows, true)
                    } else {
                        NodeView(node: child)
                            .environment(\.fyreListTagDirectRows, false)
                            .tag(List.rowTag(for: child))
                    }
                }
            } else {
                node.childrenViews()
            }
        }
    }
}
