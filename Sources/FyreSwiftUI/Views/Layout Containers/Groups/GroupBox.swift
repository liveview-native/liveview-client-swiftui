//
//  GroupBox.swift
//  FyreSwiftUI
//

import SwiftUI

/// Visual grouping of elements.
struct GroupBox: View {
    let node: FyreNode

    private var title: String? {
        node.attributeValue(for: "title")
    }

    var body: some View {
        #if os(iOS) || os(macOS)
        if let title {
            SwiftUI.GroupBox(title) {
                node.childrenViews()
            }
        } else {
            SwiftUI.GroupBox {
                node.childrenViews(in: "content", default: true)
            } label: {
                node.childrenViews(in: "label")
            }
        }
        #else
        node.childrenViews()
        #endif
    }
}
