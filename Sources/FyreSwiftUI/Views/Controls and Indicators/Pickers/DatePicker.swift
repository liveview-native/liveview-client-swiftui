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

    private var currentDate: Date {
        if case let .date(iso8601) = node.controlState,
           let parsed = FyreDateParsing.parseISO8601DateTime(iso8601) {
            return parsed
        }
        if let raw = node.attributeValue(for: "selection") ?? node.attributeValue(for: "value"),
           let parsed = FyreDateParsing.parseISO8601DateTime(raw) {
            return parsed
        }
        return Date()
    }

    private var selection: Binding<Date> {
        Binding(
            get: { currentDate },
            set: { newValue in
                let isoString = FyreDateParsing.formatISO8601DateTime(newValue)
                session?.editControl(node.id, state: .date(iso8601: isoString))
            }
        )
    }

    private var start: Date? {
        let raw = node.attributeValue(for: "start") ?? node.attributeValue(for: "min")
        guard let date = raw.flatMap(FyreDateParsing.parseISO8601DateTime),
              date.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }
        return date
    }

    private var end: Date? {
        let raw = node.attributeValue(for: "end") ?? node.attributeValue(for: "max")
        guard let date = raw.flatMap(FyreDateParsing.parseISO8601DateTime),
              date.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }
        return date
    }

    private var displayedComponents: String? {
        node.attributeValue(for: "displayedComponents")
    }

    #if os(iOS) || os(macOS)
    private var datePickerComponents: DatePickerComponents {
        guard let displayedComponents else {
            return [.hourAndMinute, .date]
        }
        let normalized = displayedComponents.hasPrefix(".")
            ? String(displayedComponents.dropFirst())
            : displayedComponents
        switch normalized {
        case "hourAndMinute":
            return .hourAndMinute
        case "date":
            return .date
        default:
            return [.hourAndMinute, .date]
        }
    }
    #endif

    var body: some View {
        #if os(iOS) || os(macOS)
        SwiftUI.Group {
            if let start, let end {
                let lower = min(start, end)
                let upper = max(start, end)
                SwiftUI.DatePicker(selection: selection, in: lower...upper, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                }
            } else if let start {
                SwiftUI.DatePicker(selection: selection, in: start..., displayedComponents: datePickerComponents) {
                    node.childrenViews()
                }
            } else if let end {
                SwiftUI.DatePicker(selection: selection, in: ...end, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                }
            } else {
                SwiftUI.DatePicker(selection: selection, displayedComponents: datePickerComponents) {
                    node.childrenViews()
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
