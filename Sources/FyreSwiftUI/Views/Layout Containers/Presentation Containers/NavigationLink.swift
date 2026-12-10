//
//  NavigationLink.swift
//  FyreSwiftUI
//

import Foundation
import SwiftUI

/// A control users can tap to navigate within a `NavigationStack` or trigger engine URL navigation.
///
/// Supports three modes:
/// 1. URL-driven navigation via `destination="/path"` (or full URL), calling `session.navigate(to:)`.
/// 2. Value-based navigation via `value="..."`, pairing with `.navigationDestination(for:)`.
/// 3. Declarative client-only navigation via `<... template="destination">` and `<... template="label">` / children.
struct NavigationLink: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var destinationURLString: String? {
        node.attributeValue(for: "destination")
    }

    private var value: String? {
        node.attributeValue(for: "value")
    }

    var body: some View {
        if let destinationURLString, let targetURL = resolveURL(destinationURLString) {
            SwiftUI.Button {
                session?.navigate(to: targetURL)
            } label: {
                labelView
            }
        } else if let value {
            SwiftUI.NavigationLink(value: value) {
                labelView
            }
        } else if node.hasTemplate("destination") {
            SwiftUI.NavigationLink {
                if let session {
                    node.childrenViews(in: "destination")
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                } else {
                    node.childrenViews(in: "destination")
                }
            } label: {
                labelView
            }
        } else {
            labelView
        }
    }

    @ViewBuilder
    private var labelView: some View {
        if node.hasTemplate("label") {
            node.childrenViews(in: "label")
        } else if !node.nonTemplateChildren().isEmpty {
            node.childrenViews()
        } else if let title = node.attributeValue(for: "title") {
            SwiftUI.Text(title)
        } else if let destinationURLString {
            SwiftUI.Text(destinationURLString)
        } else {
            EmptyView()
        }
    }

    private func resolveURL(_ raw: String) -> URL? {
        let baseURL = session?.navigation.path.last?.url ?? session?.navigation.rootEntry?.url
        if let baseURL, let resolved = URL(string: raw, relativeTo: baseURL)?.absoluteURL {
            return resolved
        }
        return URL(string: raw)
    }
}
