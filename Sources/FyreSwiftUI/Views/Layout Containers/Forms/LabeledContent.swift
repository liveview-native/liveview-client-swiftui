//
//  LabeledContent.swift
//  FyreSwiftUI
//

import SwiftUI

/// Presents an element with an associated label.
struct LabeledContent: View {
    let node: FyreNode

    private var format: String? {
        node.attributeValue(for: "format")
    }

    var body: some View {
        if format != nil {
            SwiftUI.LabeledContent {
                TextView(node: node)
            } label: {
                node.childrenViews()
            }
        } else {
            SwiftUI.LabeledContent {
                node.childrenViews(in: "content", default: true)
            } label: {
                node.childrenViews(in: "label")
            }
        }
    }
}
