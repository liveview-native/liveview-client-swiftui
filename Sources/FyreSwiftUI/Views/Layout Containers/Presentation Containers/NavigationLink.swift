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
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @Environment(\.fyreInsideCoordinatedNavigationStack) private var insideCoordinatedNavigationStack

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
                guard !node.isDisabled else { return }
                FyreControlHelpers.navigate(
                    node,
                    to: targetURL,
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            } label: {
                labelView
            }
        } else if let value {
            if insideCoordinatedNavigationStack || activeSession != nil {
                SwiftUI.Button {
                    guard !node.isDisabled else { return }
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    let lower = trimmed.lowercased()
                    if (trimmed.hasPrefix("/") || lower.hasPrefix("http://") || lower.hasPrefix("https://")),
                       let targetURL = Self.resolveURL(
                           trimmed,
                           baseURL: Self.activeBaseURL(for: activeSession?.navigation)
                       )
                    {
                        FyreControlHelpers.navigate(
                            node,
                            to: targetURL,
                            session: session,
                            fyreContext: fyreContext,
                            isFrozenSnapshot: isFrozenSnapshot
                        )
                    } else {
                        FyreControlHelpers.activate(
                            node,
                            session: session,
                            fyreContext: fyreContext,
                            isFrozenSnapshot: isFrozenSnapshot
                        )
                        FyreControlHelpers.dispatchCustomEvent(
                            node,
                            name: "navigate",
                            detail: ["value": value],
                            session: session,
                            fyreContext: fyreContext,
                            isFrozenSnapshot: isFrozenSnapshot
                        )
                    }
                } label: {
                    labelView
                }
            } else {
                SwiftUI.NavigationLink(value: value) {
                    labelView
                }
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
        SwiftUI.Group {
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
        .environment(\.fyreStackAxis, nil)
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
        if let sanitized = FyreNode.sanitizedURL(
            from: trimmed,
            relativeTo: baseURL,
            allowedSchemes: FyreNode.defaultAllowedURLSchemes
        ) {
            return sanitized
        }
        if baseURL == nil,
           let candidate = URL(string: trimmed),
           candidate.scheme == nil
        {
            return candidate
        }
        return nil
    }
}
