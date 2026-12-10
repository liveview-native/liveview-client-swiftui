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

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var step: Double {
        let parsed: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            parsed = stepVal
        } else {
            parsed = FyreNumberParsing.parseDouble(node.attributeValue(for: "step"))
        }
        guard let parsed, parsed.isFinite, parsed > 0 else { return 1.0 }
        return parsed
    }

    private var rawLowerBound: Double? {
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            return minVal.isFinite ? minVal : nil
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "lowerBound") ?? node.attributeValue(for: "min")
        )
    }

    private var rawUpperBound: Double? {
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            return maxVal.isFinite ? maxVal : nil
        }
        return FyreNumberParsing.parseDouble(
            node.attributeValue(for: "upperBound") ?? node.attributeValue(for: "max")
        )
    }

    private var normalizedBounds: (lower: Double?, upper: Double?) {
        let low = rawLowerBound
        let high = rawUpperBound
        if let low, let high {
            return (min(low, high), max(low, high))
        }
        return (low, high)
    }

    private var lowerBound: Double? {
        normalizedBounds.lower
    }

    private var upperBound: Double? {
        normalizedBounds.upper
    }

    private var currentValue: Double {
        let raw: Double
        if case let .numeric(val, _, _, _) = node.controlState, val.isFinite {
            raw = val
        } else {
            raw = FyreNumberParsing.parseDouble(node.attributeValue(for: "value")) ?? lowerBound ?? 0.0
        }
        return raw.isFinite ? raw : (lowerBound ?? 0.0)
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
        let candidate = currentValue + step
        let rawNext = upperBound.map { candidate.isFinite ? min(candidate, $0) : $0 } ?? candidate
        guard rawNext.isFinite else { return }
        let next = lowerBound.map { max(rawNext, $0) } ?? rawNext
        session?.editControl(
            node.id,
            state: .numeric(value: next, min: lowerBound, max: upperBound, step: step)
        )
        session?.dispatchCustomEvent(
            node.id,
            name: "increment",
            detail: ["value": next, "step": step]
        )
    }

    private func handleDecrement() {
        let candidate = currentValue - step
        let rawNext = lowerBound.map { candidate.isFinite ? max(candidate, $0) : $0 } ?? candidate
        guard rawNext.isFinite else { return }
        let next = upperBound.map { min(rawNext, $0) } ?? rawNext
        session?.editControl(
            node.id,
            state: .numeric(value: next, min: lowerBound, max: upperBound, step: step)
        )
        session?.dispatchCustomEvent(
            node.id,
            name: "decrement",
            detail: ["value": next, "step": step]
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
