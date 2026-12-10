//
//  NamespaceContext.swift
//  FyreSwiftUI
//

import SwiftUI

/// Creates a SwiftUI animation/focus namespace for child elements.
///
/// Publishes the namespace to `\.fyreNamespace` and, when an `id` attribute is
/// provided, registers it under `\.namespaces[id]` for modifiers such as
/// `matchedGeometryEffect(id:in:)`.
struct NamespaceContext: View {
    let node: FyreNode

    private var id: String? {
        node.attributeValue(for: "id")
    }

    @Namespace private var namespace
    @Environment(\.namespaces) private var namespaces

    var body: some View {
        if let id, !id.isEmpty {
            node.childrenViews()
                .environment(\.fyreNamespace, namespace)
                .environment(\.namespaces, namespaces.merging([id: namespace], uniquingKeysWith: { $1 }))
        } else {
            node.childrenViews()
                .environment(\.fyreNamespace, namespace)
        }
    }
}

extension EnvironmentValues {
    private enum NamespacesKey: EnvironmentKey {
        static let defaultValue: [String: Namespace.ID] = [:]
    }

    var namespaces: [String: Namespace.ID] {
        get { self[NamespacesKey.self] }
        set { self[NamespacesKey.self] = newValue }
    }
}
