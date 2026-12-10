//
//  Slider.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A form element for selecting a numeric value within a range.
///
/// ## Attributes
/// * `value`
/// * `lowerBound` / `min`
/// * `upperBound` / `max`
/// * `step`
///
/// ## Children
/// * `label` (default)
/// * `minimumValueLabel`
/// * `maximumValueLabel`
struct Slider: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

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

    private var step: Double? {
        let rawStep: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            rawStep = stepVal
        } else {
            rawStep = FyreNumberParsing.parseDouble(node.attributeValue(for: "step"))
        }
        guard let rawStep, rawStep.isFinite, rawStep > 0 else { return nil }
        return rawStep
    }

    private var currentValue: Double {
        let bounds = safeBounds
        let raw: Double
        if case let .numeric(val, _, _, _) = node.controlState, val.isFinite {
            raw = val
        } else {
            raw = FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? bounds.lowerBound
        }
        guard raw.isFinite else { return bounds.lowerBound }
        return min(max(raw, bounds.lowerBound), bounds.upperBound)
    }

    private var value: Binding<Double> {
        Binding(
            get: { currentValue },
            set: { newValue in
                guard newValue.isFinite else { return }
                let bounds = safeBounds
                let clamped = min(max(newValue, bounds.lowerBound), bounds.upperBound)
                session?.editControl(
                    node.id,
                    state: .numeric(
                        value: clamped,
                        min: bounds.lowerBound,
                        max: bounds.upperBound,
                        step: step
                    )
                )
            }
        )
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        session?.dispatchCustomEvent(
            node.id,
            name: "editingChanged",
            detail: ["editing": isEditing]
        )
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = safeBounds
        let hasBoundaryLabels = node.hasTemplate("minimumValueLabel") || node.hasTemplate("maximumValueLabel")

        SwiftUI.Group {
            if let step {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: value,
                        in: bounds,
                        step: step,
                        label: {
                            node.childrenViews(in: "label", default: true)
                        },
                        minimumValueLabel: {
                            node.childrenViews(in: "minimumValueLabel", default: false)
                        },
                        maximumValueLabel: {
                            node.childrenViews(in: "maximumValueLabel", default: false)
                        },
                        onEditingChanged: handleEditingChanged
                    )
                } else {
                    SwiftUI.Slider(
                        value: value,
                        in: bounds,
                        step: step,
                        onEditingChanged: handleEditingChanged
                    ) {
                        node.childrenViews(in: "label", default: true)
                    }
                }
            } else {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: value,
                        in: bounds,
                        label: {
                            node.childrenViews(in: "label", default: true)
                        },
                        minimumValueLabel: {
                            node.childrenViews(in: "minimumValueLabel", default: false)
                        },
                        maximumValueLabel: {
                            node.childrenViews(in: "maximumValueLabel", default: false)
                        },
                        onEditingChanged: handleEditingChanged
                    )
                } else {
                    SwiftUI.Slider(
                        value: value,
                        in: bounds,
                        onEditingChanged: handleEditingChanged
                    ) {
                        node.childrenViews(in: "label", default: true)
                    }
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
