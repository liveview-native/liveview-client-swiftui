//
//  VSplitView.swift
//  FyreSwiftUI
//

import SwiftUI

#if os(macOS)
/// Container with vertical resizable splits between elements.
struct VSplitView: View {
    let node: FyreNode

    var body: some View {
        SwiftUI.VSplitView {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
#endif
