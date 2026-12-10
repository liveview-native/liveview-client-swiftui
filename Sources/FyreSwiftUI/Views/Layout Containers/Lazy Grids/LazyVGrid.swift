//
//  LazyVGrid.swift
//  FyreSwiftUI
//

import SwiftUI

/// Grid that grows vertically.
struct LazyVGrid: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var columns: [GridItem] {
        GridItemParseStrategy.resolveGridItems(
            attributeName: "columns",
            on: node,
            session: activeSession
        )
    }

    private var alignment: HorizontalAlignment {
        node.attributeValue(for: "alignment", strategy: HorizontalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        node.nonNegativeCGFloat(for: "spacing")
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
                .environment(\.fyreStackAxis, nil)
        }
    }
}

struct HorizontalAlignmentParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> HorizontalAlignment {
        switch FyreContainerParsing.normalizeToken(value) {
        case "leading":
            return .leading
        case "center":
            return .center
        case "trailing":
            return .trailing
        #if !os(tvOS) && !os(watchOS)
        case "listRowSeparatorLeading":
            return .listRowSeparatorLeading
        case "listRowSeparatorTrailing":
            return .listRowSeparatorTrailing
        #endif
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
