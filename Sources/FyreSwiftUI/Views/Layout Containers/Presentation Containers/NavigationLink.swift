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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var resolvedNamespace: Namespace.ID? {
        fyreNamespace ?? fyreContext.namespace
    }

    private var destinationURLString: String? {
        node.attributeValue(for: "destination")
    }

    private var value: String? {
        node.attributeValue(for: "value")
    }

    var body: some View {
        if let destinationURLString,
           let targetURL = Self.resolveURL(
               destinationURLString,
               baseURL: Self.activeBaseURL(for: activeSession?.navigation)
           )
        {
            SwiftUI.Button {
                activeSession?.navigate(to: targetURL)
            } label: {
                labelView
            }
        } else if let value {
            SwiftUI.NavigationLink(value: value) {
                labelView
            }
        } else if node.hasTemplate("destination") {
            SwiftUI.NavigationLink {
                if let activeSession {
                    node.childrenViews(in: "destination")
                        .environment(\.fyreStackAxis, nil)
                        .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                } else {
                    node.childrenViews(in: "destination")
                        .environment(\.fyreStackAxis, nil)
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
        } else if Self.hasRenderableLabelChildren(in: node) {
            node.childrenViews()
        } else if let title = node.attributeValue(for: "title") {
            SwiftUI.Text(title)
        } else if let destinationURLString = destinationURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !destinationURLString.isEmpty
        {
            SwiftUI.Text(destinationURLString)
        } else {
            EmptyView()
        }
    }

    @MainActor
    static func hasRenderableLabelChildren(in node: FyreNode) -> Bool {
        !node.renderableNonTemplateChildren().isEmpty
    }

    @MainActor
    static func activeBaseURL(for navigation: NavigationCoordinator?) -> URL? {
        navigation?.activeFullScreenCover?.url
            ?? navigation?.activeSheet?.url
            ?? navigation?.path.last?.url
            ?? navigation?.rootEntry?.url
    }

    static func resolveURL(_ raw: String, baseURL: URL?) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let baseURL, let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            return resolved
        }
        return URL(string: trimmed)
    }
}
