//
//  ContentUnavailableView.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// An interface that indicates content is missing or unavailable.
///
/// ## Attributes
/// * `search`
/// * `image`
/// * `systemImage`
/// * `description`
///
/// ## Children
/// * `label` - Describes the unavailable state (default slot).
/// * `description` - Supplemental description content.
/// * `actions` - Recovery action controls.
struct ContentUnavailableView: View {
    let node: FyreNode

    private var search: String? {
        node.attributeValue(for: "search")
    }

    private var image: String? {
        guard let raw = node.attributeValue(for: "image"), !raw.isEmpty else { return nil }
        return raw
    }

    private var systemImage: String? {
        guard let raw = node.attributeValue(for: "systemImage"), !raw.isEmpty else { return nil }
        return raw
    }

    private var descriptionText: String? {
        guard let raw = node.attributeValue(for: "description"), !raw.isEmpty else { return nil }
        return raw
    }

    var body: some View {
        if let search {
            if search.isEmpty {
                SwiftUI.ContentUnavailableView.search
            } else {
                SwiftUI.ContentUnavailableView.search(text: search)
            }
        } else {
            let buckets = bucketChildren()
            let hasDescription = descriptionText != nil || !buckets.description.isEmpty
            let hasActions = !buckets.actions.isEmpty

            switch (hasDescription, hasActions) {
            case (false, false):
                SwiftUI.ContentUnavailableView {
                    labelView(buckets.label)
                } description: {
                    EmptyView()
                } actions: {
                    EmptyView()
                }
            case (true, false):
                SwiftUI.ContentUnavailableView {
                    labelView(buckets.label)
                } description: {
                    descriptionView(buckets.description)
                } actions: {
                    EmptyView()
                }
            case (false, true):
                SwiftUI.ContentUnavailableView {
                    labelView(buckets.label)
                } description: {
                    EmptyView()
                } actions: {
                    ForEach(buckets.actions, id: \.stableRenderID) { child in
                        NodeView(node: child)
                    }
                }
            case (true, true):
                SwiftUI.ContentUnavailableView {
                    labelView(buckets.label)
                } description: {
                    descriptionView(buckets.description)
                } actions: {
                    ForEach(buckets.actions, id: \.stableRenderID) { child in
                        NodeView(node: child)
                    }
                }
            }
        }
    }

    private func bucketChildren() -> (label: [FyreNode], description: [FyreNode], actions: [FyreNode]) {
        var label: [FyreNode] = []
        var description: [FyreNode] = []
        var actions: [FyreNode] = []
        for child in node.children {
            switch child.attributes["template"] {
            case nil, "label":
                label.append(child)
            case "description":
                description.append(child)
            case "actions":
                actions.append(child)
            default:
                break
            }
        }
        return (label, description, actions)
    }

    @ViewBuilder
    private func labelView(_ labelNodes: [FyreNode]) -> some View {
        if let image {
            SwiftUI.Label {
                ForEach(labelNodes, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                SwiftUI.Image(image)
            }
        } else if let systemImage {
            SwiftUI.Label {
                ForEach(labelNodes, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                SwiftUI.Image(systemName: systemImage)
            }
        } else {
            ForEach(labelNodes, id: \.stableRenderID) { child in
                NodeView(node: child)
            }
        }
    }

    @ViewBuilder
    private func descriptionView(_ descriptionNodes: [FyreNode]) -> some View {
        if let descriptionText {
            SwiftUI.Text(descriptionText)
        } else {
            ForEach(descriptionNodes, id: \.stableRenderID) { child in
                NodeView(node: child)
            }
        }
    }
}
