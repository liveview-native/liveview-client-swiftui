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
        FyreNumberParsing.parseFiniteCGFloat(node.attributeValue(for: "spacing"))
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
                .environment(\.fyreStackAxis, .horizontal)
        }
    }
}

enum FyreContainerParseError: Error, Sendable {
    case invalidValue(String)
}

struct VerticalAlignmentParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> VerticalAlignment {
        switch FyreContainerParsing.normalizeToken(value) {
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
        let tokens = FyreContainerParsing.splitOptionTokens(value)
        guard !tokens.isEmpty else {
            throw FyreContainerParseError.invalidValue(value)
        }

        var result: PinnedScrollableViews = []
        for token in tokens {
            switch token {
            case "sectionFooters":
                result.insert(.sectionFooters)
            case "sectionHeaders":
                result.insert(.sectionHeaders)
            case "all":
                result.insert([.sectionFooters, .sectionHeaders])
            default:
                throw FyreContainerParseError.invalidValue(value)
            }
        }
        return result
    }
}
