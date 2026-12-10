//
//  NavigationSplitView.swift
//  FyreSwiftUI
//

import SwiftUI

/// Multi-column navigation container supporting 2-column and 3-column layouts.
struct NavigationSplitView: View {
    let node: FyreNode

    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    private var requestedVisibility: NavigationSplitViewVisibility? {
        node.attributeValue(for: "columnVisibility", strategy: NavigationSplitViewVisibilityParseStrategy())
    }

    private var hasSidebar: Bool {
        node.hasTemplate("sidebar")
    }

    private var hasContent: Bool {
        node.hasTemplate("content")
    }

    private var hasDetail: Bool {
        node.hasTemplate("detail")
    }

    var body: some View {
        splitViewContent
            .onAppear {
                if let requestedVisibility {
                    columnVisibility = requestedVisibility
                }
            }
            .onChange(of: node.attributeValue(for: "columnVisibility")) { _, _ in
                if let requestedVisibility {
                    columnVisibility = requestedVisibility
                }
            }
    }

    @ViewBuilder
    private var splitViewContent: some View {
        if hasContent {
            // 3-column layout: sidebar + content + detail
            SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                if hasSidebar {
                    node.childrenViews(in: "sidebar")
                } else {
                    node.childrenViews()
                }
            } content: {
                node.childrenViews(in: "content")
            } detail: {
                if hasDetail {
                    node.childrenViews(in: "detail")
                } else if hasSidebar {
                    node.childrenViews()
                } else {
                    EmptyView()
                }
            }
        } else if hasSidebar || hasDetail {
            // 2-column layout with explicit template slots
            SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                if hasSidebar {
                    node.childrenViews(in: "sidebar")
                } else {
                    node.childrenViews()
                }
            } detail: {
                if hasDetail {
                    node.childrenViews(in: "detail")
                } else {
                    node.childrenViews()
                }
            }
        } else {
            // Graceful fallback when template slots are omitted: assign positional children
            let children = node.nonTemplateChildren()
            if children.count >= 3 {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: children[0])
                } content: {
                    NodeView(node: children[1])
                } detail: {
                    ForEach(children.dropFirst(2)) { child in
                        NodeView(node: child)
                    }
                }
            } else if children.count == 2 {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: children[0])
                } detail: {
                    NodeView(node: children[1])
                }
            } else if let first = children.first {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: first)
                } detail: {
                    EmptyView()
                }
            } else {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    EmptyView()
                } detail: {
                    EmptyView()
                }
            }
        }
    }
}

struct NavigationSplitViewVisibilityParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> NavigationSplitViewVisibility {
        switch value {
        case "all":
            return .all
        case "doubleColumn":
            return .doubleColumn
        case "detailOnly":
            return .detailOnly
        case "automatic":
            return .automatic
        default:
            throw FyreContainerParseError.invalidValue(value)
        }
    }
}
