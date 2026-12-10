import SwiftUI

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
extension PageTabViewStyle.IndexDisplayMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["PageTabViewStyle.IndexDisplayMode", "IndexDisplayMode"]) else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "always": self = .always
        case "never": self = .never
        default: return nil
        }
    }
}

extension PageIndexViewStyle.BackgroundDisplayMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["PageIndexViewStyle.BackgroundDisplayMode", "BackgroundDisplayMode"]) else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        #if !os(watchOS)
        case "interactive": self = .interactive
        case "always": self = .always
        #endif
        case "never": self = .never
        default: return nil
        }
    }
}
#endif
