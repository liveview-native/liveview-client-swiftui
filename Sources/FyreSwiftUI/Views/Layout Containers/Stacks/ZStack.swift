//
//  ZStack.swift
//  FyreSwiftUI
//

import SwiftUI

/// A container that lays out elements on top of each other, back to front.
struct ZStack: View {
    let node: FyreNode

    private var alignment: Alignment {
        node.attributeValue(for: "alignment", strategy: AlignmentParseStrategy()) ?? .center
    }

    var body: some View {
        SwiftUI.ZStack(alignment: alignment) {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
