import SwiftUI
/// Modifier for navigationDocument(_:).
/// Only the URL variant is supported since Transferable types cannot be created at runtime.
public enum NavigationDocumentModifier: @unchecked Sendable {
    #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
    case navigationDocument(Foundation.URL)
    #endif
}

extension NavigationDocumentModifier: RuntimeViewModifier {
    public static var baseName: String { "navigationDocument" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "NavigationDocumentModifier")
        var errors: [Error] = []
        #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            do {
                guard let url = syntax.unlabeledArgument(at: 0).flatMap({ Foundation.URL(syntax: $0.expression) }) else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "NavigationDocumentModifier", argument: "url")
                }
                self = .navigationDocument(url)
                return
            } catch {
                errors.append(error)
            }
        }
        #endif
        throw ModifierParseError.noMatchingVariant(modifier: "NavigationDocumentModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
        case .navigationDocument(let url):
            if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
                _content.navigationDocument(url)
            } else {
                _content
            }
        #endif
        }
    }
}
