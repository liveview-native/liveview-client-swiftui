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
    @State private var localExpanded: Bool = true

    private var isCollapsible: Bool {
        if case .checked = node.controlState {
            return true
        }
        return node.attributes["isExpanded"] != nil
    }

    private var authoritativeExpanded: Bool? {
        if case .checked(let expanded) = node.controlState {
            return expanded
        }
        if node.attributes["isExpanded"] != nil {
            return node.boolAttribute("isExpanded")
        }
        return nil
    }

    private var isExpandedBinding: Binding<Bool> {
        Binding(
            get: { authoritativeExpanded ?? localExpanded },
            set: { newValue in
                localExpanded = newValue
                session?.editControl(node.id, state: .checked(newValue))
            }
        )
    }

    var body: some View {
        let hasHeader = node.hasTemplate("header")
        let hasFooter = node.hasTemplate("footer")

        if isCollapsible {
            SwiftUI.Section(isExpanded: isExpandedBinding) {
                node.childrenViews(in: "content", default: true)
            } header: {
                if hasHeader {
                    node.childrenViews(in: "header")
                }
            }
            .onAppear {
                if let authoritativeExpanded {
                    localExpanded = authoritativeExpanded
                }
            }
            .onChange(of: authoritativeExpanded) { _, newValue in
                if let newValue {
                    localExpanded = newValue
                }
            }
        } else if hasHeader && hasFooter {
            SwiftUI.Section {
                node.childrenViews(in: "content", default: true)
            } header: {
                node.childrenViews(in: "header")
            } footer: {
                node.childrenViews(in: "footer")
            }
        } else if hasHeader {
            SwiftUI.Section {
                node.childrenViews(in: "content", default: true)
            } header: {
                node.childrenViews(in: "header")
            }
        } else if hasFooter {
            SwiftUI.Section {
                node.childrenViews(in: "content", default: true)
            } footer: {
                node.childrenViews(in: "footer")
            }
        } else {
            SwiftUI.Section {
                node.childrenViews(in: "content", default: true)
            }
        }
    }
}
