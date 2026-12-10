//
//  Grid.swift
//  FyreSwiftUI
//

import SwiftUI

/// Align elements along two dimensions.
struct Grid: View {
    let node: FyreNode

    private var alignment: Alignment {
        node.attributeValue(for: "alignment", strategy: AlignmentParseStrategy()) ?? .center
    }

    private var horizontalSpacing: CGFloat? {
        node.attributeValue(for: "horizontalSpacing").flatMap(Double.init).map { CGFloat($0) }
    }

    private var verticalSpacing: CGFloat? {
        node.attributeValue(for: "verticalSpacing").flatMap(Double.init).map { CGFloat($0) }
    }

    var body: some View {
        SwiftUI.Grid(
            alignment: alignment,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        ) {
            node.childrenViews()
        }
    }
}
