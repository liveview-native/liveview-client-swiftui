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
/// * `total`
/// * `timerInterval:start` / `timerIntervalStart`
/// * `timerInterval:end` / `timerIntervalEnd`
/// * `countsDown`
///
/// ## Children
/// * `label` (default)
/// * `currentValueLabel`
struct ProgressView: View {
    let node: FyreNode

    private var timerIntervalStart: Date? {
        let raw = node.attributeValue(for: "timerInterval:start")
            ?? node.attributeValue(for: "timerIntervalStart")
        return raw.flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var timerIntervalEnd: Date? {
        let raw = node.attributeValue(for: "timerInterval:end")
            ?? node.attributeValue(for: "timerIntervalEnd")
        return raw.flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var countsDown: Bool {
        node.boolAttribute("countsDown")
    }

    private var value: Double? {
        if case let .numeric(val, _, _, _) = node.controlState {
            return val.isFinite ? val : nil
        }
        return FyreNumberParsing.parseDouble(node.attributeValue(for: "value"))
    }

    private var total: Double {
        guard let parsed = FyreNumberParsing.parseDouble(node.attributeValue(for: "total")),
              parsed.isFinite,
              parsed > 0 else {
            return 1.0
        }
        return parsed
    }

    var body: some View {
        SwiftUI.Group {
            if let timerIntervalStart,
               let timerIntervalEnd,
               timerIntervalStart.timeIntervalSinceReferenceDate.isFinite,
               timerIntervalEnd.timeIntervalSinceReferenceDate.isFinite,
               timerIntervalStart <= timerIntervalEnd
            {
                if node.hasTemplate("currentValueLabel") {
                    SwiftUI.ProgressView(
                        timerInterval: timerIntervalStart...timerIntervalEnd,
                        countsDown: countsDown
                    ) {
                        node.childrenViews(in: "label", default: true)
                    } currentValueLabel: {
                        node.childrenViews(in: "currentValueLabel", default: false)
                    }
                } else {
                    SwiftUI.ProgressView(
                        timerInterval: timerIntervalStart...timerIntervalEnd,
                        countsDown: countsDown
                    ) {
                        node.childrenViews(in: "label", default: true)
                    }
                }
            } else if let value, value.isFinite {
                let safeTotal = (total.isFinite && total > 0) ? total : 1.0
                let clampedValue = min(max(value, 0), safeTotal)
                if node.hasTemplate("currentValueLabel") {
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    ) {
                        node.childrenViews(in: "label", default: true)
                    } currentValueLabel: {
                        node.childrenViews(in: "currentValueLabel", default: false)
                    }
                } else {
                    SwiftUI.ProgressView(
                        value: clampedValue,
                        total: safeTotal
                    ) {
                        node.childrenViews(in: "label", default: true)
                    }
                }
            } else {
                SwiftUI.ProgressView {
                    node.childrenViews(in: "label", default: true)
                }
            }
        }
    }
}
