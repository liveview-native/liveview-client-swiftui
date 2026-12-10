//
//  ProgressView.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays progress toward a target value or across a timer interval.
///
/// ## Attributes
/// * `value`
/// * `total` / `max`
/// * `timerInterval:start` / `timerIntervalStart`
/// * `timerInterval:end` / `timerIntervalEnd`
/// * `countsDown`
///
/// ## Children
/// * `label` (default)
/// * `currentValueLabel`
struct ProgressView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private func resolveTimerInterval() -> ClosedRange<Date>? {
        let start = node.attributeValue(for: "timerInterval:start").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "timerIntervalStart").flatMap(FyreDateParsing.parseISO8601DateTime)
        let end = node.attributeValue(for: "timerInterval:end").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "timerIntervalEnd").flatMap(FyreDateParsing.parseISO8601DateTime)

        guard let start, let end,
              start.timeIntervalSinceReferenceDate.isFinite,
              end.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }

        if start > end {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Normalized inverted ProgressView timerInterval (start > end).",
                hint: "Ensure 'timerInterval:start' is earlier than or equal to 'timerInterval:end'.",
                node: node,
                session: activeSession,
                dedupeKey: "progress-timer-inv:\(node.id):\(start.timeIntervalSinceReferenceDate):\(end.timeIntervalSinceReferenceDate)",
                deferSessionRecord: true
            )
            return end...start
        }
        return start...end
    }

    private var countsDown: Bool {
        node.boolAttribute("countsDown")
    }

    private func resolveValue() -> Double? {
        if case let .numeric(val, _, _, _) = node.controlState {
            if val.isFinite {
                return val
            }
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-finite ProgressView control state value (\(val)).",
                hint: "Provide a finite number for <ProgressView> value.",
                node: node,
                session: activeSession,
                dedupeKey: "progress-val-state:\(node.id)",
                deferSessionRecord: true
            )
            return nil
        }
        return FyreNumberParsing.parseFiniteDouble(node: node, attribute: "value", session: activeSession)
    }

    private func resolveTotal() -> Double {
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            if maxVal.isFinite && maxVal > 0 {
                return maxVal
            }
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-positive ProgressView max control state (\(maxVal)) — fell back to 1.0.",
                hint: "Provide a finite positive total/max value (> 0) for <ProgressView>.",
                node: node,
                session: activeSession,
                dedupeKey: "progress-total-state:\(node.id):\(maxVal)",
                deferSessionRecord: true
            )
            return 1.0
        }

        let parsed = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "total", session: activeSession)
            ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "max", session: activeSession)
        guard let parsed else { return 1.0 }
        guard parsed > 0 else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-positive ProgressView total=\"\(parsed)\" (must be > 0) — fell back to 1.0.",
                hint: "Provide a positive total value (> 0) on <ProgressView>.",
                node: node,
                session: activeSession,
                dedupeKey: "progress-total:\(node.id):\(parsed)",
                deferSessionRecord: true
            )
            return 1.0
        }
        return parsed
    }

    private func bucketChildren() -> (label: [FyreNode], currentValue: [FyreNode]) {
        var label: [FyreNode] = []
        var currentValue: [FyreNode] = []
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
            case nil, "label":
                label.append(child)
            case "currentValueLabel":
                currentValue.append(child)
            default:
                break
            }
        }
        return (label, currentValue)
    }

    var body: some View {
        let buckets = bucketChildren()
        let labelItems = FyreNode.disambiguatedChildren(buckets.label)
        let currentItems = FyreNode.disambiguatedChildren(buckets.currentValue)
        let hasLabel = !labelItems.isEmpty
        let hasCurrent = !currentItems.isEmpty

        SwiftUI.Group {
            if let interval = resolveTimerInterval() {
                switch (hasLabel, hasCurrent) {
                case (false, false):
                    SwiftUI.ProgressView(
                        timerInterval: interval,
                        countsDown: countsDown
                    )
                case (true, false):
                    SwiftUI.ProgressView(
                        timerInterval: interval,
                        countsDown: countsDown
                    ) {
                        ForEach(labelItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                case (false, true):
                    SwiftUI.ProgressView(
                        timerInterval: interval,
                        countsDown: countsDown
                    ) {
                        EmptyView()
                    } currentValueLabel: {
                        ForEach(currentItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                case (true, true):
                    SwiftUI.ProgressView(
                        timerInterval: interval,
                        countsDown: countsDown
                    ) {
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
                }
            } else if let value = resolveValue() {
                let safeTotal = resolveTotal()
                let clampedValue = min(max(value, 0), safeTotal)
                switch (hasLabel, hasCurrent) {
                case (false, false):
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    )
                case (true, false):
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    ) {
                        ForEach(labelItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                case (false, true):
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    ) {
                        EmptyView()
                    } currentValueLabel: {
                        ForEach(currentItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                case (true, true):
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    ) {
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
                }
            } else {
                // Evaluate total even when value is invalid (e.g. value="NaN" total="0")
                // so invalid total diagnostics are still surfaced.
                let _ = resolveTotal()
                if hasLabel {
                    SwiftUI.ProgressView {
                        ForEach(labelItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                } else {
                    SwiftUI.ProgressView()
                }
            }
        }
    }
}
