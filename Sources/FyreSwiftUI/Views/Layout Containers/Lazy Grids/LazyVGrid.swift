//
//  LazyVGrid.swift
//  FyreSwiftUI
//

import SwiftUI

/// Grid that grows vertically.
struct LazyVGrid: View {
    let node: FyreNode

    private var columns: [GridItem] {
        node.attributeValue(for: "columns", strategy: GridItemParseStrategy()) ?? []
    }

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
        SwiftUI.LazyVGrid(
            columns: columns,
            alignment: alignment,
            spacing: spacing,
            pinnedViews: pinnedViews
        ) {
            node.childrenViews()
        }
    }
}

struct HorizontalAlignmentParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> HorizontalAlignment {
        switch value {
        case "leading":
            return .leading
        case "center":
            return .center
        case "trailing":
            return .trailing
        case "listRowSeparatorLeading":
            return .listRowSeparatorLeading
        case "listRowSeparatorTrailing":
            return .listRowSeparatorTrailing
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
