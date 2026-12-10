//
//  TabView.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// Container that presents content across selectable tabs.
///
/// Reads selection from `node.controlState` (`.selection(values:)`) or the `selection` attribute,
/// and reports selection changes via `session.editControl(node.id, state: .selection(values: [newValue]))`.
struct TabView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @State private var localSelection: String = ""

    private var tabNodes: [FyreNode] {
        node.children.filter { $0.tagName == "Tab" }
    }

    private var authoritativeSelection: String? {
        if case .selection(let values) = node.controlState, let first = values.first {
            return first
        }
        return node.attributeValue(for: "selection")
    }

    private var defaultSelection: String {
        if let firstTab = tabNodes.first {
            return Self.tabValue(for: firstTab)
        }
        if let firstChild = node.nonTemplateChildren().first {
            return Self.tabValue(for: firstChild)
        }
        return ""
    }

    private var selectionBinding: Binding<String> {
        Binding(
            get: {
                if let authoritativeSelection {
                    return authoritativeSelection
                }
                return localSelection.isEmpty ? defaultSelection : localSelection
            },
            set: { newValue in
                localSelection = newValue
                session?.editControl(node.id, state: .selection(values: [newValue]))
            }
        )
    }

    var body: some View {
        tabContent
            .onAppear {
                localSelection = authoritativeSelection ?? defaultSelection
            }
            .onChange(of: authoritativeSelection) { _, newValue in
                if let newValue {
                    localSelection = newValue
                }
            }
    }

    @ViewBuilder
    private var tabContent: some View {
        let tabs = tabNodes
        if !tabs.isEmpty {
            SwiftUI.TabView(selection: selectionBinding) {
                ForEach(tabs) { tabNode in
                    makeTab(for: tabNode)
                }
            }
        } else {
            SwiftUI.TabView(selection: selectionBinding) {
                ForEach(node.nonTemplateChildren()) { child in
                    NodeView(node: child)
                        .tag(Self.tabValue(for: child))
                }
            }
        }
    }

    @TabContentBuilder<String>
    private func makeTab(for tabNode: FyreNode) -> some TabContent<String> {
        let value = Self.tabValue(for: tabNode)
        let title = tabNode.attributeValue(for: "title") ?? ""
        let role = Self.tabRole(for: tabNode)

        if tabNode.hasTemplate("label") {
            SwiftUI.Tab(value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
            } label: {
                tabNode.childrenViews(in: "label")
            }
        } else if let image = tabNode.attributeValue(for: "image"), !image.isEmpty {
            SwiftUI.Tab(title, image: image, value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
            }
        } else if let systemImage = tabNode.attributeValue(for: "systemImage"), !systemImage.isEmpty {
            SwiftUI.Tab(title, systemImage: systemImage, value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
            }
        } else {
            SwiftUI.Tab(value: value, role: role) {
                tabNode.childrenViews(in: "content", default: true)
            } label: {
                SwiftUI.Text(title)
            }
        }
    }

    private static func tabValue(for tabNode: FyreNode) -> String {
        tabNode.attributeValue(for: "value")
            ?? tabNode.attributeValue(for: "id")
            ?? String(tabNode.id)
    }

    private static func tabRole(for tabNode: FyreNode) -> TabRole? {
        switch tabNode.attributeValue(for: "role") {
        case "search":
            return .search
        default:
            return nil
        }
    }
}
