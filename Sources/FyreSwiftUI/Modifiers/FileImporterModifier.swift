import SwiftUI
import UniformTypeIdentifiers
import FyreBridge

/// Modifier for presenting a system file import interface.
@MainActor
public enum FileImporterModifier: @unchecked Sendable {
    case singleSelection(
        isPresented: NodeBinding<Bool>,
        allowedContentTypes: [UTType],
        onCompletion: String
    )
    case multipleSelection(
        isPresented: NodeBinding<Bool>,
        allowedContentTypes: [UTType],
        allowsMultipleSelection: Bool,
        onCompletion: String
    )
}

extension FileImporterModifier: RuntimeViewModifier {
    public static var baseName: String { "fileImporter" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        try syntax.validateArguments(
            allowedLabels: ["isPresented", "allowedContentTypes", "allowsMultipleSelection", "onCompletion"],
            maxUnlabeled: 0,
            modifier: "FileImporterModifier"
        )
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "isPresented")
        }
        guard let allowedContentTypes = syntax.argument(named: "allowedContentTypes").flatMap({ [UTType](syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "allowedContentTypes")
        }

        let onCompletion: String
        if let onCompletionArg = syntax.argument(named: "onCompletion") {
            guard let name = onCompletionArg.expression.identifierName else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "FileImporterModifier",
                    argument: "onCompletion",
                    reason: "expected event handler identifier"
                )
            }
            onCompletion = name
        } else {
            onCompletion = "fileImportCompleted"
        }

        if let multipleArg = syntax.argument(named: "allowsMultipleSelection") {
            guard let allowsMultipleSelection = Bool(syntax: multipleArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "FileImporterModifier",
                    argument: "allowsMultipleSelection",
                    reason: "could not parse '\(multipleArg.expression.boundedDescription())' as Bool"
                )
            }
            self = .multipleSelection(
                isPresented: isPresented,
                allowedContentTypes: allowedContentTypes,
                allowsMultipleSelection: allowsMultipleSelection,
                onCompletion: onCompletion
            )
            return
        }

        self = .singleSelection(
            isPresented: isPresented,
            allowedContentTypes: allowedContentTypes,
            onCompletion: onCompletion
        )
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "FileImporterModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        FileImporterModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(iOS) || os(macOS) || os(visionOS)
private struct FileImporterModifierBody: View {
    let modifier: FileImporterModifier
    let content: FileImporterModifier.Content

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
            case .singleSelection(let isPresented, let allowedContentTypes, let onCompletion):
                content.fileImporter(
                    isPresented: isPresented.binding(node: activeNode, session: activeSession),
                    allowedContentTypes: allowedContentTypes
                ) { result in
                    guard !effectiveFrozen else { return }
                    dispatchCompletionEvent(result: result.map { [$0] }, eventName: onCompletion, isSingleSelection: true, node: activeNode, session: activeSession)
                }

            case .multipleSelection(let isPresented, let allowedContentTypes, let allowsMultipleSelection, let onCompletion):
                content.fileImporter(
                    isPresented: isPresented.binding(node: activeNode, session: activeSession),
                    allowedContentTypes: allowedContentTypes,
                    allowsMultipleSelection: allowsMultipleSelection
                ) { result in
                    guard !effectiveFrozen else { return }
                    dispatchCompletionEvent(result: result, eventName: onCompletion, isSingleSelection: !allowsMultipleSelection, node: activeNode, session: activeSession)
                }
            }
        } else {
            content
        }
    }

    private func dispatchCompletionEvent(result: Result<[URL], Error>, eventName: String, isSingleSelection: Bool, node: FyreNode, session: FyreTabSession) {
        switch result {
        case .success(let urls):
            let urlStrings = urls.map(\.absoluteString)
            var detail: [String: Any] = [
                "success": true,
                "urls": urlStrings
            ]
            if isSingleSelection, let firstURL = urlStrings.first {
                detail["url"] = firstURL
            }
            session.dispatchCustomEvent(node.id, name: eventName, detail: detail)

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
