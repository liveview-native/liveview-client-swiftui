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
/// * `in` (`"0...1"` or `"0..<100"`)
/// * `lowerBound` / `min`
/// * `upperBound` / `max`
/// * `step`
///
/// ## Children
/// * `label` (default)
/// * `minimumValueLabel`
/// * `maximumValueLabel`
struct Slider: View {
    /// Maximum discrete step count allowed before falling back to a continuous `Slider`
    /// so adversarial inputs like `min="0" max="1e20" step="1"` never trap or hang SwiftUI.
    static let maxStepCount: Double = 100_000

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
    static func resolveBounds(for node: FyreNode, session: FyreTabSession?) -> ClosedRange<Double> {
        var cachedInRange: (lower: Double, upper: Double)?? = nil
        func resolvedInRange() -> (lower: Double, upper: Double)? {
            if let cached = cachedInRange {
                return cached
            }
            let parsed = FyreNumberParsing.parseNumericRange(node: node, attribute: "in", session: session)
            cachedInRange = .some(parsed)
            return parsed
        }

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
                ?? resolvedInRange()?.lower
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
            ?? FyreNumberParsing.parseFiniteDouble(node: node, attribute: "max", session: session)
            ?? resolvedInRange()?.upper {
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
        let stepCount = span / rawStep
        guard rawStep.isFinite,
              rawStep > 0,
              rawStep <= span,
              stepCount.isFinite,
              stepCount <= Self.maxStepCount else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored invalid or excessive Slider step=\"\(rawStep)\" for range \(bounds.lowerBound)...\(bounds.upperBound) (step count must be finite and <= \(Int(Self.maxStepCount))).",
                hint: "Provide a positive finite step <= (upperBound - lowerBound) producing at most \(Int(Self.maxStepCount)) steps.",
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

    private func valueBinding(bounds: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { Self.resolveCurrentValue(for: node, in: bounds, session: activeSession) },
            set: { newValue in
                guard !isDisabled, newValue.isFinite else { return }
                let clamped = min(max(newValue, bounds.lowerBound), bounds.upperBound)
                let freshCurrent = Self.resolveCurrentValue(for: node, in: bounds, session: activeSession)
                guard clamped != freshCurrent else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: Self.updatedControlState(for: node, value: clamped),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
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

    private func bucketChildren() -> (
        label: [FyreNode],
        minLabel: [FyreNode],
        maxLabel: [FyreNode]
    ) {
        var label: [FyreNode] = []
        var minLabel: [FyreNode] = []
        var maxLabel: [FyreNode] = []
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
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
        // Subscribe to current value on body evaluation while reading fresh value inside the binding.
        let _ = Self.resolveCurrentValue(for: node, in: bounds, session: activeSession)
        let binding = valueBinding(bounds: bounds)
        let buckets = bucketChildren()
        let labelItems = FyreNode.disambiguatedChildren(buckets.label)
        let minItems = FyreNode.disambiguatedChildren(buckets.minLabel)
        let maxItems = FyreNode.disambiguatedChildren(buckets.maxLabel)
        let hasBoundaryLabels = !minItems.isEmpty || !maxItems.isEmpty

        SwiftUI.Group {
            if let step {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        step: step,
                        label: {
                            ForEach(labelItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        },
                        minimumValueLabel: {
                            ForEach(minItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        },
                        maximumValueLabel: {
                            ForEach(maxItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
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
                        ForEach(labelItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                }
            } else {
                if hasBoundaryLabels {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        label: {
                            ForEach(labelItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        },
                        minimumValueLabel: {
                            ForEach(minItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        },
                        maximumValueLabel: {
                            ForEach(maxItems) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        },
                        onEditingChanged: handleEditingChanged
                    )
                } else {
                    SwiftUI.Slider(
                        value: binding,
                        in: bounds,
                        onEditingChanged: handleEditingChanged
                    ) {
                        ForEach(labelItems) { item in
                            NodeView(node: item.node)
                        }
                        .environment(\.fyreStackAxis, nil)
                    }
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
