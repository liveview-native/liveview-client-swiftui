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

    private var rawDestination: String? {
        node.attributeValue(for: "destination") ?? node.attributeValue(for: "href")
    }

    private var destinationURL: URL? {
        guard let rawDestination else { return nil }
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed)
    }

    private var shouldOpenExternally: Bool {
        if node.boolAttribute("external") {
            return true
        }
        if node.attributeValue(for: "target") == "_blank" {
            return true
        }
        if let scheme = destinationURL?.scheme?.lowercased(),
           scheme != "http" && scheme != "https" {
            return true
        }
        return false
    }

    var body: some View {
        if let url = destinationURL {
            if shouldOpenExternally, url.scheme != nil {
                SwiftUI.Link(destination: url) {
                    node.childrenViews()
                }
            } else {
                SwiftUI.Button {
                    session?.navigate(to: url)
                } label: {
                    node.childrenViews()
                }
            }
        } else {
            node.childrenViews()
                .onAppear {
                    session?.recordDiagnostic(
                        "Missing or invalid `destination` on <Link>",
                        category: "Link"
                    )
                }
        }
    }
}
