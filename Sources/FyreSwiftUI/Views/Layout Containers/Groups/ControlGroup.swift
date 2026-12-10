//
//  ControlGroup.swift
//  FyreSwiftUI
//

import SwiftUI

/// Visual grouping of control elements.
struct ControlGroup: View {
    let node: FyreNode

    var body: some View {
        #if os(iOS) || os(macOS)
        SwiftUI.ControlGroup {
            node.childrenViews(in: "content", default: true)
        } label: {
            node.childrenViews(in: "label")
        }
        #else
        node.childrenViews()
        #endif
    }
}
