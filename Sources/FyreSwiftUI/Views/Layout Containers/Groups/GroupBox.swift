//
//  GroupBox.swift
//  FyreSwiftUI
//

import SwiftUI

/// Visual grouping of elements.
struct GroupBox: View {
    let node: FyreNode

    private var title: String? {
        guard let raw = node.attributeValue(for: "title"), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    var body: some View {
        #if !os(tvOS) && !os(watchOS)
        if let title {
            SwiftUI.GroupBox(title) {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
            }
        } else if node.hasTemplate("label") {
            SwiftUI.GroupBox {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
            } label: {
                node.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
            }
        } else {
            SwiftUI.GroupBox {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
            }
        }
        #else
        SwiftUI.VStack(alignment: .leading) {
            if let title {
                SwiftUI.Text(title)
                    .font(.headline)
            } else if node.hasTemplate("label") {
                node.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
            }
            node.childrenViews(in: "content", default: true)
                .environment(\.fyreStackAxis, nil)
        }
        #endif
    }
}
