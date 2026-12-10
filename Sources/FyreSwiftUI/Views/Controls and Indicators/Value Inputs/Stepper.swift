//
//  Stepper.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A form element for incrementing or decrementing a value within optional bounds.
///
/// ## Attributes
/// * `value`
/// * `step`
/// * `lowerBound` / `min`
/// * `upperBound` / `max`
struct Stepper: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session

    private var step: Double {
        let parsed: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            parsed = stepVal
        } else {
            parsed = FyreNumberParsing.parseDouble(node.attributeValue(for: "step"))
        }
        guard let parsed, parsed > 0 else { return 1.0 }
        return parsed
    }

    private var lowerBound: Double? {
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            return minVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "lowerBound") ?? node.attributeValue(for: "min")
        )
    }

    private var upperBound: Double? {
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            return maxVal
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "upperBound") ?? node.attributeValue(for: "max")
        )
    }

    private var currentValue: Double {
        if case let .numeric(val, _, _, _) = node.controlState {
            return val
        }
        return FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? lowerBound ?? 0.0
    }

    private var canIncrement: Bool {
        guard let upperBound else { return true }
        return currentValue < upperBound
    }

    private var canDecrement: Bool {
        guard let lowerBound else { return true }
        return currentValue > lowerBound
    }

    private func handleIncrement() {
        let next = upperBound.map { min(currentValue + step, $0) } ?? (currentValue + step)
        session.editControl(
            node.id,
            state: .numeric(value: next, min: lowerBound, max: upperBound, step: step)
        )
        session.dispatchCustomEvent(
            node.id,
            name: "increment",
            detail: ["value": next, "step": step]
        )
    }

    private func handleDecrement() {
        let next = lowerBound.map { max(currentValue - step, $0) } ?? (currentValue - step)
        session.editControl(
            node.id,
            state: .numeric(value: next, min: lowerBound, max: upperBound, step: step)
        )
        session.dispatchCustomEvent(
            node.id,
            name: "decrement",
            detail: ["value": next, "step": step]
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
        let onIncrement: (() -> Void)? = canIncrement ? { handleIncrement() } : nil
        let onDecrement: (() -> Void)? = canDecrement ? { handleDecrement() } : nil
        SwiftUI.Stepper(
            label: {
                node.childrenViews()
            },
            onIncrement: onIncrement,
            onDecrement: onDecrement,
            onEditingChanged: { isEditing in
                handleEditingChanged(isEditing)
            }
        )
        #else
        EmptyView()
        #endif
    }
}
