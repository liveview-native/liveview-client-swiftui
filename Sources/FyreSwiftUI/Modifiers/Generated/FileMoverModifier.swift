import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for presenting a system file move interface.
@MainActor
public enum FileMoverModifier: @unchecked Sendable {
    case fileMover(
        isPresented: NodeBinding<Bool>,
        file: URL?,
        onCompletion: String
    )
}

extension FileMoverModifier: RuntimeViewModifier {
    public static var baseName: String { "fileMover" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FileMoverModifier", argument: "isPresented")
        }

        let file: URL? = syntax.argument(named: "file").flatMap({ URL(syntax: $0.expression) })
        let onCompletion = syntax.argument(named: "onCompletion")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "fileMoveCompleted"

        self = .fileMover(
            isPresented: isPresented,
            file: file,
            onCompletion: onCompletion
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        FileMoverModifierBody(modifier: self, content: _content)
    }
}

private struct FileMoverModifierBody: View {
    let modifier: FileMoverModifier
    let content: FileMoverModifier.Content

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        switch modifier {
        case .fileMover(let isPresented, let file, let onCompletion):
            content.fileMover(
                isPresented: isPresented.binding(node: node, session: session),
                file: file
            ) { result in
                dispatchCompletionEvent(result: result, eventName: onCompletion)
            }
        }
    }

    private func dispatchCompletionEvent(result: Result<URL, Error>, eventName: String) {
        switch result {
        case .success(let url):
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "success": true,
                    "url": url.absoluteString
                ]
            )

        case .failure(let error):
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "success": false,
                    "error": error.localizedDescription
                ]
            )
        }
    }
}
