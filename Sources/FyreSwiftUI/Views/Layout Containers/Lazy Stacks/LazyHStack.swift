//
//  LazyHStack.swift
//  FyreSwiftUI
//

import SwiftUI

/// Horizontal stack that creates views lazily.
struct LazyHStack: View {
    let node: FyreNode

    private var alignment: VerticalAlignment {
        node.attributeValue(for: "alignment", strategy: VerticalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        node.attributeValue(for: "spacing").flatMap(Double.init).map { CGFloat($0) }
    }

    private var pinnedViews: PinnedScrollableViews {
        node.attributeValue(for: "pinnedViews", strategy: PinnedScrollableViewsParseStrategy()) ?? []
    }

    var body: some View {
        SwiftUI.LazyHStack(
            alignment: alignment,
            spacing: spacing,
            pinnedViews: pinnedViews
        ) {
            node.childrenViews()
        }
    }
}

enum FyreContainerParseError: Error, Sendable {
    case invalidValue(String)
}

struct VerticalAlignmentParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> VerticalAlignment {
        switch value {
        case "bottom":
            return .bottom
        case "center":
            return .center
        case "top":
            return .top
        case "firstTextBaseline":
            return .firstTextBaseline
        case "lastTextBaseline":
            return .lastTextBaseline
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}

struct PinnedScrollableViewsParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> PinnedScrollableViews {
        switch value {
        case "sectionFooters":
            return .sectionFooters
        case "sectionHeaders":
            return .sectionHeaders
        case "all":
            return [.sectionFooters, .sectionHeaders]
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
