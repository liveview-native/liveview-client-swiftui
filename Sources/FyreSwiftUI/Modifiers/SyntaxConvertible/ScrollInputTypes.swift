import SwiftUI
import SwiftSyntax

// MARK: - ScrollInputBehavior

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension ScrollInputBehavior: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else {
            return nil
        }

        switch memberAccess.declName.baseName.text {
        case "enabled": self = .enabled
        case "disabled": self = .disabled
        default: return nil
        }
    }
}
#endif

// MARK: - ScrollInputKind

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension ScrollInputKind: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        #if os(watchOS) || os(visionOS)
        // Handle member access (e.g., .look, .handGestureShortcut)
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            #if os(watchOS)
            case "handGestureShortcut":
                self = .handGestureShortcut
                return
            #endif
            #if os(visionOS)
            case "look":
                if #available(visionOS 26.0, *) {
                    self = .look
                    return
                }
                return nil
            #endif
            default:
                return nil
            }
        }
        #endif

        #if os(visionOS)
        // Handle function call (e.g., .look(axes: .vertical))
        if let funcCall = syntax.as(FunctionCallExprSyntax.self),
           let memberAccess = funcCall.calledExpression.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            case "look":
                if #available(visionOS 26.0, *) {
                    let axes: Axis.Set = funcCall.argument(named: "axes").flatMap({ Axis.Set(syntax: $0.expression) }) ?? [.vertical]
                    self = .look(axes: axes)
                    return
                }
                return nil
            default:
                return nil
            }
        }
        #endif

        return nil
    }
}
#endif
