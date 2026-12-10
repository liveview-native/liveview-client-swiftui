//
//  Label.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A title and icon pair.
///
/// ## Attributes
/// * `systemImage` - SF Symbol name for the icon.
/// * `image` - Asset catalog image name for the icon.
///
/// ## Children
/// * `title` (default)
/// * `icon`
struct Label: View {
    let node: FyreNode

    private var systemImage: String? {
        guard let raw = node.attributeValue(for: "systemImage"), !raw.isEmpty else { return nil }
        return raw
    }

    private var image: String? {
        guard let raw = node.attributeValue(for: "image"), !raw.isEmpty else { return nil }
        return raw
    }

    private func bucketChildren() -> (title: [FyreNode], icon: [FyreNode]) {
        var title: [FyreNode] = []
        var icon: [FyreNode] = []
        for child in node.children {
            switch child.attributes["template"] {
            case nil, "title":
                title.append(child)
            case "icon":
                icon.append(child)
            default:
                break
            }
        }
        return (title, icon)
    }

    var body: some View {
        let buckets = bucketChildren()

        if let systemImage {
            SwiftUI.Label {
                ForEach(buckets.title, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                SwiftUI.Image(systemName: systemImage)
            }
        } else if let image {
            SwiftUI.Label {
                ForEach(buckets.title, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                SwiftUI.Image(image)
            }
        } else if !buckets.icon.isEmpty {
            SwiftUI.Label {
                ForEach(buckets.title, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                ForEach(buckets.icon, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            }
        } else {
            SwiftUI.Label {
                ForEach(buckets.title, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } icon: {
                EmptyView()
            }
        }
    }
}
