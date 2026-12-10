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
        node.attributeValue(for: "systemImage")
    }

    private var image: String? {
        node.attributeValue(for: "image")
    }

    var body: some View {
        SwiftUI.Label {
            node.childrenViews(in: "title", default: true)
        } icon: {
            if let systemImage {
                SwiftUI.Image(systemName: systemImage)
            } else if let image {
                SwiftUI.Image(image)
            } else {
                node.childrenViews(in: "icon", default: false)
            }
        }
    }
}
