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
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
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
        let disambiguatedTitle = FyreNode.disambiguatedChildren(buckets.title)

        if let systemImage {
            SwiftUI.Label {
                ForEach(disambiguatedTitle) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } icon: {
                SwiftUI.Image(systemName: systemImage)
            }
        } else if let image {
            SwiftUI.Label {
                ForEach(disambiguatedTitle) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } icon: {
                SwiftUI.Image(image)
            }
        } else if !buckets.icon.isEmpty {
            SwiftUI.Label {
                ForEach(disambiguatedTitle) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } icon: {
                ForEach(FyreNode.disambiguatedChildren(buckets.icon)) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            }
        } else {
            SwiftUI.Label {
                ForEach(disambiguatedTitle) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } icon: {
                EmptyView()
            }
        }
    }
}
