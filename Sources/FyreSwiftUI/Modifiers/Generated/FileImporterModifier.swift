import SwiftUI
import SwiftSyntax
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

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        var errors: [Error] = []

        do {
            guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "isPresented")
            }
            guard let allowedContentTypes = syntax.argument(named: "allowedContentTypes").flatMap({ [UTType](syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "allowedContentTypes")
            }
            guard let allowsMultipleSelection = syntax.argument(named: "allowsMultipleSelection").flatMap({ Bool(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "allowsMultipleSelection")
            }
            let onCompletion = syntax.argument(named: "onCompletion")
                .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "fileImportCompleted"

            self = .multipleSelection(
                isPresented: isPresented,
                allowedContentTypes: allowedContentTypes,
                allowsMultipleSelection: allowsMultipleSelection,
                onCompletion: onCompletion
            )
            return
        } catch {
            errors.append(error)
        }

        do {
            guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "isPresented")
            }
            guard let allowedContentTypes = syntax.argument(named: "allowedContentTypes").flatMap({ [UTType](syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FileImporterModifier", argument: "allowedContentTypes")
            }
            let onCompletion = syntax.argument(named: "onCompletion")
                .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "fileImportCompleted"

            self = .singleSelection(
                isPresented: isPresented,
                allowedContentTypes: allowedContentTypes,
                onCompletion: onCompletion
            )
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "FileImporterModifier", errors: errors)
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

    var body: some View {
        if let node, let session {
            switch modifier {
            case .singleSelection(let isPresented, let allowedContentTypes, let onCompletion):
                content.fileImporter(
                    isPresented: isPresented.binding(node: node, session: session),
                    allowedContentTypes: allowedContentTypes
                ) { result in
                    dispatchCompletionEvent(result: result.map { [$0] }, eventName: onCompletion, isSingleSelection: true, node: node, session: session)
                }

            case .multipleSelection(let isPresented, let allowedContentTypes, let allowsMultipleSelection, let onCompletion):
                content.fileImporter(
                    isPresented: isPresented.binding(node: node, session: session),
                    allowedContentTypes: allowedContentTypes,
                    allowsMultipleSelection: allowsMultipleSelection
                ) { result in
                    dispatchCompletionEvent(result: result, eventName: onCompletion, isSingleSelection: !allowsMultipleSelection, node: node, session: session)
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
