import SwiftUI

#if os(macOS)
extension FileDialogBrowserOptions: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = FileDialogBrowserOptions()
            for element in elements {
                guard let option = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(option)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> FileDialogBrowserOptions? {
        guard let name = syntax.memberName(allowingBase: "FileDialogBrowserOptions") else {
            return nil
        }

        switch name {
        case "enumeratePackages": return .enumeratePackages
        case "includeHiddenFiles": return .includeHiddenFiles
        case "displayFileExtensions": return .displayFileExtensions
        default: return nil
        }
    }
}
#endif
