//
//  LazyVStack.swift
//  FyreSwiftUI
//

import SwiftUI

/// Vertical stack that creates views lazily.
struct LazyVStack: View {
    let node: FyreNode

    private var alignment: HorizontalAlignment {
        node.attributeValue(for: "alignment", strategy: HorizontalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        node.attributeValue(for: "spacing").flatMap(Double.init).map { CGFloat($0) }
    }

    private var pinnedViews: PinnedScrollableViews {
        node.attributeValue(for: "pinnedViews", strategy: PinnedScrollableViewsParseStrategy()) ?? []
    }

    var body: some View {
        SwiftUI.LazyVStack(
            alignment: alignment,
            spacing: spacing,
            pinnedViews: pinnedViews
        ) {
            node.childrenViews()
        }
    }
}
