//
//  Table.swift
//  FyreSwiftUI
//

import Foundation
import FyreBridge
import SwiftUI

/// A container organized by rows (`<TableRow>`) and columns (`<TableColumn>`).
///
/// Row and column definitions are derived purely from `node.children` with no state mutation
/// during view evaluation. Row selection synchronizes via `session.editControl(node.id, state: .selection(values:))`.
struct Table: View {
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
        #if os(iOS) || os(macOS)
        let resolvedRows = rows
        let resolvedColumns = columns

        if usesSelection {
            if allowsMultipleSelection {
                multiSelectTable(rows: resolvedRows, columns: resolvedColumns)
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
            } else {
                singleSelectTable(rows: resolvedRows, columns: resolvedColumns)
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
            plainTable(rows: resolvedRows, columns: resolvedColumns)
        }
        #else
        EmptyView()
        #endif
    }

    #if os(iOS) || os(macOS)
    @ViewBuilder
    private func plainTable(
        rows: [FyreTableRowItem],
        columns: [SwiftUI.TableColumn<FyreTableRowItem, Never, FyreTableCellView, SwiftUI.Text>]
    ) -> some View {
        switch columns.count {
        case 0:
            EmptyView()
        case 1:
            SwiftUI.Table(rows) { columns[0] }
        case 2:
            SwiftUI.Table(rows) { columns[0]; columns[1] }
        case 3:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2] }
        case 4:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3] }
        case 5:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4] }
        case 6:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5] }
        case 7:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6] }
        case 8:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7] }
        case 9:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8] }
        case 10...:
            SwiftUI.Table(rows) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8]; columns[9] }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func singleSelectTable(
        rows: [FyreTableRowItem],
        columns: [SwiftUI.TableColumn<FyreTableRowItem, Never, FyreTableCellView, SwiftUI.Text>]
    ) -> some View {
        switch columns.count {
        case 0:
            EmptyView()
        case 1:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0] }
        case 2:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1] }
        case 3:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2] }
        case 4:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3] }
        case 5:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4] }
        case 6:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5] }
        case 7:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6] }
        case 8:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7] }
        case 9:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8] }
        case 10...:
            SwiftUI.Table(rows, selection: singleSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8]; columns[9] }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func multiSelectTable(
        rows: [FyreTableRowItem],
        columns: [SwiftUI.TableColumn<FyreTableRowItem, Never, FyreTableCellView, SwiftUI.Text>]
    ) -> some View {
        switch columns.count {
        case 0:
            EmptyView()
        case 1:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0] }
        case 2:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1] }
        case 3:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2] }
        case 4:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3] }
        case 5:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4] }
        case 6:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5] }
        case 7:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6] }
        case 8:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7] }
        case 9:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8] }
        case 10...:
            SwiftUI.Table(rows, selection: multiSelectionBinding) { columns[0]; columns[1]; columns[2]; columns[3]; columns[4]; columns[5]; columns[6]; columns[7]; columns[8]; columns[9] }
        default:
            EmptyView()
        }
    }

    private var rows: [FyreTableRowItem] {
        let templateRows = node.childNodes(in: "rows").flatMap { container -> [FyreNode] in
            container.tagName == "TableRow" ? [container] : container.children
        }
        let candidates = templateRows.isEmpty ? node.children : templateRows
        return candidates.compactMap { child -> FyreTableRowItem? in
            guard child.tagName == "TableRow" else { return nil }
            let rowID = child.attributeValue(for: "id") ?? String(child.id)
            return FyreTableRowItem(id: rowID, node: child)
        }
    }

    private var columns: [SwiftUI.TableColumn<FyreTableRowItem, Never, FyreTableCellView, SwiftUI.Text>] {
        let templateColumns = node.childNodes(in: "columns").flatMap { container -> [FyreNode] in
            container.tagName == "TableColumn" ? [container] : container.children
        }
        let candidates = templateColumns.isEmpty ? node.children : templateColumns
        let columnNodes = candidates.filter { $0.tagName == "TableColumn" }.prefix(10)

        return columnNodes.enumerated().map { index, columnNode in
            let label = columnNode.attributeValue(for: "title") ?? columnNode.textContent
            var column = SwiftUI.TableColumn(label) { (row: FyreTableRowItem) in
                FyreTableCellView(rowNode: row.node, columnIndex: index)
            }

            if let fixedWidth = FyreNumberParsing.parseNonNegativeCGFloat(columnNode.attributeValue(for: "width")) {
                column = column.width(fixedWidth)
            } else {
                var minWidth = FyreNumberParsing.parseNonNegativeCGFloat(columnNode.attributeValue(for: "minWidth"))
                var idealWidth = FyreNumberParsing.parseNonNegativeCGFloat(columnNode.attributeValue(for: "idealWidth"))
                var maxWidth = FyreNumberParsing.parseNonNegativeCGFloat(columnNode.attributeValue(for: "maxWidth"))
                if let lo = minWidth, let hi = maxWidth, lo > hi {
                    minWidth = hi
                    maxWidth = lo
                }
                if let ideal = idealWidth {
                    var clampedIdeal = ideal
                    if let lo = minWidth {
                        clampedIdeal = max(clampedIdeal, lo)
                    }
                    if let hi = maxWidth {
                        clampedIdeal = min(clampedIdeal, hi)
                    }
                    idealWidth = clampedIdeal
                }
                if minWidth != nil || idealWidth != nil || maxWidth != nil {
                    column = column.width(min: minWidth, ideal: idealWidth, max: maxWidth)
                }
            }

            return column
        }
    }
    #endif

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

#if os(iOS) || os(macOS)
private struct FyreTableRowItem: Identifiable {
    let id: String
    let node: FyreNode
}

private struct FyreTableCellView: View {
    let rowNode: FyreNode
    let columnIndex: Int

    var body: some View {
        let cells = rowNode.nonTemplateChildren()
        if cells.indices.contains(columnIndex) {
            NodeView(node: cells[columnIndex])
        } else {
            EmptyView()
        }
    }
}
#endif
