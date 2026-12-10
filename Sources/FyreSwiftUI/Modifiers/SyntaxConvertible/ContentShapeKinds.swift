//
//  ContentShapeKinds.swift
//  FyreSwiftUI
//

import SwiftUI

extension ContentShapeKinds: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = ContentShapeKinds()
            for element in elements {
                guard let kind = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(kind)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> ContentShapeKinds? {
        guard let name = syntax.memberName(allowingBase: "ContentShapeKinds") else {
            return nil
        }

        switch name {
        case "interaction":
            return .interaction
        #if !os(tvOS) && !os(watchOS)
        case "dragPreview":
            return .dragPreview
        #endif
        case "accessibility":
            return .accessibility
        default:
            return nil
        }
    }
}
