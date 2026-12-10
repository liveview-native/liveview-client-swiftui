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
        node.attributeValue(for: "image")
    }

    private var systemImage: String? {
        node.attributeValue(for: "systemImage")
    }

    private var description: String? {
        node.attributeValue(for: "description")
    }

    var body: some View {
        if let search {
            if search.isEmpty {
                SwiftUI.ContentUnavailableView.search
            } else {
                SwiftUI.ContentUnavailableView.search(text: search)
            }
        } else {
            SwiftUI.ContentUnavailableView {
                if let image {
                    SwiftUI.Label {
                        node.childrenViews(in: "label", default: true)
                    } icon: {
                        SwiftUI.Image(image)
                    }
                } else if let systemImage {
                    SwiftUI.Label {
                        node.childrenViews(in: "label", default: true)
                    } icon: {
                        SwiftUI.Image(systemName: systemImage)
                    }
                } else {
                    node.childrenViews(in: "label", default: true)
                }
            } description: {
                if let description {
                    SwiftUI.Text(description)
                } else {
                    node.childrenViews(in: "description", default: false)
                }
            } actions: {
                node.childrenViews(in: "actions", default: false)
            }
        }
    }
}
