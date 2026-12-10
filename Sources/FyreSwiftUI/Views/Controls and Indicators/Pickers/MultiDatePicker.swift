//
//  MultiDatePicker.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A control that allows the user to pick multiple calendar dates.
///
/// ## Attributes
/// * `selection` / `value` - JSON array or comma-separated list of `yyyy-MM-dd` strings.
/// * `start` / `min` - Inclusive start date (`yyyy-MM-dd` or ISO-8601).
/// * `end` / `max` - Exclusive end date (`yyyy-MM-dd` or ISO-8601).
struct MultiDatePicker: View {
    enum DateRangeConstraint: Equatable {
        case range(Range<Date>)
        case from(Date)
        case upTo(Date)
        case unbounded
    }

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

    private func parseDateListAttribute(_ name: String) -> [String]? {
        guard let raw = node.attributeValue(for: name) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let data = trimmed.data(using: .utf8),
           let decoded = try? FyreControlHelpers.jsonDecoder.decode([String].self, from: data) {
            return decoded
        }
        return trimmed
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var selectedDateStrings: [String] {
        if case let .multiDate(iso8601Values) = node.controlState {
            return iso8601Values
        }
        return parseDateListAttribute("selection")
            ?? parseDateListAttribute("values")
            ?? parseDateListAttribute("value")
            ?? parseDateListAttribute("dates")
            ?? []
    }

    private static func parseSelectionComponents(_ raw: String) -> DateComponents? {
        if let components = FyreDateParsing.parseCalendarDateComponents(raw) {
            return components
        }
        if let date = FyreDateParsing.parseISO8601DateTime(raw) {
            return FyreDateParsing.gregorianLocalCalendar.dateComponents([.calendar, .era, .year, .month, .day], from: date)
        }
        return nil
    }

    static func isDateComponents(_ components: DateComponents, within constraint: DateRangeConstraint) -> Bool {
        guard constraint != .unbounded else { return true }
        let calendar = components.calendar ?? FyreDateParsing.gregorianLocalCalendar
        guard let date = calendar.date(from: components) else { return false }
        switch constraint {
        case let .range(range):
            return range.contains(date)
        case let .from(start):
            return date >= start
        case let .upTo(end):
            return date < end
        case .unbounded:
            return true
        }
    }

    private func selectionBinding(constraint: DateRangeConstraint) -> Binding<Set<DateComponents>> {
        Binding(
            get: {
                Set(
                    selectedDateStrings
                        .compactMap(Self.parseSelectionComponents)
                        .filter { Self.isDateComponents($0, within: constraint) }
                )
            },
            set: { newValue in
                guard !isDisabled else { return }
                let filteredNew = newValue.filter { Self.isDateComponents($0, within: constraint) }
                let formatted = filteredNew
                    .compactMap(FyreDateParsing.formatCalendarDate)
                    .sorted()
                let currentFormatted = selectedDateStrings
                    .compactMap(Self.parseSelectionComponents)
                    .filter { Self.isDateComponents($0, within: constraint) }
                    .compactMap(FyreDateParsing.formatCalendarDate)
                    .sorted()
                guard formatted != currentFormatted else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: .multiDate(iso8601Values: formatted),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    private func parseBoundDate(primary: String, fallback: String) -> Date? {
        if let parsed = node.attributeValue(for: primary).flatMap(FyreDateParsing.parseCalendarDate),
           parsed.timeIntervalSinceReferenceDate.isFinite {
            return parsed
        }
        if let parsed = node.attributeValue(for: fallback).flatMap(FyreDateParsing.parseCalendarDate),
           parsed.timeIntervalSinceReferenceDate.isFinite {
            return parsed
        }
        return nil
    }

    @MainActor
    static func resolveDateRange(
        start: Date?,
        end: Date?,
        node: FyreNode? = nil,
        session: FyreTabSession? = nil
    ) -> DateRangeConstraint {
        if let start, let end {
            if start < end {
                return .range(start..<end)
            } else if end < start {
                if let node {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .attribute,
                        code: "FYRE-ATTR-001",
                        message: "Normalized inverted MultiDatePicker range (start > end).",
                        hint: "Ensure 'start'/'min' is earlier than or equal to 'end'/'max' on <MultiDatePicker>.",
                        node: node,
                        session: session,
                        dedupeKey: "multidatepicker-inv:\(node.id):\(start.timeIntervalSinceReferenceDate):\(end.timeIntervalSinceReferenceDate)",
                        deferSessionRecord: true
                    )
                }
                return .range(end..<start)
            } else if let nextDay = FyreDateParsing.gregorianLocalCalendar.date(byAdding: .day, value: 1, to: start),
                      nextDay > start {
                return .range(start..<nextDay)
            } else {
                return .unbounded
            }
        } else if let start {
            return .from(start)
        } else if let end {
            return .upTo(end)
        } else {
            return .unbounded
        }
    }

    var body: some View {
        #if os(iOS) || os(visionOS)
        let start = parseBoundDate(primary: "start", fallback: "min")
        let end = parseBoundDate(primary: "end", fallback: "max")
        let constraint = Self.resolveDateRange(start: start, end: end, node: node, session: activeSession)
        let selection = selectionBinding(constraint: constraint)

        SwiftUI.Group {
            switch constraint {
            case let .range(range):
                SwiftUI.MultiDatePicker(selection: selection, in: range) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            case let .from(start):
                SwiftUI.MultiDatePicker(selection: selection, in: start...) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            case let .upTo(end):
                SwiftUI.MultiDatePicker(selection: selection, in: ..<end) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            case .unbounded:
                SwiftUI.MultiDatePicker(selection: selection) {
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
