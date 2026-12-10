//
//  ScrollView.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// A view that lets its contents be scrolled if larger than the available space.
///
/// Reports live scroll geometry (`contentOffset`, `contentSize`, `visibleRect.size`)
/// into `session.geometry` via `.onScrollGeometryChange(for: FyreScrollMetrics.self)`.
struct ScrollView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var axes: Axis.Set {
        node.attributeValue(for: "axes", strategy: AxisSetParseStrategy()) ?? .vertical
    }

    private var showsIndicators: Bool {
        node.attributeValue(for: "showsIndicators") != "false"
    }

    private var scrollPosition: String? {
        node.attributeValue(for: "scrollPosition")
    }

    private var scrollPositionAnchor: UnitPoint? {
        node.attributeValue(for: "scrollPositionAnchor", strategy: UnitPointParseStrategy())
    }

    var body: some View {
        SwiftUI.ScrollViewReader { proxy in
            SwiftUI.ScrollView(
                axes,
                showsIndicators: showsIndicators
            ) {
                node.childrenViews()
            }
            .onScrollGeometryChange(for: FyreScrollMetrics.self) { geometry in
                func finite(_ value: CGFloat) -> Double {
                    let converted = Double(value)
                    return converted.isFinite ? converted : 0
                }
                return FyreScrollMetrics(
                    offsetX: finite(geometry.contentOffset.x),
                    offsetY: finite(geometry.contentOffset.y),
                    contentWidth: finite(geometry.contentSize.width),
                    contentHeight: finite(geometry.contentSize.height),
                    viewportWidth: finite(geometry.visibleRect.size.width),
                    viewportHeight: finite(geometry.visibleRect.size.height)
                )
            } action: { _, newMetrics in
                session?.geometry.updateScroll(node.id, metrics: newMetrics)
                session?.notifyLayoutUpdated()
            }
            .onAppear {
                guard let scrollPosition else { return }
                proxy.scrollTo(scrollPosition, anchor: scrollPositionAnchor)
            }
            .onChange(of: scrollPosition) { _, newValue in
                guard let newValue else { return }
                proxy.scrollTo(newValue, anchor: scrollPositionAnchor)
            }
        }
    }
}

struct AxisSetParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> Axis.Set {
        switch value {
        case "horizontal":
            return .horizontal
        case "vertical":
            return .vertical
        case "all":
            return [.horizontal, .vertical]
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}

struct UnitPointParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> UnitPoint {
        switch value {
        case "zero":
            return .zero
        case "center":
            return .center
        case "leading":
            return .leading
        case "trailing":
            return .trailing
        case "top":
            return .top
        case "bottom":
            return .bottom
        case "topLeading":
            return .topLeading
        case "topTrailing":
            return .topTrailing
        case "bottomLeading":
            return .bottomLeading
        case "bottomTrailing":
            return .bottomTrailing
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
