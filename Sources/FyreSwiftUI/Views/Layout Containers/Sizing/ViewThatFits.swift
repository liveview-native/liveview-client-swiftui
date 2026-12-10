//
//  ViewThatFits.swift
//  FyreSwiftUI
//

import SwiftUI

/// Chooses the first child that fits in the available space.
struct ViewThatFits: View {
    let node: FyreNode

    private var axes: Axis.Set {
        node.attributeValue(for: "axes", strategy: AxisSetParseStrategy()) ?? [.horizontal, .vertical]
    }

    var body: some View {
        SwiftUI.ViewThatFits(in: axes) {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
