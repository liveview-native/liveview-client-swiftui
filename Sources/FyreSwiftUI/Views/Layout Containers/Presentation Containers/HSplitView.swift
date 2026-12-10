//
//  HSplitView.swift
//  FyreSwiftUI
//

import SwiftUI

#if os(macOS)
/// Container with horizontal resizable splits between elements.
struct HSplitView: View {
    let node: FyreNode

    var body: some View {
        SwiftUI.HSplitView {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
#endif
