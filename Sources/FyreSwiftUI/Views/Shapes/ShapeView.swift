//
//  ShapeView.swift
//  FyreSwiftUI
//

import CoreFoundation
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

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    var body: some View {
        switch node.tagName {
        case "Rectangle":
            render(SwiftUI.Rectangle())
        case "RoundedRectangle":
            render(SwiftUI.RoundedRectangle(fyreNode: node, session: activeSession))
        case "Circle":
            render(SwiftUI.Circle())
        case "Capsule":
            render(SwiftUI.Capsule(fyreNode: node, session: activeSession))
        case "Ellipse":
            render(SwiftUI.Ellipse())
        case "UnevenRoundedRectangle":
            render(SwiftUI.UnevenRoundedRectangle(fyreNode: node, session: activeSession))
        default:
            render(SwiftUI.Rectangle())
        }
    }

    @ViewBuilder
    private func render<S: SwiftUI.Shape>(_ shape: S) -> some View {
        if node.hasEffectiveStyle {
            parseAndReportStyle().applyToShape(shape)
        } else {
            shape
        }
    }

    private func parseAndReportStyle() -> ParsedModifierCollection {
        let parsed = activeModifierParser?.parse(for: node)
            ?? ModifierParser.parseStatic(for: node)
        if parsed.hasIssues {
            FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: node, session: activeSession)
        }
        return parsed
    }
}

@MainActor
private func resolveCornerStyle(for node: FyreNode, session: FyreTabSession?) -> RoundedCornerStyle {
    guard let raw = node.attributeValue(for: "cornerStyle") else {
        return .circular
    }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .circular }
    if let parsed = try? RoundedCornerStyleParseStrategy().parse(trimmed) {
        return parsed
    }
    FyreDiagnostics.emit(
        severity: .warning,
        category: .attribute,
        code: "FYRE-ATTR-001",
        message: "Ignored invalid cornerStyle=\"\(trimmed)\" on <\(node.tagName)> (expected 'circular' or 'continuous').",
        hint: "Use cornerStyle=\"circular\" or cornerStyle=\"continuous\".",
        node: node,
        session: session,
        dedupeKey: "shape-corner-style:\(node.id):\(trimmed)",
        deferSessionRecord: true
    )
    return .circular
}

extension SwiftUI.RoundedRectangle {
    @MainActor
    init(fyreNode node: FyreNode, session: FyreTabSession? = nil) {
        let radius = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "cornerRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? 0
        let parsedCornerSize = Self.parseCornerSize(
            node.attributeValue(for: "cornerSize"),
            node: node,
            session: session
        )
        let width = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "cornerWidth",
            session: session,
            clampNegativeToZero: true
        ) ?? parsedCornerSize?.width ?? radius
        let height = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "cornerHeight",
            session: session,
            clampNegativeToZero: true
        ) ?? parsedCornerSize?.height ?? radius
        let cornerStyle = resolveCornerStyle(for: node, session: session)

        self.init(
            cornerSize: CGSize(width: width, height: height),
            style: cornerStyle
        )
    }

    private static func parseJSONFiniteDouble(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return nil
        }
        let doubleValue = number.doubleValue
        return doubleValue.isFinite ? doubleValue : nil
    }

    @MainActor
    static func parseCornerSize(
        _ raw: String?,
        node: FyreNode? = nil,
        session: FyreTabSession? = nil
    ) -> CGSize? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        func clampDimension(_ val: Double) -> CGFloat? {
            if val < 0, let node {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Clamped negative cornerSize dimension (\(val)) to 0.",
                    hint: "Provide non-negative cornerSize dimensions (>= 0).",
                    node: node,
                    session: session,
                    dedupeKey: "shape-cornersize-neg:\(node.id):\(trimmed)",
                    deferSessionRecord: true
                )
            }
            let cg = CGFloat(max(0, val))
            return cg.isFinite ? cg : nil
        }

        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let w = parseJSONFiniteDouble(dict["width"]),
               let h = parseJSONFiniteDouble(dict["height"]),
               let cgW = clampDimension(w),
               let cgH = clampDimension(h)
            {
                return CGSize(width: cgW, height: cgH)
            }
            if let node {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Ignored invalid JSON cornerSize=\"\(trimmed)\".",
                    hint: "Provide numeric 'width' and 'height' properties in cornerSize JSON (booleans are not allowed).",
                    node: node,
                    session: session,
                    dedupeKey: "shape-cornersize:\(node.id):\(trimmed)",
                    deferSessionRecord: true
                )
            }
            return nil
        }

        let parts = trimmed.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2,
           let w = FyreNumberParsing.parseDouble(parts[0]),
           let h = FyreNumberParsing.parseDouble(parts[1]),
           let cgW = clampDimension(w),
           let cgH = clampDimension(h) {
            return CGSize(width: cgW, height: cgH)
        }
        if parts.count == 1,
           let v = FyreNumberParsing.parseDouble(parts[0]),
           let cgV = clampDimension(v) {
            return CGSize(width: cgV, height: cgV)
        }

        if let node {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored invalid cornerSize=\"\(trimmed)\".",
                hint: "Provide a finite number, \"width, height\", or {\"width\": ..., \"height\": ...}.",
                node: node,
                session: session,
                dedupeKey: "shape-cornersize:\(node.id):\(trimmed)",
                deferSessionRecord: true
            )
        }
        return nil
    }
}

extension SwiftUI.Capsule {
    @MainActor
    init(fyreNode node: FyreNode, session: FyreTabSession? = nil) {
        let cornerStyle = resolveCornerStyle(for: node, session: session)
        self.init(style: cornerStyle)
    }
}

extension SwiftUI.UnevenRoundedRectangle {
    @MainActor
    init(fyreNode node: FyreNode, session: FyreTabSession? = nil) {
        let fallback = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "cornerRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? 0
        let topLeading = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "topLeadingRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "topLeading",
            session: session,
            clampNegativeToZero: true
        ) ?? fallback
        let bottomLeading = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "bottomLeadingRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "bottomLeading",
            session: session,
            clampNegativeToZero: true
        ) ?? fallback
        let bottomTrailing = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "bottomTrailingRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "bottomTrailing",
            session: session,
            clampNegativeToZero: true
        ) ?? fallback
        let topTrailing = FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "topTrailingRadius",
            session: session,
            clampNegativeToZero: true
        ) ?? FyreNumberParsing.parseNonNegativeCGFloat(
            node: node,
            attribute: "topTrailing",
            session: session,
            clampNegativeToZero: true
        ) ?? fallback
        let cornerStyle = resolveCornerStyle(for: node, session: session)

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
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "circular":
            return .circular
        case "continuous":
            return .continuous
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
