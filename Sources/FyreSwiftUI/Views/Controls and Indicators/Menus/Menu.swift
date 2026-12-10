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
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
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
            ForEach(FyreNode.disambiguatedChildren(buckets.content)) { item in
                NodeView(node: item.node)
            }
            .environment(\.fyreStackAxis, nil)
        } label: {
            if !buckets.label.isEmpty {
                ForEach(FyreNode.disambiguatedChildren(buckets.label)) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } else if let labelText = fallbackLabelText {
                SwiftUI.Text(labelText)
            } else {
                EmptyView()
            }
        }
        #else
        EmptyView()
        #endif
    }
}
