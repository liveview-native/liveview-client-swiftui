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

    private var value: Double {
        if case let .numeric(val, _, _, _) = node.controlState {
            return val
        }
        return FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? 0.0
    }

    private var lowerBound: Double {
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            return minVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "lowerBound") ?? node.attributeValue(for: "min")
        ) ?? 0.0
    }

    private var upperBound: Double {
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            return maxVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "upperBound") ?? node.attributeValue(for: "max")
        ) ?? 1.0
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = min(lowerBound, upperBound)...max(lowerBound, upperBound)
        SwiftUI.Group {
            if node.hasTemplate("currentValueLabel") ||
                node.hasTemplate("minimumValueLabel") ||
                node.hasTemplate("maximumValueLabel")
            {
                SwiftUI.Gauge(
                    value: value,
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
                    value: value,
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
