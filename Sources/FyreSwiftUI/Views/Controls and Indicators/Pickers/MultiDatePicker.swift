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
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var selectedDateStrings: [String] {
        if case let .multiDate(iso8601Values) = node.controlState {
            return iso8601Values
        }
        guard let raw = node.attributeValue(for: "selection") ?? node.attributeValue(for: "value") else {
            return []
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            return decoded
        }
        return trimmed
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var selection: Binding<Set<DateComponents>> {
        Binding(
            get: {
                Set(selectedDateStrings.compactMap(FyreDateParsing.parseCalendarDateComponents))
            },
            set: { newValue in
                let formatted = newValue
                    .compactMap(FyreDateParsing.formatCalendarDate)
                    .sorted()
                session?.editControl(node.id, state: .multiDate(iso8601Values: formatted))
            }
        )
    }

    private var start: Date? {
        let raw = node.attributeValue(for: "start") ?? node.attributeValue(for: "min")
        guard let date = raw.flatMap(FyreDateParsing.parseCalendarDate),
              date.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }
        return date
    }

    private var end: Date? {
        let raw = node.attributeValue(for: "end") ?? node.attributeValue(for: "max")
        guard let date = raw.flatMap(FyreDateParsing.parseCalendarDate),
              date.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }
        return date
    }

    var body: some View {
        #if os(iOS)
        SwiftUI.Group {
            if let start, let end {
                if start < end {
                    SwiftUI.MultiDatePicker(selection: selection, in: start..<end) {
                        node.childrenViews()
                    }
                } else if end < start {
                    SwiftUI.MultiDatePicker(selection: selection, in: end..<start) {
                        node.childrenViews()
                    }
                } else {
                    SwiftUI.MultiDatePicker(selection: selection) {
                        node.childrenViews()
                    }
                }
            } else if let start {
                SwiftUI.MultiDatePicker(selection: selection, in: start...) {
                    node.childrenViews()
                }
            } else if let end {
                SwiftUI.MultiDatePicker(selection: selection, in: ..<end) {
                    node.childrenViews()
                }
            } else {
                SwiftUI.MultiDatePicker(selection: selection) {
                    node.childrenViews()
                }
            }
        }
        #else
        EmptyView()
        #endif
    }
}
