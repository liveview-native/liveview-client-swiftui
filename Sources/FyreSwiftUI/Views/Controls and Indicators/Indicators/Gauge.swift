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

    private var rawLowerBound: Double {
        if case let .numeric(_, minVal?, _, _) = node.controlState, minVal.isFinite {
            return minVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "lowerBound") ?? node.attributeValue(for: "min")
        ) ?? 0.0
    }

    private var rawUpperBound: Double {
        if case let .numeric(_, _, maxVal?, _) = node.controlState, maxVal.isFinite {
            return maxVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "upperBound") ?? node.attributeValue(for: "max")
        ) ?? 1.0
    }

    private var safeBounds: ClosedRange<Double> {
        let low = min(rawLowerBound, rawUpperBound)
        let high = max(rawLowerBound, rawUpperBound)
        guard low.isFinite, high.isFinite else {
            return 0.0...1.0
        }
        if low < high, (high - low).isFinite {
            return low...high
        }
        let widenedHigh = low + 1.0
        if widenedHigh.isFinite, widenedHigh > low, (widenedHigh - low).isFinite {
            return low...widenedHigh
        }
        return 0.0...1.0
    }

    private var value: Double {
        let bounds = safeBounds
        if case let .numeric(val, _, _, _) = node.controlState, val.isFinite {
            return val
        }
        return FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? bounds.lowerBound
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = safeBounds
        let safeValue = value.isFinite ? value : bounds.lowerBound
        SwiftUI.Group {
            if node.hasTemplate("currentValueLabel") ||
                node.hasTemplate("minimumValueLabel") ||
                node.hasTemplate("maximumValueLabel")
            {
                SwiftUI.Gauge(
                    value: safeValue,
                    in: bounds
                ) {
                    node.childrenViews(in: "label", default: true)
                } currentValueLabel: {
                    node.childrenViews(in: "currentValueLabel", default: false)
                } minimumValueLabel: {
                    node.childrenViews(in: "minimumValueLabel", default: false)
                } maximumValueLabel: {
                    node.childrenViews(in: "maximumValueLabel", default: false)
                }
            } else {
                SwiftUI.Gauge(
                    value: safeValue,
                    in: bounds
                ) {
                    node.childrenViews(in: "label", default: true)
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
