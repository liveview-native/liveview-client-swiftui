//
//  Gauge.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays a value within a range.
///
/// ## Attributes
/// * `value`
/// * `in` (`"0...1"` or `"0..<100"`)
/// * `lowerBound` / `min`
/// * `upperBound` / `max`
///
/// ## Children
/// * `label` (default)
/// * `currentValueLabel`
/// * `minimumValueLabel`
/// * `maximumValueLabel`
struct Gauge: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    @MainActor
    static func resolveBounds(for node: FyreNode, session: FyreTabSession?) -> ClosedRange<Double> {
        var cachedInRange: (lower: Double, upper: Double)?? = nil
        func resolvedInRange() -> (lower: Double, upper: Double)? {
            if let cached = cachedInRange {
                return cached
            }
            let parsed = FyreNumberParsing.parseNumericRange(node: node, attribute: "in", session: session)
            cachedInRange = .some(parsed)
            return parsed
        }

        let rawLower: Double
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            if minVal.isFinite {
                rawLower = minVal
            } else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Ignored non-finite Gauge lowerBound control state (\(minVal)) — fell back to 0.0.",
                    hint: "Provide a finite number for Gauge minimum bound.",
                    node: node,
                    session: session,
                    dedupeKey: "gauge-min-state:\(node.id)",
                    deferSessionRecord: true
                )
                rawLower = 0.0
            }
        } else {
            rawLower = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "lowerBound", session: session)
                ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "min", session: session)
                ?? resolvedInRange()?.lower
                ?? 0.0
        }

        let rawUpper: Double
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            if maxVal.isFinite {
                rawUpper = maxVal
            } else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Ignored non-finite Gauge upperBound control state (\(maxVal)).",
                    hint: "Provide a finite number for Gauge maximum bound.",
                    node: node,
                    session: session,
                    dedupeKey: "gauge-max-state:\(node.id)",
                    deferSessionRecord: true
                )
                let defaultUpper = max(rawLower + 1.0, 1.0)
                rawUpper = defaultUpper.isFinite ? defaultUpper : 1.0
            }
        } else if let parsed = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "upperBound", session: session)
            ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "max", session: session)
            ?? resolvedInRange()?.upper {
            rawUpper = parsed
        } else {
            let defaultUpper = max(rawLower + 1.0, 1.0)
            rawUpper = defaultUpper.isFinite ? defaultUpper : 1.0
        }

        if rawLower > rawUpper {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Normalized inverted Gauge range (\(rawLower)...\(rawUpper)) to \(rawUpper)...\(rawLower).",
                hint: "Ensure 'lowerBound'/'min' is less than 'upperBound'/'max' on <Gauge>.",
                node: node,
                session: session,
                dedupeKey: "gauge-inv:\(node.id):\(rawLower):\(rawUpper)",
                deferSessionRecord: true
            )
        }

        let low = min(rawLower, rawUpper)
        let high = max(rawLower, rawUpper)
        guard low.isFinite, high.isFinite else {
            return 0.0...1.0
        }
        if low < high, (high - low).isFinite {
            return low...high
        }

        FyreDiagnostics.emit(
            severity: .warning,
            category: .attribute,
            code: "FYRE-ATTR-001",
            message: "Widened degenerate or non-finite Gauge range (\(low)...\(high)).",
            hint: "Ensure 'lowerBound' is strictly less than 'upperBound' with a finite span on <Gauge>.",
            node: node,
            session: session,
            dedupeKey: "gauge-span:\(node.id):\(low):\(high)",
            deferSessionRecord: true
        )
        let widenedHigh = low + 1.0
        if widenedHigh.isFinite, widenedHigh > low, (widenedHigh - low).isFinite {
            return low...widenedHigh
        }
        return 0.0...1.0
    }

    private func computeSafeBounds() -> ClosedRange<Double> {
        Self.resolveBounds(for: node, session: activeSession)
    }

    private func resolveValue(in bounds: ClosedRange<Double>) -> Double {
        if case let .numeric(val, _, _, _) = node.controlState {
            if val.isFinite {
                return val
            }
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-finite Gauge control state value (\(val)) — fell back to \(bounds.lowerBound).",
                hint: "Provide a finite number for <Gauge> value.",
                node: node,
                session: activeSession,
                dedupeKey: "gauge-val-state:\(node.id)",
                deferSessionRecord: true
            )
            return bounds.lowerBound
        }
        return FyreNumberParsing.parseFiniteDouble(node: node, attribute: "value", session: activeSession)
            ?? bounds.lowerBound
    }

    private func bucketChildren() -> (
        label: [FyreNode],
        currentValue: [FyreNode],
        minValue: [FyreNode],
        maxValue: [FyreNode]
    ) {
        var label: [FyreNode] = []
        var currentValue: [FyreNode] = []
        var minValue: [FyreNode] = []
        var maxValue: [FyreNode] = []
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
            case nil, "label":
                label.append(child)
            case "currentValueLabel":
                currentValue.append(child)
            case "minimumValueLabel":
                minValue.append(child)
            case "maximumValueLabel":
                maxValue.append(child)
            default:
                break
            }
        }
        return (label, currentValue, minValue, maxValue)
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = computeSafeBounds()
        let safeValue = resolveValue(in: bounds)
        let buckets = bucketChildren()
        let labelItems = FyreNode.disambiguatedChildren(buckets.label)
        let currentItems = FyreNode.disambiguatedChildren(buckets.currentValue)
        let minItems = FyreNode.disambiguatedChildren(buckets.minValue)
        let maxItems = FyreNode.disambiguatedChildren(buckets.maxValue)
        let hasCurrent = !currentItems.isEmpty
        let hasBounds = !minItems.isEmpty || !maxItems.isEmpty

        SwiftUI.Group {
            switch (hasCurrent, hasBounds) {
            case (false, false):
                SwiftUI.Gauge(value: safeValue, in: bounds) {
                    ForEach(labelItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                }
            case (true, false):
                SwiftUI.Gauge(value: safeValue, in: bounds) {
                    ForEach(labelItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } currentValueLabel: {
                    ForEach(currentItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                }
            case (false, true):
                SwiftUI.Gauge(value: safeValue, in: bounds) {
                    ForEach(labelItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } currentValueLabel: {
                    EmptyView()
                } minimumValueLabel: {
                    ForEach(minItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } maximumValueLabel: {
                    ForEach(maxItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                }
            case (true, true):
                SwiftUI.Gauge(value: safeValue, in: bounds) {
                    ForEach(labelItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } currentValueLabel: {
                    ForEach(currentItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } minimumValueLabel: {
                    ForEach(minItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } maximumValueLabel: {
                    ForEach(maxItems) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
