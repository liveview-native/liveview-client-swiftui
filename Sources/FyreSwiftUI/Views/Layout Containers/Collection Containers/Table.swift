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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var localSingleSelection: String?
    @State private var localMultiSelection: Set<String>
    @State private var hasLocalOverride: Bool = false
    @State private var latchedMultiSelect: Bool

    init(node: FyreNode) {
        self.node = node
        let initialValues = List.authoritativeValues(for: node, session: nil)
        self._localSingleSelection = State(initialValue: initialValues?.first)
        self._localMultiSelection = State(initialValue: Set(initialValues ?? []))
        self._latchedMultiSelect = State(initialValue: List.initialMultiSelectLatch(for: node))
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var usesSelection: Bool {
        if case .selection = node.controlState {
            return true
        }
        return node.attributes["selection"] != nil
            || node.attributes["selectionMode"] != nil
            || node.boolAttribute("allowsMultipleSelection")
    }

    private var allowsMultipleSelection: Bool {
        List.resolvedAllowsMultipleSelection(for: node, latchedMultiSelect: latchedMultiSelect)
    }

    private var authoritativeValues: [String]? {
        List.authoritativeValues(for: node, session: activeSession)
    }

    private var currentSingleSelection: String? {
        List.resolveSingleSelection(
            authoritativeValues: authoritativeValues,
            localSelection: localSingleSelection,
            hasLocalOverride: hasLocalOverride,
            isAttached: activeSession != nil
        )
    }

    private var currentMultiSelection: Set<String> {
        List.resolveMultiSelection(
            authoritativeValues: authoritativeValues,
            localSelection: localMultiSelection,
            hasLocalOverride: hasLocalOverride,
            isAttached: activeSession != nil
        )
    }

    private var singleSelectionBinding: Binding<String?> {
        Binding(
            get: { currentSingleSelection },
            set: { newValue in
                let current = currentSingleSelection
                guard newValue != current else { return }
                localSingleSelection = newValue
                if activeSession == nil {
                    hasLocalOverride = true
                }
                FyreControlHelpers.editControl(
                    node,
                    state: .selection(values: newValue.map { [$0] } ?? []),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    private var multiSelectionBinding: Binding<Set<String>> {
        Binding(
            get: { currentMultiSelection },
            set: { newValue in
                let current = currentMultiSelection
                guard newValue != current else { return }
                localMultiSelection = newValue
                if activeSession == nil {
                    hasLocalOverride = true
                }
                FyreControlHelpers.editControl(
                    node,
                    state: .selection(values: newValue.sorted()),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    var body: some View {
        #if !os(tvOS) && !os(watchOS)
        let resolvedRows = Self.buildRows(from: node, session: activeSession)
        let resolvedColumns = buildColumns(rowCount: resolvedRows.count)

        SwiftUI.Group {
            if usesSelection {
                if allowsMultipleSelection {
                    multiSelectTable(rows: resolvedRows, columns: resolvedColumns)
                } else {
                    singleSelectTable(rows: resolvedRows, columns: resolvedColumns)
                }
            } else {
                plainTable(rows: resolvedRows, columns: resolvedColumns)
            }
        }
        .onChange(of: node.id) { _, _ in
            hasLocalOverride = false
            let values = List.authoritativeValues(for: node, session: activeSession)
            localSingleSelection = values?.first
            localMultiSelection = Set(values ?? [])
            latchedMultiSelect = List.initialMultiSelectLatch(for: node)
        }
        .onChange(of: authoritativeValues) { _, newValue in
            hasLocalOverride = false
            localSingleSelection = newValue?.first
            localMultiSelection = Set(newValue ?? [])
            if List.explicitMultipleSelectionPreference(for: node) == nil,
               let newValue,
               newValue.count > 1,
               !latchedMultiSelect
            {
                latchedMultiSelect = true
            }
        }
        #else
        EmptyView()
        #endif
    }

    #if !os(tvOS) && !os(watchOS)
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

    private func buildColumns(
        rowCount: Int
    ) -> [SwiftUI.TableColumn<FyreTableRowItem, Never, FyreTableCellView, SwiftUI.Text>] {
        let allColumnNodes = Self.resolveColumnNodes(in: node)

        if allColumnNodes.count > 10 {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .view,
                code: "FYRE-VIEW-002",
                message: "<Table> declared \(allColumnNodes.count) <TableColumn> elements; SwiftUI supports at most 10 columns — extra columns were truncated.",
                hint: "Limit <Table> to at most 10 <TableColumn> children.",
                node: node,
                session: activeSession,
                dedupeKey: "table-col-limit:\(node.id):\(allColumnNodes.count)",
                deferSessionRecord: true
            )
        } else if allColumnNodes.isEmpty && rowCount > 0 {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .view,
                code: "FYRE-VIEW-002",
                message: "<Table> has \(rowCount) <TableRow> element(s) but zero <TableColumn> definitions — table content cannot render.",
                hint: "Add at least one <TableColumn title=\"...\" /> child to <Table>.",
                node: node,
                session: activeSession,
                dedupeKey: "table-no-cols:\(node.id)",
                deferSessionRecord: true
            )
        }

        let columnNodes = allColumnNodes.prefix(10)

        return columnNodes.enumerated().map { index, columnNode in
            let rawLabel = columnNode.attributeValue(for: "title") ?? columnNode.textContent
            let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            var column = SwiftUI.TableColumn(label) { (row: FyreTableRowItem) in
                FyreTableCellView(cells: row.cells, columnIndex: index)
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

    // MARK: - Row & Column Extraction

    @MainActor
    static func resolveRowNodes(in tableNode: FyreNode) -> [FyreNode] {
        let templateContainers = tableNode.childNodes(in: "rows")
        if !templateContainers.isEmpty {
            return collectTemplateElements(named: "TableRow", from: templateContainers)
        }
        return collectElements(named: "TableRow", from: tableNode.nonTemplateChildren())
    }

    @MainActor
    static func resolveColumnNodes(in tableNode: FyreNode) -> [FyreNode] {
        let templateContainers = tableNode.childNodes(in: "columns")
        if !templateContainers.isEmpty {
            return collectTemplateElements(named: "TableColumn", from: templateContainers)
        }
        return collectElements(named: "TableColumn", from: tableNode.nonTemplateChildren())
    }

    @MainActor
    static func buildRows(from tableNode: FyreNode, session: FyreTabSession? = nil) -> [FyreTableRowItem] {
        let rowNodes = resolveRowNodes(in: tableNode)
        var seenIDs: Set<String> = []
        var items: [FyreTableRowItem] = []
        items.reserveCapacity(rowNodes.count)

        for child in rowNodes {
            let rawID = child.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseID = (rawID?.isEmpty == false) ? rawID! : String(child.id)
            let uniqueID: String
            if seenIDs.insert(baseID).inserted {
                uniqueID = baseID
            } else {
                var candidate = "\(baseID)#\(child.id)"
                var salt = 2
                while !seenIDs.insert(candidate).inserted {
                    candidate = "\(baseID)#\(child.id)-\(salt)"
                    salt += 1
                }
                uniqueID = candidate
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Duplicate <TableRow> id=\"\(baseID)\" detected — disambiguated as \"\(uniqueID)\".",
                    hint: "Ensure every <TableRow> in a <Table> has a unique non-empty 'id' attribute.",
                    node: child,
                    session: session,
                    dedupeKey: "table-dup-row:\(tableNode.id):\(child.id):\(baseID)",
                    deferSessionRecord: true
                )
            }
            let cells = child.renderableNonTemplateChildren()
            items.append(FyreTableRowItem(id: uniqueID, node: child, cells: cells))
        }
        return items
    }

    @MainActor
    private static func collectTemplateElements(named tagName: String, from containers: [FyreNode]) -> [FyreNode] {
        var result: [FyreNode] = []
        for container in containers where container.kind == .element {
            if container.tagName == tagName {
                result.append(container)
            } else {
                result.append(contentsOf: collectElements(named: tagName, from: container.children))
            }
        }
        return result
    }

    @MainActor
    private static func collectElements(named tagName: String, from nodes: [FyreNode]) -> [FyreNode] {
        var result: [FyreNode] = []
        var stack: [FyreNode] = []
        stack.reserveCapacity(nodes.count)
        for node in nodes.reversed() {
            stack.append(node)
        }
        while let child = stack.popLast() {
            guard child.kind == .element else { continue }
            if child.tagName == tagName {
                result.append(child)
            } else if child.tagName == "Group" {
                let nested = child.nonTemplateChildren()
                for item in nested.reversed() {
                    stack.append(item)
                }
            }
        }
        return result
    }
}

struct FyreTableRowItem: Identifiable {
    let id: String
    let node: FyreNode
    let cells: [FyreNode]
}

#if !os(tvOS) && !os(watchOS)
private struct FyreTableCellView: View {
    let cells: [FyreNode]
    let columnIndex: Int

    var body: some View {
        if cells.indices.contains(columnIndex) {
            NodeView(node: cells[columnIndex])
                .environment(\.fyreStackAxis, nil)
        } else {
            EmptyView()
        }
    }
}
#endif
