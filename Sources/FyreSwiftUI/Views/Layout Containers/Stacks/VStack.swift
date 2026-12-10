//
//  VStack.swift
//  FyreSwiftUI
//

import SwiftUI

/// Container that lays out its children in a vertical line.
struct VStack: View {
    let node: FyreNode

    private var alignment: HorizontalAlignment {
        node.attributeValue(for: "alignment", strategy: HorizontalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        node.attributeValue(for: "spacing").flatMap(Double.init).map { CGFloat($0) }
    }

    var body: some View {
        SwiftUI.VStack(
            alignment: alignment,
            spacing: spacing
        ) {
            node.childrenViews()
        }
    }
}
