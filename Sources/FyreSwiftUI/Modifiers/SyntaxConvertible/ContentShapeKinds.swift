//
//  ContentShapeKinds.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

extension ContentShapeKinds: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
            return nil
        }
        
        let name = memberAccess.declName.baseName.text
        
        switch name {
        case "interaction":
            self = .interaction
        #if !os(tvOS) && !os(watchOS)
        case "dragPreview":
            self = .dragPreview
        #endif
        case "accessibility":
            self = .accessibility
        default:
            return nil
        }
    }
}
