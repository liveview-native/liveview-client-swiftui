//
//  ControlGroup.swift
//  FyreSwiftUI
//

import SwiftUI

/// Visual grouping of control elements.
struct ControlGroup: View {
    let node: FyreNode

    var body: some View {
        #if !os(watchOS)
        if node.hasTemplate("label") {
            SwiftUI.ControlGroup {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
            } label: {
                node.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
            }
        } else {
            SwiftUI.ControlGroup {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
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
}
