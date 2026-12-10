//
//  Section.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// Groups elements in a container, with optional `header`, `footer`, and collapsible `isExpanded` state.
struct Section: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreListTagDirectRows) private var tagDirectListRows

    @State private var localExpanded: Bool
    @State private var detachedOverride: DetachedExpandedOverride?

    private struct DetachedExpandedOverride: Equatable {
        let authoritativeAtOverride: Bool?
        let value: Bool
    }

    init(node: FyreNode) {
        self.node = node
        let initial = Self.authoritativeExpanded(for: node) ?? true
        self._localExpanded = State(initialValue: initial)
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isCollapsible: Bool {
        if case .checked = node.controlState {
            return true
        }
        return node.attributes["isExpanded"] != nil
    }

    private var authoritativeExpanded: Bool? {
        Self.authoritativeExpanded(for: node)
    }

    private var currentExpanded: Bool {
        let authoritative = authoritativeExpanded
        if activeSession == nil,
           let override = detachedOverride,
           override.authoritativeAtOverride == authoritative
        {
            return override.value
        }
        return authoritative ?? localExpanded
    }

    private var isExpandedBinding: Binding<Bool> {
        Binding(
            get: { currentExpanded },
            set: { newValue in
                let current = currentExpanded
                guard newValue != current else { return }
                localExpanded = newValue
                if let activeSession {
                    activeSession.editControl(node.id, state: .checked(newValue))
                } else {
                    detachedOverride = DetachedExpandedOverride(
                        authoritativeAtOverride: authoritativeExpanded,
                        value: newValue
                    )
                }
            }
        )
    }

    var body: some View {
        let hasHeader = node.hasTemplate("header")
        let hasFooter = node.hasTemplate("footer")

        if isCollapsible {
            if hasFooter {
                let _ = FyreDiagnostics.emit(
                    severity: .warning,
                    category: .view,
                    code: "FYRE-VIEW-002",
                    message: "Collapsible <Section> does not natively support a separate footer in SwiftUI — rendering footer template at the bottom of section content.",
                    hint: "Remove the 'footer' template or remove 'isExpanded' if a native Section footer is required.",
                    node: node,
                    session: activeSession,
                    dedupeKey: "section-collapsible-footer:\(node.id)",
                    deferSessionRecord: true
                )
            }

            // Avoid attaching .onAppear/.onChange directly on SwiftUI.Section (which fires
            // per row); detached and attached synchronization is handled via isExpandedBinding.
            SwiftUI.Section(isExpanded: isExpandedBinding) {
                sectionContent
                if hasFooter {
                    node.childrenViews(in: "footer")
                        .environment(\.fyreStackAxis, nil)
                        .environment(\.fyreListTagDirectRows, false)
                }
            } header: {
                if hasHeader {
                    node.childrenViews(in: "header")
                        .environment(\.fyreStackAxis, nil)
                        .environment(\.fyreListTagDirectRows, false)
                }
            }
        } else if hasHeader && hasFooter {
            SwiftUI.Section {
                sectionContent
            } header: {
                node.childrenViews(in: "header")
                    .environment(\.fyreStackAxis, nil)
                    .environment(\.fyreListTagDirectRows, false)
            } footer: {
                node.childrenViews(in: "footer")
                    .environment(\.fyreStackAxis, nil)
                    .environment(\.fyreListTagDirectRows, false)
            }
        } else if hasHeader {
            SwiftUI.Section {
                sectionContent
            } header: {
                node.childrenViews(in: "header")
                    .environment(\.fyreStackAxis, nil)
                    .environment(\.fyreListTagDirectRows, false)
            }
        } else if hasFooter {
            SwiftUI.Section {
                sectionContent
            } footer: {
                node.childrenViews(in: "footer")
                    .environment(\.fyreStackAxis, nil)
                    .environment(\.fyreListTagDirectRows, false)
            }
        } else {
            SwiftUI.Section {
                sectionContent
            }
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        if tagDirectListRows {
            let children = node.childNodes(in: "content", default: true).filter(\.isRenderableInContainer)
            ForEach(children, id: \.stableRenderID) { child in
                if child.kind == .element && (child.tagName == "Section" || child.tagName == "Group") {
                    NodeView(node: child)
                        .environment(\.fyreListTagDirectRows, true)
                } else {
                    NodeView(node: child)
                        .environment(\.fyreListTagDirectRows, false)
                        .tag(List.rowTag(for: child))
                }
            }
            .environment(\.fyreStackAxis, nil)
        } else {
            node.childrenViews(in: "content", default: true)
                .environment(\.fyreStackAxis, nil)
        }
    }

    @MainActor
    private static func authoritativeExpanded(for node: FyreNode) -> Bool? {
        if case .checked(let expanded) = node.controlState {
            return expanded
        }
        if node.attributes["isExpanded"] != nil {
            return node.boolAttribute("isExpanded")
        }
        return nil
    }
}
