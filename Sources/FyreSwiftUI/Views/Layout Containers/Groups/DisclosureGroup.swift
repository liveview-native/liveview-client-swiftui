//
//  DisclosureGroup.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// An expandable section of content whose `isExpanded` state syncs via `FyreTabSession`.
struct DisclosureGroup: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var localExpanded: Bool
    @State private var hasLocalOverride: Bool = false

    init(node: FyreNode) {
        self.node = node
        let initial = Self.authoritativeExpanded(for: node) ?? false
        self._localExpanded = State(initialValue: initial)
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var authoritativeExpanded: Bool? {
        Self.authoritativeExpanded(for: node)
    }

    private var currentExpanded: Bool {
        if activeSession == nil, hasLocalOverride {
            return localExpanded
        }
        return authoritativeExpanded ?? localExpanded
    }

    private var isExpandedBinding: Binding<Bool> {
        Binding(
            get: { currentExpanded },
            set: { newValue in
                let current = currentExpanded
                guard newValue != current else { return }
                localExpanded = newValue
                if activeSession == nil {
                    hasLocalOverride = true
                }
                FyreControlHelpers.editControl(
                    node,
                    state: .checked(newValue),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    var body: some View {
        #if !os(tvOS) && !os(watchOS)
        SwiftUI.DisclosureGroup(isExpanded: isExpandedBinding) {
            node.childrenViews(in: "content", default: true)
                .environment(\.fyreStackAxis, nil)
        } label: {
            node.childrenViews(in: "label")
                .environment(\.fyreStackAxis, nil)
        }
        .onChange(of: authoritativeExpanded) { _, newValue in
            hasLocalOverride = false
            if let newValue {
                localExpanded = newValue
            }
        }
        #else
        SwiftUI.VStack(alignment: .leading) {
            if node.hasTemplate("label") {
                node.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
            }
            node.childrenViews(in: "content", default: true)
                .environment(\.fyreStackAxis, nil)
        }
        #endif
    }

    @MainActor
    private static func authoritativeExpanded(for node: FyreNode) -> Bool? {
        if case .checked(let isChecked) = node.controlState {
            return isChecked
        }
        if node.attributes["isExpanded"] != nil {
            return node.boolAttribute("isExpanded")
        }
        return nil
    }
}
