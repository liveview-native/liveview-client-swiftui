//
//  Menu.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Tappable element that expands to reveal a list of options.
///
/// ## Children
/// * `content` - Elements displayed when expanded (default slot).
/// * `label` - Describes the menu trigger.
struct Menu: View {
    let node: FyreNode

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var fallbackLabelText: String? {
        if let label = node.attributeValue(for: "label"), !label.isEmpty {
            return label
        }
        if let title = node.attributeValue(for: "title"), !title.isEmpty {
            return title
        }
        return nil
    }

    private func bucketChildren() -> (content: [FyreNode], label: [FyreNode]) {
        var content: [FyreNode] = []
        var label: [FyreNode] = []
        for child in node.children {
            switch child.attributes["template"] {
            case nil, "content":
                content.append(child)
            case "label":
                label.append(child)
            default:
                break
            }
        }
        return (content, label)
    }

    var body: some View {
        #if !os(watchOS)
        let buckets = bucketChildren()
        SwiftUI.Menu {
            ForEach(buckets.content, id: \.stableRenderID) { child in
                NodeView(node: child)
            }
        } label: {
            if !buckets.label.isEmpty {
                ForEach(buckets.label, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } else if let labelText = fallbackLabelText {
                SwiftUI.Text(labelText)
            } else {
                EmptyView()
            }
        }
        .disabled(isDisabled)
        #else
        EmptyView()
        #endif
    }
}
