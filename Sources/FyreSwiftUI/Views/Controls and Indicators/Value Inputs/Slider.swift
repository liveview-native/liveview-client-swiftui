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
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    @MainActor
    static func resolveBounds(for node: FyreNode, session: FyreTabSession?) -> ClosedRange<Double> {
        let rawLower: Double
        if case let .numeric(_, minVal?, _, _) = node.controlState {
            if minVal.isFinite {
                rawLower = minVal
            } else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Ignored non-finite Slider lowerBound control state (\(minVal)) — fell back to 0.0.",
                    hint: "Provide a finite number for Slider lower bound.",
                    node: node,
                    session: session,
                    dedupeKey: "slider-min-state:\(node.id)",
                    deferSessionRecord: true
                )
                rawLower = 0.0
            }
        } else {
            rawLower = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "lowerBound", session: session)
                ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "min", session: session)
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
                    message: "Ignored non-finite Slider upperBound control state (\(maxVal)).",
                    hint: "Provide a finite number for Slider upper bound.",
                    node: node,
                    session: session,
                    dedupeKey: "slider-max-state:\(node.id)",
                    deferSessionRecord: true
                )
                let fallback = max(rawLower + 1.0, 1.0)
                rawUpper = fallback.isFinite ? fallback : 1.0
            }
        } else if let parsedUpper = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "upperBound", session: session)
            ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "max", session: session) {
            rawUpper = parsedUpper
        } else {
            let fallback = max(rawLower + 1.0, 1.0)
            rawUpper = fallback.isFinite ? fallback : 1.0
        }

        if rawLower > rawUpper {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Normalized inverted Slider range (\(rawLower)...\(rawUpper)) to \(rawUpper)...\(rawLower).",
                hint: "Ensure 'lowerBound'/'min' is less than 'upperBound'/'max' on <Slider>.",
                node: node,
                session: session,
                dedupeKey: "slider-inv:\(node.id):\(rawLower):\(rawUpper)",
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
            message: "Widened degenerate or non-finite Slider range (\(low)...\(high)).",
            hint: "Ensure 'lowerBound' is strictly less than 'upperBound' with a finite span on <Slider>.",
            node: node,
            session: session,
            dedupeKey: "slider-span:\(node.id):\(low):\(high)",
            deferSessionRecord: true
        )
        let widenedHigh = low + 1.0
        if widenedHigh.isFinite, widenedHigh > low, (widenedHigh - low).isFinite {
            return low...widenedHigh
        }
        return 0.0...1.0
    }

    @MainActor
    static func resolveStep(
        for node: FyreNode,
        in bounds: ClosedRange<Double>,
        session: FyreTabSession?
    ) -> Double? {
        let rawStep: Double?
        if case let .numeric(_, _, _, stepVal?) = node.controlState {
            rawStep = stepVal
        } else {
            rawStep = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "step", session: session)
        }
        guard let rawStep else { return nil }

        let span = bounds.upperBound - bounds.lowerBound
        guard rawStep.isFinite,
              rawStep > 0,
              rawStep <= span,
              (span / rawStep).isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored invalid Slider step=\"\(rawStep)\" for range \(bounds.lowerBound)...\(bounds.upperBound).",
                hint: "Provide a positive finite step <= (upperBound - lowerBound) with a finite step count.",
                node: node,
                session: session,
                dedupeKey: "slider-step:\(node.id):\(rawStep):\(bounds.lowerBound):\(bounds.upperBound)",
                deferSessionRecord: true
            )
            return nil
        }
        return rawStep
    }

    @MainActor
    static func resolveCurrentValue(
        for node: FyreNode,
        in bounds: ClosedRange<Double>,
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
                    message: "Ignored non-finite Slider control state value (\(val)) — fell back to \(bounds.lowerBound).",
                    hint: "Provide a finite number for <Slider> value.",
                    node: node,
                    session: session,
                    dedupeKey: "slider-val-state:\(node.id)",
                    deferSessionRecord: true
                )
                raw = bounds.lowerBound
            }
        } else {
            raw = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "value", session: session)
                ?? bounds.lowerBound
        }
        guard raw.isFinite else { return bounds.lowerBound }
        return min(max(raw, bounds.lowerBound), bounds.upperBound)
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

    private func valueBinding(bounds: ClosedRange<Double>, current: Double) -> Binding<Double> {
        Binding(
            get: { current },
            set: { newValue in
                guard !isDisabled, newValue.isFinite else { return }
                let clamped = min(max(newValue, bounds.lowerBound), bounds.upperBound)
                guard clamped != current else { return }
                activeSession?.editControl(
                    node.id,
                    state: Self.updatedControlState(for: node, value: clamped)
                )
            }
        )
    }

    private func handleEditingChanged(_ isEditing: Bool) {
        guard !isDisabled else { return }
        activeSession?.dispatchCustomEvent(
            node.id,
            name: "editingChanged",
            detail: ["editing": isEditing]
        )
    }

    private func bucketChildren() -> (
        label: [FyreNode],
        minLabel: [FyreNode],
        maxLabel: [FyreNode]
    ) {
        var label: [FyreNode] = []
        var minLabel: [FyreNode] = []
        var maxLabel: [FyreNode] = []
        for child in node.children {
            switch child.attributes["template"] {
            case nil, "label":
                label.append(child)
            case "minimumValueLabel":
                minLabel.append(child)
            case "maximumValueLabel":
                maxLabel.append(child)
            default:
                break
            }
        }
        return (label, minLabel, maxLabel)
    }

    var body: some View {
        #if !os(tvOS)
        let bounds = Self.resolveBounds(for: node, session: activeSession)
        let step = Self.resolveStep(for: node, in: bounds, session: activeSession)
        let current = Self.resolveCurrentValue(for: node, in: bounds, session: activeSession)
        let binding = valueBinding(bounds: bounds, current: current)
        let buckets = bucketChildren()
        let hasBoundaryLabels = !buckets.minLabel.isEmpty || !buckets.maxLabel.isEmpty

        SwiftUI.Group {
            if let step {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        step: step,
                        label: {
                            ForEach(buckets.label, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        minimumValueLabel: {
                            ForEach(buckets.minLabel, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        maximumValueLabel: {
                            ForEach(buckets.maxLabel, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        onEditingChanged: handleEditingChanged
                    )
                } else {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        step: step,
                        onEditingChanged: handleEditingChanged
                    ) {
                        ForEach(buckets.label, id: \.stableRenderID) { child in
                            NodeView(node: child)
                        }
                    }
                }
            } else {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        label: {
                            ForEach(buckets.label, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        minimumValueLabel: {
                            ForEach(buckets.minLabel, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        maximumValueLabel: {
                            ForEach(buckets.maxLabel, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        },
                        onEditingChanged: handleEditingChanged
                    )
                } else {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        onEditingChanged: handleEditingChanged
                    ) {
                        ForEach(buckets.label, id: \.stableRenderID) { child in
                            NodeView(node: child)
                        }
                    }
                }
            }
        }
        .disabled(isDisabled)
        #else
        EmptyView()
        #endif
    }
}
