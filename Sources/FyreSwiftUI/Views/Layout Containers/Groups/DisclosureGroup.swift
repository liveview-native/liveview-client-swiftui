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
    @State private var localExpanded: Bool = false

    private var authoritativeExpanded: Bool? {
        if case .checked(let isChecked) = node.controlState {
            return isChecked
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
        #if os(iOS) || os(macOS)
        SwiftUI.DisclosureGroup(isExpanded: isExpandedBinding) {
            node.childrenViews(in: "content", default: true)
        } label: {
            node.childrenViews(in: "label")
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
        #else
        node.childrenViews()
        #endif
    }
}
