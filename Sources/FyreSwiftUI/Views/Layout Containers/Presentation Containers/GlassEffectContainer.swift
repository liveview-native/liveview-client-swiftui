//
//  GlassEffectContainer.swift
//  FyreSwiftUI
//
//  Created for iOS 26 / macOS 26 Liquid Glass container support.
//

import SwiftUI

/// Container that combines and morphs sibling Liquid Glass effects on OS 26+.
///
/// Renders `SwiftUI.GlassEffectContainer(spacing:)` on iOS/macOS/tvOS/watchOS 26+,
/// and transparently falls back to rendering its children on earlier OS versions and visionOS.
///
/// ## Attributes
/// * `spacing` — optional non-negative finite `CGFloat` distance at which sibling glass shapes begin merging.
struct GlassEffectContainer: View {
    let node: FyreNode

    private var spacing: CGFloat? {
        Self.resolvedSpacing(for: node)
    }

    @MainActor
    static func resolvedSpacing(for node: FyreNode) -> CGFloat? {
        FyreNumberParsing.parseNonNegativeCGFloat(node.attributeValue(for: "spacing"))
    }

    var body: some View {
        #if !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            SwiftUI.GlassEffectContainer(spacing: spacing) {
                node.childrenViews()
            }
        } else {
            node.childrenViews()
        }
        #else
        node.childrenViews()
        #endif
    }
}
