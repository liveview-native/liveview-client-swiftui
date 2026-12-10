//
//  Link.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Opens a URL externally via `SwiftUI.Link` or navigates in-app via `FyreTabSession.navigate(to:)`.
///
/// ## Attributes
/// * `destination` / `href` - Target URL (absolute or relative).
/// * `target` - Set to `"_blank"` to force opening externally.
/// * `external` - Boolean attribute to force opening externally.
struct Link: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private func resolveDestinationURL() -> (url: URL?, hadNonEmptyInput: Bool) {
        let baseURL = FyreControlHelpers.activeURL(for: activeSession)
        if let rawDest = node.attributeValue(for: "destination"),
           !rawDest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return (node.safeLinkURL(for: "destination", relativeTo: baseURL, session: activeSession), true)
        }
        if let rawHref = node.attributeValue(for: "href"),
           !rawHref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return (node.safeLinkURL(for: "href", relativeTo: baseURL, session: activeSession), true)
        }
        return (nil, false)
    }

    private func shouldOpenExternally(url: URL) -> Bool {
        if node.boolAttribute("external") {
            return true
        }
        if node.attributeValue(for: "target") == "_blank" {
            return true
        }
        if let scheme = url.scheme?.lowercased(),
           scheme != "http" && scheme != "https" {
            return true
        }
        return false
    }

    var body: some View {
        let resolved = resolveDestinationURL()
        if let url = resolved.url {
            if shouldOpenExternally(url: url), url.scheme != nil {
                SwiftUI.Link(destination: url) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            } else {
                SwiftUI.Button {
                    guard !isDisabled else { return }
                    FyreControlHelpers.navigate(
                        node,
                        to: url,
                        session: session,
                        fyreContext: fyreContext,
                        isFrozenSnapshot: isFrozenSnapshot
                    )
                } label: {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            }
        } else {
            if !resolved.hadNonEmptyInput {
                let rawDest = node.attributeValue(for: "destination") ?? node.attributeValue(for: "href") ?? ""
                let _ = FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Missing or invalid destination URL on <Link> (\"\(rawDest)\") — rendering label without link.",
                    hint: "Provide a valid URL in the 'destination' or 'href' attribute of <Link>.",
                    node: node,
                    session: activeSession,
                    dedupeKey: "link-url:\(node.id):\(rawDest)",
                    deferSessionRecord: true
                )
            }
            SwiftUI.Group {
                node.childrenViews()
                    .environment(\.fyreStackAxis, nil)
            }
        }
    }
}
