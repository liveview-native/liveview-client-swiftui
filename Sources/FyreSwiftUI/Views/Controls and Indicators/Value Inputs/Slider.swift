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

    @Environment(FyreTabSession.self) private var session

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

    private var step: Double? {
        let rawStep: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            rawStep = stepVal
        } else {
            rawStep = FyreNumberParsing.parseDouble(node.attributeValue(for: "step"))
        }
        guard let rawStep, rawStep > 0 else { return nil }
        return rawStep
    }

    private var currentValue: Double {
        if case let .numeric(val, _, _, _) = node.controlState {
            return val
        }
        return FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? lowerBound
    }

    private var value: Binding<Double> {
        Binding(
            get: { currentValue },
            set: { newValue in
                session.editControl(
                    node.id,
                    state: .numeric(
                        value: newValue,
                        min: lowerBound,
                        max: upperBound,
                        step: step
                    )
                )
            }
        )
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        session.dispatchCustomEvent(
            node.id,
            name: "editingChanged",
            detail: ["editing": isEditing]
        )
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = min(lowerBound, upperBound)...max(lowerBound, upperBound)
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
