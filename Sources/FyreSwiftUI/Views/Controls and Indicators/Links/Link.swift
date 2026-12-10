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

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private func resolveDestinationURL() -> URL? {
        let baseURL = FyreControlHelpers.activeURL(for: activeSession)
        return FyreControlHelpers.resolveURL(node.attributeValue(for: "destination"), relativeTo: baseURL)
            ?? FyreControlHelpers.resolveURL(node.attributeValue(for: "href"), relativeTo: baseURL)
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
        if let url = resolveDestinationURL() {
            if shouldOpenExternally(url: url), url.scheme != nil {
                SwiftUI.Link(destination: url) {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
                .disabled(isDisabled)
            } else {
                SwiftUI.Button {
                    guard !isDisabled else { return }
                    activeSession?.navigate(to: url)
                } label: {
                    node.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
                .disabled(isDisabled)
            }
        } else {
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
            SwiftUI.Group {
                node.childrenViews()
            }
            .disabled(isDisabled)
        }
    }
}
