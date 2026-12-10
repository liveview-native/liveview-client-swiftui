//
//  DatePicker.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A control that lets the user pick a date and/or time.
///
/// ## Attributes
/// * `selection` / `value` - ISO-8601 date/time string.
/// * `start` / `min` - Inclusive lower bound ISO-8601 string.
/// * `end` / `max` - Inclusive upper bound ISO-8601 string.
/// * `displayedComponents` - `date`, `hourAndMinute`, or both (default).
struct DatePicker: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @State private var fallbackDate = Date()

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var currentDate: Date {
        if case let .date(iso8601) = node.controlState,
           let parsed = FyreDateParsing.parseISO8601DateTime(iso8601) {
            return parsed
        }
        if let parsed = node.attributeValue(for: "selection").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "value").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "date").flatMap(FyreDateParsing.parseISO8601DateTime) {
            return parsed
        }
        return fallbackDate
    }

    private func parseBoundDate(primary: String, fallback: String) -> Date? {
        if let parsed = node.attributeValue(for: primary).flatMap(FyreDateParsing.parseISO8601DateTime),
           parsed.timeIntervalSinceReferenceDate.isFinite {
            return parsed
        }
        if let parsed = node.attributeValue(for: fallback).flatMap(FyreDateParsing.parseISO8601DateTime),
           parsed.timeIntervalSinceReferenceDate.isFinite {
            return parsed
        }
        return nil
    }

    private func resolvedBounds() -> (lower: Date?, upper: Date?) {
        let rawStart = parseBoundDate(primary: "start", fallback: "min")
        let rawEnd = parseBoundDate(primary: "end", fallback: "max")

        if let rawStart, let rawEnd {
            if rawStart > rawEnd {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Normalized inverted DatePicker range (start > end).",
                    hint: "Ensure 'start'/'min' is earlier than or equal to 'end'/'max' on <DatePicker>.",
                    node: node,
                    session: activeSession,
                    dedupeKey: "datepicker-inv:\(node.id):\(rawStart.timeIntervalSinceReferenceDate):\(rawEnd.timeIntervalSinceReferenceDate)",
                    deferSessionRecord: true
                )
                return (rawEnd, rawStart)
            }
            return (rawStart, rawEnd)
        }
        return (rawStart, rawEnd)
    }

    static func clampDate(_ date: Date, lower: Date?, upper: Date?) -> Date {
        var result = date
        if let lower, result < lower {
            result = lower
        }
        if let upper, result > upper {
            result = upper
        }
        return result
    }

    private func selectionBinding(lower: Date?, upper: Date?) -> Binding<Date> {
        Binding(
            get: {
                Self.clampDate(currentDate, lower: lower, upper: upper)
            },
            set: { newValue in
                guard !isDisabled else { return }
                let clamped = Self.clampDate(newValue, lower: lower, upper: upper)
                let isoString = FyreDateParsing.formatISO8601DateTime(clamped)
                let currentISO = FyreDateParsing.formatISO8601DateTime(
                    Self.clampDate(currentDate, lower: lower, upper: upper)
                )
                guard isoString != currentISO else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: .date(iso8601: isoString),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    private var displayedComponents: String? {
        node.attributeValue(for: "displayedComponents")
    }

    #if !os(tvOS)
    private var datePickerComponents: DatePickerComponents {
        Self.parseDisplayedComponents(displayedComponents)
    }

    static func parseDisplayedComponents(_ raw: String?) -> DatePickerComponents {
        guard let raw else {
            return [.hourAndMinute, .date]
        }
        let tokens = FyreContainerParsing.splitOptionTokens(raw)
        guard !tokens.isEmpty else {
            return [.hourAndMinute, .date]
        }
        var result: DatePickerComponents = []
        for token in tokens {
            switch token {
            case "hourAndMinute":
                result.insert(.hourAndMinute)
            case "date":
                result.insert(.date)
            default:
                break
            }
        }
        return result.isEmpty ? [.hourAndMinute, .date] : result
    }
    #endif

    var body: some View {
        #if !os(tvOS)
        let bounds = resolvedBounds()
        let selection = selectionBinding(lower: bounds.lower, upper: bounds.upper)

        SwiftUI.Group {
            if let lower = bounds.lower, let upper = bounds.upper {
                SwiftUI.DatePicker(selection: selection, in: lower...upper, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            } else if let lower = bounds.lower {
                SwiftUI.DatePicker(selection: selection, in: lower..., displayedComponents: datePickerComponents) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            } else if let upper = bounds.upper {
                SwiftUI.DatePicker(selection: selection, in: ...upper, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            } else {
                SwiftUI.DatePicker(selection: selection, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
