//
//  HStack.swift
//  FyreSwiftUI
//

import SwiftUI

/// Container that lays out its children in a horizontal line.
struct HStack: View {
    let node: FyreNode

    private var alignment: VerticalAlignment {
        node.attributeValue(for: "alignment", strategy: VerticalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        FyreNumberParsing.parseFiniteCGFloat(node.attributeValue(for: "spacing"))
    }

    var body: some View {
        SwiftUI.HStack(
            alignment: alignment,
            spacing: spacing
        ) {
            node.childrenViews()
                .environment(\.fyreStackAxis, .horizontal)
        }
    }
}
