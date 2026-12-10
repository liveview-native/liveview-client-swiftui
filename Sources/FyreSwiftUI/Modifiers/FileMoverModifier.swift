import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        try syntax.validateArguments(
            allowedLabels: ["isPresented", "file", "onCompletion"],
            maxUnlabeled: 0,
            modifier: "FileMoverModifier"
        )
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FileMoverModifier", argument: "isPresented")
        }

        let file: URL? = try syntax.parseOptionalArgument(named: "file", modifier: "FileMoverModifier")

        let onCompletion: String
        if let onCompletionArg = syntax.argument(named: "onCompletion") {
            guard let name = onCompletionArg.expression.identifierName else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "FileMoverModifier",
                    argument: "onCompletion",
                    reason: "expected event handler identifier"
                )
            }
            onCompletion = name
        } else {
            onCompletion = "fileMoveCompleted"
        }

        self = .fileMover(
            isPresented: isPresented,
            file: file,
            onCompletion: onCompletion
        )
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "FileMoverModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        FileMoverModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(iOS) || os(macOS) || os(visionOS)
private struct FileMoverModifierBody: View {
    let modifier: FileMoverModifier
    let content: FileMoverModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        if !effectiveFrozen, let activeNode, let activeSession {
            switch modifier {
            case .fileMover(let isPresented, let file, let onCompletion):
                content.fileMover(
                    isPresented: isPresented.binding(node: activeNode, session: activeSession),
                    file: file
                ) { result in
                    guard !effectiveFrozen else { return }
                    dispatchCompletionEvent(result: result, eventName: onCompletion, node: activeNode, session: activeSession)
                }
            }
        } else {
            content
        }
    }

    private func dispatchCompletionEvent(result: Result<URL, Error>, eventName: String, node: FyreNode, session: FyreTabSession) {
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
#endif
