//
//  ShapeView.swift
//  FyreSwiftUI
//

import Foundation
import SwiftUI

/// Renders SwiftUI shape elements with context-specific shape modifier chaining.
///
/// Supported case-sensitive tag names:
/// - `Rectangle`
/// - `RoundedRectangle`
/// - `Circle`
/// - `Capsule`
/// - `Ellipse`
/// - `UnevenRoundedRectangle`
struct ShapeView: View {
    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser

    var body: some View {
        switch node.tagName {
        case "Rectangle":
            render(SwiftUI.Rectangle())
        case "RoundedRectangle":
            render(SwiftUI.RoundedRectangle(fyreNode: node))
        case "Circle":
            render(SwiftUI.Circle())
        case "Capsule":
            render(SwiftUI.Capsule(fyreNode: node))
        case "Ellipse":
            render(SwiftUI.Ellipse())
        case "UnevenRoundedRectangle":
            render(SwiftUI.UnevenRoundedRectangle(fyreNode: node))
        default:
            render(SwiftUI.Rectangle())
        }
    }

    @ViewBuilder
    private func render<S: SwiftUI.Shape>(_ shape: S) -> some View {
        if let style = node.style, !style.isEmpty {
            modifierParser.parse(style).applyToShape(shape)
        } else {
            shape
        }
    }
}

extension SwiftUI.RoundedRectangle {
    @MainActor
    init(fyreNode node: FyreNode) {
        let radius = node.attributeValue(for: "cornerRadius").flatMap(Double.init).map({ CGFloat($0) }) ?? 0
        let parsedCornerSize = Self.parseCornerSize(node.attributeValue(for: "cornerSize"))
        let width = node.attributeValue(for: "cornerWidth").flatMap(Double.init).map({ CGFloat($0) })
            ?? parsedCornerSize?.width
            ?? radius
        let height = node.attributeValue(for: "cornerHeight").flatMap(Double.init).map({ CGFloat($0) })
            ?? parsedCornerSize?.height
            ?? radius
        let cornerStyle = node.attributeValue(for: "cornerStyle", strategy: RoundedCornerStyleParseStrategy())
            ?? node.attributeValue(for: "style", strategy: RoundedCornerStyleParseStrategy())
            ?? .circular

        self.init(
            cornerSize: CGSize(width: width, height: height),
            style: cornerStyle
        )
    }

    private static func parseCornerSize(_ raw: String?) -> CGSize? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            let w = (dict["width"] as? Double) ?? (dict["width"] as? Int).map(Double.init)
            let h = (dict["height"] as? Double) ?? (dict["height"] as? Int).map(Double.init)
            if let w, let h {
                return CGSize(width: CGFloat(w), height: CGFloat(h))
            }
        }
        let parts = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]) {
            return CGSize(width: CGFloat(w), height: CGFloat(h))
        }
        if parts.count == 1, let v = Double(parts[0]) {
            return CGSize(width: CGFloat(v), height: CGFloat(v))
        }
        return nil
    }
}

extension SwiftUI.Capsule {
    @MainActor
    init(fyreNode node: FyreNode) {
        let cornerStyle = node.attributeValue(for: "cornerStyle", strategy: RoundedCornerStyleParseStrategy())
            ?? node.attributeValue(for: "style", strategy: RoundedCornerStyleParseStrategy())
            ?? .circular
        self.init(style: cornerStyle)
    }
}

extension SwiftUI.UnevenRoundedRectangle {
    @MainActor
    init(fyreNode node: FyreNode) {
        let fallback = node.attributeValue(for: "cornerRadius").flatMap(Double.init).map({ CGFloat($0) }) ?? 0
        let topLeading = (node.attributeValue(for: "topLeadingRadius") ?? node.attributeValue(for: "topLeading"))
            .flatMap(Double.init).map({ CGFloat($0) }) ?? fallback
        let bottomLeading = (node.attributeValue(for: "bottomLeadingRadius") ?? node.attributeValue(for: "bottomLeading"))
            .flatMap(Double.init).map({ CGFloat($0) }) ?? fallback
        let bottomTrailing = (node.attributeValue(for: "bottomTrailingRadius") ?? node.attributeValue(for: "bottomTrailing"))
            .flatMap(Double.init).map({ CGFloat($0) }) ?? fallback
        let topTrailing = (node.attributeValue(for: "topTrailingRadius") ?? node.attributeValue(for: "topTrailing"))
            .flatMap(Double.init).map({ CGFloat($0) }) ?? fallback
        let cornerStyle = node.attributeValue(for: "cornerStyle", strategy: RoundedCornerStyleParseStrategy())
            ?? node.attributeValue(for: "style", strategy: RoundedCornerStyleParseStrategy())
            ?? .circular

        self.init(
            cornerRadii: RectangleCornerRadii(
                topLeading: topLeading,
                bottomLeading: bottomLeading,
                bottomTrailing: bottomTrailing,
                topTrailing: topTrailing
            ),
            style: cornerStyle
        )
    }
}

/// A style for rounded corners (`circular` or `continuous`).
struct RoundedCornerStyleParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> RoundedCornerStyle {
        switch value {
        case "circular":
            return .circular
        case "continuous":
            return .continuous
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
