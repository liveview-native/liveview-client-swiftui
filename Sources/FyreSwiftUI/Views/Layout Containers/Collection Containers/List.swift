//
//  List.swift
//  FyreSwiftUI
//

import Foundation
import FyreBridge
import SwiftUI

/// Presents rows of elements, with optional single- or multi-selection synchronized via `FyreTabSession`.
struct List: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @State private var localSingleSelection: String?
    @State private var localMultiSelection: Set<String> = []

    private var usesSelection: Bool {
        if case .selection = node.controlState {
            return true
        }
        return node.attributes["selection"] != nil
            || node.attributes["selectionMode"] != nil
            || node.boolAttribute("allowsMultipleSelection")
    }

    private var allowsMultipleSelection: Bool {
        if node.boolAttribute("allowsMultipleSelection") {
            return true
        }
        if node.attributeValue(for: "selectionMode") == "multiple" {
            return true
        }
        if case .selection(let values) = node.controlState, values.count > 1 {
            return true
        }
        if let raw = node.attributeValue(for: "selection")?.trimmingCharacters(in: .whitespacesAndNewlines),
           raw.hasPrefix("[")
        {
            return true
        }
        return false
    }

    private var authoritativeValues: [String]? {
        if case .selection(let values) = node.controlState {
            return values
        }
        guard let raw = node.attributeValue(for: "selection") else {
            return nil
        }
        return Self.parseSelectionValues(raw)
    }

    private var singleSelectionBinding: Binding<String?> {
        Binding(
            get: { authoritativeValues?.first ?? localSingleSelection },
            set: { newValue in
                localSingleSelection = newValue
                session?.editControl(node.id, state: .selection(values: newValue.map { [$0] } ?? []))
            }
        )
    }

    private var multiSelectionBinding: Binding<Set<String>> {
        Binding(
            get: {
                if let authoritativeValues {
                    return Set(authoritativeValues)
                }
                return localMultiSelection
            },
            set: { newValue in
                localMultiSelection = newValue
                session?.editControl(node.id, state: .selection(values: newValue.sorted()))
            }
        )
    }

    var body: some View {
        if usesSelection {
            if allowsMultipleSelection {
                #if !os(watchOS)
                SwiftUI.List(selection: multiSelectionBinding) {
                    node.childrenViews()
                }
                .onAppear {
                    if let authoritativeValues {
                        localMultiSelection = Set(authoritativeValues)
                    }
                }
                .onChange(of: authoritativeValues) { _, newValue in
                    if let newValue {
                        localMultiSelection = Set(newValue)
                    }
                }
                #else
                SwiftUI.List {
                    node.childrenViews()
                }
                #endif
            } else {
                SwiftUI.List(selection: singleSelectionBinding) {
                    node.childrenViews()
                }
                .onAppear {
                    if let authoritativeValues {
                        localSingleSelection = authoritativeValues.first
                    }
                }
                .onChange(of: authoritativeValues) { _, newValue in
                    if let newValue {
                        localSingleSelection = newValue.first
                    }
                }
            }
        } else {
            SwiftUI.List {
                node.childrenViews()
            }
        }
    }

    private static func parseSelectionValues(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return []
        }
        if trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let array = try? JSONSerialization.jsonObject(with: data) as? [String]
        {
            return array
        }
        return [trimmed]
    }
}
