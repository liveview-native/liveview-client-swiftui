//
//  NavigationSplitView.swift
//  FyreSwiftUI
//

import SwiftUI

/// Multi-column navigation container supporting 2-column and 3-column layouts.
struct NavigationSplitView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @State private var columnVisibility: NavigationSplitViewVisibility

    init(node: FyreNode) {
        self.node = node
        let initial = node.attributeValue(
            for: "columnVisibility",
            strategy: NavigationSplitViewVisibilityParseStrategy()
        ) ?? .automatic
        self._columnVisibility = State(initialValue: initial)
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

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
            .onChange(of: node.attributeValue(for: "columnVisibility")) { _, newRaw in
                if newRaw == nil {
                    if columnVisibility != .automatic {
                        columnVisibility = .automatic
                    }
                } else if let requestedVisibility, columnVisibility != requestedVisibility {
                    columnVisibility = requestedVisibility
                }
            }
            .onChange(of: columnVisibility) { _, newValue in
                guard node.attributes["columnVisibility"] != nil else { return }
                let currentAttrVisibility = requestedVisibility
                guard newValue != currentAttrVisibility else { return }
                let serialized = Self.serializeVisibility(newValue)
                activeSession?.updateBinding(
                    node.id,
                    attributeName: "columnVisibility",
                    value: serialized,
                    eventName: "change"
                )
            }
    }

    @ViewBuilder
    private var splitViewContent: some View {
        if hasContent {
            // 3-column layout: sidebar + content + detail
            SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                SwiftUI.Group {
                    if hasSidebar {
                        node.childrenViews(in: "sidebar")
                    } else {
                        node.childrenViews()
                    }
                }
                .environment(\.fyreStackAxis, nil)
            } content: {
                node.childrenViews(in: "content")
                    .environment(\.fyreStackAxis, nil)
            } detail: {
                SwiftUI.Group {
                    if hasDetail {
                        node.childrenViews(in: "detail")
                    } else if hasSidebar {
                        node.childrenViews()
                    } else {
                        EmptyView()
                    }
                }
                .environment(\.fyreStackAxis, nil)
            }
        } else if hasSidebar || hasDetail {
            // 2-column layout with explicit template slots
            SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                SwiftUI.Group {
                    if hasSidebar {
                        node.childrenViews(in: "sidebar")
                    } else {
                        node.childrenViews()
                    }
                }
                .environment(\.fyreStackAxis, nil)
            } detail: {
                SwiftUI.Group {
                    if hasDetail {
                        node.childrenViews(in: "detail")
                    } else {
                        node.childrenViews()
                    }
                }
                .environment(\.fyreStackAxis, nil)
            }
        } else {
            // Graceful fallback when template slots are omitted: assign positional renderable children
            let children = Self.positionalChildren(for: node)
            if children.count >= 3 {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: children[0])
                        .environment(\.fyreStackAxis, nil)
                } content: {
                    NodeView(node: children[1])
                        .environment(\.fyreStackAxis, nil)
                } detail: {
                    ForEach(Array(children.dropFirst(2)), id: \.stableRenderID) { child in
                        NodeView(node: child)
                    }
                    .environment(\.fyreStackAxis, nil)
                }
            } else if children.count == 2 {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: children[0])
                        .environment(\.fyreStackAxis, nil)
                } detail: {
                    NodeView(node: children[1])
                        .environment(\.fyreStackAxis, nil)
                }
            } else if let first = children.first {
                SwiftUI.NavigationSplitView(columnVisibility: $columnVisibility) {
                    NodeView(node: first)
                        .environment(\.fyreStackAxis, nil)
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

    @MainActor
    static func positionalChildren(for node: FyreNode) -> [FyreNode] {
        node.renderableNonTemplateChildren()
    }

    static func serializeVisibility(_ visibility: NavigationSplitViewVisibility) -> String {
        switch visibility {
        case .all:
            return "all"
        case .doubleColumn:
            return "doubleColumn"
        case .detailOnly:
            return "detailOnly"
        case .automatic:
            return "automatic"
        default:
            return "automatic"
        }
    }
}

struct NavigationSplitViewVisibilityParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> NavigationSplitViewVisibility {
        switch FyreContainerParsing.normalizeToken(value) {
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
