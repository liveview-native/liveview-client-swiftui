//
//  GridRow.swift
//  FyreSwiftUI
//

import SwiftUI

/// A row of items in a grid.
struct GridRow: View {
    let node: FyreNode

    private var alignment: VerticalAlignment? {
        node.attributeValue(for: "alignment", strategy: VerticalAlignmentParseStrategy())
    }

    var body: some View {
        SwiftUI.GridRow(alignment: alignment) {
            node.childrenViews()
                .environment(\.fyreStackAxis, .horizontal)
        }
    }
}
