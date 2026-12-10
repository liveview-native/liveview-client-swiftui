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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    @MainActor
    static func resolveStep(for node: FyreNode, session: FyreTabSession?) -> Double {
        let parsed: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            parsed = stepVal
        } else {
            parsed = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "step", session: session)
        }
        guard let parsed else { return 1.0 }
        guard parsed.isFinite, parsed > 0 else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-positive Stepper step=\"\(parsed)\" (must be > 0) — fell back to 1.0.",
                hint: "Provide a positive finite value (> 0) for 'step' on <Stepper>.",
                node: node,
                session: session,
                dedupeKey: "stepper-step:\(node.id):\(parsed)",
                deferSessionRecord: true
            )
            return 1.0
        }
        return parsed
    }

    @MainActor
    static func resolveBounds(
        for node: FyreNode,
        session: FyreTabSession?
    ) -> (lower: Double?, upper: Double?) {
        let rawLower: Double?
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            rawLower = minVal.isFinite ? minVal : nil
        } else {
            rawLower = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "lowerBound", session: session)
                ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "min", session: session)
        }

        let rawUpper: Double?
        if case let .numeric(_, _, maxVal?, _) = node.controlState {
            rawUpper = maxVal.isFinite ? maxVal : nil
        } else {
            rawUpper = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "upperBound", session: session)
                ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "max", session: session)
        }

        if let low = rawLower, let high = rawUpper {
            if low > high {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Normalized inverted Stepper range (\(low)...\(high)) to \(high)...\(low).",
                    hint: "Ensure 'lowerBound'/'min' is less than or equal to 'upperBound'/'max' on <Stepper>.",
                    node: node,
                    session: session,
                    dedupeKey: "stepper-inv:\(node.id):\(low):\(high)",
                    deferSessionRecord: true
                )
                return (high, low)
            }
            return (low, high)
        }
        return (rawLower, rawUpper)
    }

    @MainActor
    static func resolveCurrentValue(
        for node: FyreNode,
        lowerBound: Double?,
        session: FyreTabSession?
    ) -> Double {
        let raw: Double
        if case let .numeric(val, _, _, _) = node.controlState {
            if val.isFinite {
                raw = val
            } else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Ignored non-finite Stepper control state value (\(val)).",
                    hint: "Provide a finite number for <Stepper> value.",
                    node: node,
                    session: session,
                    dedupeKey: "stepper-val-state:\(node.id)",
                    deferSessionRecord: true
                )
                raw = lowerBound ?? 0.0
            }
        } else {
            raw = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "value", session: session)
                ?? lowerBound
                ?? 0.0
        }
        return raw.isFinite ? raw : (lowerBound ?? 0.0)
    }

    /// Builds the updated `.numeric` control state without freezing attribute-sourced
    /// `min`/`max`/`step` into `node.controlState`.
    @MainActor
    static func updatedControlState(for node: FyreNode, value: Double) -> FyreControlState {
        if case let .numeric(_, existingMin, existingMax, existingStep) = node.controlState {
            return .numeric(value: value, min: existingMin, max: existingMax, step: existingStep)
        }
        return .numeric(value: value, min: nil, max: nil, step: nil)
    }

    private func handleIncrement() {
        guard !isDisabled else { return }
        let bounds = Self.resolveBounds(for: node, session: activeSession)
        let step = Self.resolveStep(for: node, session: activeSession)
        let current = Self.resolveCurrentValue(for: node, lowerBound: bounds.lower, session: activeSession)
        let candidate = current + step
        let rawNext = bounds.upper.map { candidate.isFinite ? min(candidate, $0) : $0 } ?? candidate
        guard rawNext.isFinite else { return }
        let next = bounds.lower.map { max(rawNext, $0) } ?? rawNext
        guard next != current else { return }
        FyreControlHelpers.editControl(
            node,
            state: Self.updatedControlState(for: node, value: next),
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
        FyreControlHelpers.dispatchCustomEvent(
            node,
            name: "increment",
            detail: ["value": next, "step": step],
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    private func handleDecrement() {
        guard !isDisabled else { return }
        let bounds = Self.resolveBounds(for: node, session: activeSession)
        let step = Self.resolveStep(for: node, session: activeSession)
        let current = Self.resolveCurrentValue(for: node, lowerBound: bounds.lower, session: activeSession)
        let candidate = current - step
        let rawNext = bounds.lower.map { candidate.isFinite ? max(candidate, $0) : $0 } ?? candidate
        guard rawNext.isFinite else { return }
        let next = bounds.upper.map { min(rawNext, $0) } ?? rawNext
        guard next != current else { return }
        FyreControlHelpers.editControl(
            node,
            state: Self.updatedControlState(for: node, value: next),
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
        FyreControlHelpers.dispatchCustomEvent(
            node,
            name: "decrement",
            detail: ["value": next, "step": step],
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        guard !isDisabled else { return }
        FyreControlHelpers.dispatchCustomEvent(
            node,
            name: "editingChanged",
            detail: ["editing": isEditing],
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = Self.resolveBounds(for: node, session: activeSession)
        let _ = Self.resolveStep(for: node, session: activeSession)
        let current = Self.resolveCurrentValue(for: node, lowerBound: bounds.lower, session: activeSession)
        let canIncrement = !isDisabled && (bounds.upper.map { current < $0 } ?? true)
        let canDecrement = !isDisabled && (bounds.lower.map { current > $0 } ?? true)
        let onIncrement: (() -> Void)? = canIncrement ? { handleIncrement() } : nil
        let onDecrement: (() -> Void)? = canDecrement ? { handleDecrement() } : nil

        SwiftUI.Stepper(
            label: {
                node.childrenViews()
                    .environment(\.fyreStackAxis, nil)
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
