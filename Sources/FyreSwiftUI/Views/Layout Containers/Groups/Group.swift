//
//  Group.swift
//  FyreSwiftUI
//

import SwiftUI

/// A collection of elements.
struct Group: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @Environment(\.fyreListTagDirectRows) private var tagDirectListRows
    @Environment(\.fyreDynamicListActions) private var dynamicListActions

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var ownsDynamicListActions: Bool {
        dynamicListActions.onDelete?.ownerNodeID == node.id
            || dynamicListActions.onMove?.ownerNodeID == node.id
            || dynamicListActions.onInsert?.ownerNodeID == node.id
    }

    var body: some View {
        SwiftUI.Group {
            if tagDirectListRows || ownsDynamicListActions {
                FyreDynamicListRows(
                    ownerNode: node,
                    items: FyreNode.disambiguatedChildren(node.renderableNonTemplateChildren()),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot,
                    dynamicListActions: dynamicListActions
                ) { child in
                    if tagDirectListRows {
                        if child.kind == .element && (child.tagName == "Section" || child.tagName == "Group") {
                            NodeView(node: child)
                                .environment(\.fyreListTagDirectRows, true)
                        } else if child.attributeValue(for: "tag") == nil && child.hasExplicitStyleTag(using: activeModifierParser) {
                            NodeView(node: child)
                                .environment(\.fyreListTagDirectRows, false)
                        } else {
                            NodeView(node: child)
                                .environment(\.fyreListTagDirectRows, false)
                                .tag(List.rowTag(for: child))
                        }
                    } else {
                        NodeView(node: child)
                    }
                }
            } else {
                node.childrenViews()
                    .environment(\.fyreDynamicListActions, FyreDynamicListActions())
            }
        }
    }
}
