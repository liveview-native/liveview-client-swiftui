import SwiftUI
import SwiftSyntax

public struct ViewReference: View, @preconcurrency SyntaxConvertible {
    @Environment(FyreNode.self) private var node: FyreNode?

    let reference: String?

    public init(reference: String?) {
        self.reference = reference
    }

    public init?(syntax: some SyntaxProtocol) {
        guard let name = syntax.as(DeclReferenceExprSyntax.self)?.baseName.text else {
            return nil
        }
        self.reference = name
    }

    public var body: some View {
        if let reference, let node {
            node.childrenViews(in: reference, default: false)
        } else {
            EmptyView()
        }
    }
}
