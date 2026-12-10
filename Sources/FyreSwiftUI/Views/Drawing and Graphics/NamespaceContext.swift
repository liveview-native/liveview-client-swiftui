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

    @Namespace private var namespace
    @Environment(\.namespaces) private var namespaces
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var trimmedID: String? {
        guard let raw = node.explicitID else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var resolvedNamespaces: [String: Namespace.ID] {
        guard let id = trimmedID else {
            return namespaces
        }
        var updated = namespaces
        updated[id] = namespace
        return updated
    }

    var body: some View {
        let _ = emitDiagnosticsIfNeeded()
        SwiftUI.Group {
            node.childrenViews()
        }
        .environment(\.fyreNamespace, namespace)
        .environment(\.fyreContext, fyreContext.withNamespace(namespace))
        .environment(\.namespaces, resolvedNamespaces)
    }

    private func emitDiagnosticsIfNeeded() {
        guard let id = trimmedID else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "<NamespaceContext> is missing a non-empty 'id' attribute — namespace will not be registered in EnvironmentValues.namespaces.",
                hint: "Provide a non-empty 'id' attribute on <NamespaceContext> (e.g. id=\"hero\").",
                node: node,
                session: activeSession,
                dedupeKey: "ns-empty-id:\(node.id)",
                deferSessionRecord: true
            )
            return
        }

        if namespaces[id] != nil {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "<NamespaceContext id=\"\(id)\"> shadows an ancestor namespace with the same id.",
                hint: "Use distinct 'id' values for nested <NamespaceContext> elements.",
                node: node,
                session: activeSession,
                dedupeKey: "ns-shadow:\(node.id):\(id)",
                deferSessionRecord: true
            )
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
