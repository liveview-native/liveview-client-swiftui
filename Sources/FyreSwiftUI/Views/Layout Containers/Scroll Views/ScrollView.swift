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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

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
                    .environment(\.fyreStackAxis, nil)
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
                guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
                guard let activeSession,
                      activeSession.store.node(for: node.id) === node
                else {
                    return
                }
                activeSession.geometry.updateScroll(node.id, metrics: newMetrics)
                activeSession.notifyLayoutUpdated()
            }
            .onAppear {
                guard let scrollPosition, !scrollPosition.isEmpty else { return }
                proxy.scrollTo(scrollPosition, anchor: scrollPositionAnchor)
            }
            .onChange(of: scrollPosition) { _, newValue in
                guard let newValue, !newValue.isEmpty else { return }
                proxy.scrollTo(newValue, anchor: scrollPositionAnchor)
            }
            .onChange(of: scrollPositionAnchor) { _, newAnchor in
                guard let scrollPosition, !scrollPosition.isEmpty else { return }
                proxy.scrollTo(scrollPosition, anchor: newAnchor)
            }
        }
    }
}

struct AxisSetParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> Axis.Set {
        let tokens = FyreContainerParsing.splitOptionTokens(value)
        guard !tokens.isEmpty else {
            throw FyreContainerParseError.invalidValue(value)
        }

        var result: Axis.Set = []
        for token in tokens {
            switch token {
            case "horizontal":
                result.insert(.horizontal)
            case "vertical":
                result.insert(.vertical)
            case "all":
                result.insert([.horizontal, .vertical])
            default:
                throw FyreContainerParseError.invalidValue(value)
            }
        }
        return result
    }
}

struct UnitPointParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> UnitPoint {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FyreContainerParseError.invalidValue(value)
        }

        if trimmed.contains(",") {
            var inner = trimmed
            if inner.hasPrefix("(") && inner.hasSuffix(")") {
                inner = String(inner.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let parts = inner.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count == 2 else {
                throw FyreContainerParseError.invalidValue(value)
            }
            var xToken = parts[0]
            var yToken = parts[1]
            if xToken.hasPrefix("x:") {
                xToken = xToken.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if yToken.hasPrefix("y:") {
                yToken = yToken.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let x = FyreNumberParsing.parseDouble(xToken),
                  let y = FyreNumberParsing.parseDouble(yToken)
            else {
                throw FyreContainerParseError.invalidValue(value)
            }
            return UnitPoint(x: x, y: y)
        }

        switch FyreContainerParsing.normalizeToken(trimmed) {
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
