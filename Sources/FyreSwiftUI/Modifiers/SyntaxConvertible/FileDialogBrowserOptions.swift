import SwiftUI

#if os(macOS)
extension FileDialogBrowserOptions: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "enumeratePackages": self = .enumeratePackages
        case "includeHiddenFiles": self = .includeHiddenFiles
        case "displayFileExtensions": self = .displayFileExtensions
        default: return nil
        }
    }
}
#endif
