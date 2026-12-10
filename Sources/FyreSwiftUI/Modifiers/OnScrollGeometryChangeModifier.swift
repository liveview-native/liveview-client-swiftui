import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for observing scroll geometry changes in `ScrollView`s.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollGeometryChangeModifier: @unchecked Sendable {
    case onScrollGeometryChange(action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollGeometryChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollGeometryChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "scrollGeometryChange"
        self = .onScrollGeometryChange(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onScrollGeometryChange(let action):
            OnScrollGeometryChangeModifierBody(eventName: action, content: _content)
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct OnScrollGeometryChangeModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onScrollGeometryChange(for: ScrollGeometryData.self) { geometry in
            ScrollGeometryData(
                contentOffsetX: geometry.contentOffset.x,
                contentOffsetY: geometry.contentOffset.y,
                contentSizeWidth: geometry.contentSize.width,
                contentSizeHeight: geometry.contentSize.height,
                containerSizeWidth: geometry.containerSize.width,
                containerSizeHeight: geometry.containerSize.height,
                visibleRectX: geometry.visibleRect.origin.x,
                visibleRectY: geometry.visibleRect.origin.y,
                visibleRectWidth: geometry.visibleRect.size.width,
                visibleRectHeight: geometry.visibleRect.size.height,
                contentInsetsTop: geometry.contentInsets.top,
                contentInsetsLeading: geometry.contentInsets.leading,
                contentInsetsBottom: geometry.contentInsets.bottom,
                contentInsetsTrailing: geometry.contentInsets.trailing
            )
        } action: { oldValue, newValue in
            guard let node, let session else { return }
            var detail = newValue.dictionary
            detail["oldValue"] = oldValue.dictionary
            session.dispatchCustomEvent(node.id, name: eventName, detail: detail)
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct ScrollGeometryData: Equatable {
    let contentOffsetX: CGFloat
    let contentOffsetY: CGFloat
    let contentSizeWidth: CGFloat
    let contentSizeHeight: CGFloat
    let containerSizeWidth: CGFloat
    let containerSizeHeight: CGFloat
    let visibleRectX: CGFloat
    let visibleRectY: CGFloat
    let visibleRectWidth: CGFloat
    let visibleRectHeight: CGFloat
    let contentInsetsTop: CGFloat
    let contentInsetsLeading: CGFloat
    let contentInsetsBottom: CGFloat
    let contentInsetsTrailing: CGFloat

    var dictionary: [String: Any] {
        [
            "contentOffset": ["x": Double(contentOffsetX), "y": Double(contentOffsetY)],
            "contentSize": ["width": Double(contentSizeWidth), "height": Double(contentSizeHeight)],
            "containerSize": ["width": Double(containerSizeWidth), "height": Double(containerSizeHeight)],
            "visibleRect": [
                "x": Double(visibleRectX),
                "y": Double(visibleRectY),
                "width": Double(visibleRectWidth),
                "height": Double(visibleRectHeight)
            ],
            "contentInsets": [
                "top": Double(contentInsetsTop),
                "leading": Double(contentInsetsLeading),
                "bottom": Double(contentInsetsBottom),
                "trailing": Double(contentInsetsTrailing)
            ]
        ]
    }
}
