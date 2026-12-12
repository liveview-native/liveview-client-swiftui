import SwiftUI

public struct ViewReference: View, @preconcurrency SyntaxConvertible {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let reference: String?

    public init(reference: String?) {
        self.reference = reference
    }

    public init?(syntax: ModifierExpr) {
        switch syntax {
        case .slot(let name), .identifier(let name):
            guard !name.isEmpty, !name.hasPrefix("$") else {
                return nil
            }
            self.reference = name
        default:
            return nil
        }
    }

    public var body: some View {
        if let reference, let node {
            if !node.hasTemplate(reference) {
                let _ = FyreDiagnostics.emit(
                    severity: .warning,
                    category: .tag,
                    code: "FYRE-TAG-003",
                    message: "Modifier referenced template slot '\(reference)', but no direct child with template=\"\(reference)\" was found.",
                    hint: "Add a child element with template=\"\(reference)\" inside <\(node.tagName)>.",
                    node: node,
                    session: session,
                    dedupeKey: "slot-missing:\(node.id):\(reference)",
                    deferSessionRecord: true
                )
            }
            node.childrenViews(in: reference, default: false)
        } else {
            if let reference {
                let _ = FyreDiagnostics.emit(
                    severity: .warning,
                    category: .environment,
                    code: "FYRE-ENV-001",
                    message: "Cannot resolve template slot '\(reference)' because enclosing FyreNode is missing from SwiftUI environment.",
                    hint: "Ensure ViewReference is rendered inside a Fyre NodeView hierarchy.",
                    session: session,
                    dedupeKey: "slot-no-node:\(reference)",
                    deferSessionRecord: true
                )
            }
            EmptyView()
        }
    }
}
