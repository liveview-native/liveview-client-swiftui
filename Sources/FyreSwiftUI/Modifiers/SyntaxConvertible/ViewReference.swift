import SwiftUI
import SwiftSyntax

public struct ViewReference: View, @preconcurrency SyntaxConvertible {
    @Environment(FyreNode.self) private var node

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
        if let reference {
            node.childrenViews(in: reference, default: false)
        }
    }
}
