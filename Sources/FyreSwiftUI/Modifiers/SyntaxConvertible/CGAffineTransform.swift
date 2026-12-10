//
//  CGAffineTransform.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

extension CGAffineTransform: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle .identity / CGAffineTransform.identity
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.declName.baseName.text == "identity" {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            if base == nil || base == "CGAffineTransform" {
                self = .identity
                return
            }
            return nil
        }

        // Handle CGAffineTransform(...) / .init(...) constructor calls
        guard let functionCall = syntax.as(FunctionCallExprSyntax.self) else {
            return nil
        }

        let isValidCall: Bool
        if let declRef = functionCall.calledExpression.as(DeclReferenceExprSyntax.self) {
            isValidCall = declRef.baseName.text == "CGAffineTransform"
        } else if let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            isValidCall = memberAccess.declName.baseName.text == "init" && (base == nil || base == "CGAffineTransform")
        } else {
            isValidCall = false
        }

        guard isValidCall else { return nil }

        let args = functionCall.arguments

        // CGAffineTransform() -> identity
        if args.isEmpty {
            self = .identity
            return
        }

        // CGAffineTransform(rotationAngle: CGFloat)
        if args.count == 1,
           let rotationArg = functionCall.argument(named: "rotationAngle"),
           let angle = CGFloat(syntax: rotationArg.expression),
           angle.isFinite {
            self = CGAffineTransform(rotationAngle: angle)
            return
        }

        // CGAffineTransform(scaleX: CGFloat, y: CGFloat)
        if args.count == 2,
           let scaleXArg = functionCall.argument(named: "scaleX"),
           let yArg = functionCall.argument(named: "y"),
           let scaleX = CGFloat(syntax: scaleXArg.expression),
           let y = CGFloat(syntax: yArg.expression),
           scaleX.isFinite, y.isFinite {
            self = CGAffineTransform(scaleX: scaleX, y: y)
            return
        }

        // CGAffineTransform(translationX: CGFloat, y: CGFloat)
        if args.count == 2,
           let translationXArg = functionCall.argument(named: "translationX"),
           let yArg = functionCall.argument(named: "y"),
           let translationX = CGFloat(syntax: translationXArg.expression),
           let y = CGFloat(syntax: yArg.expression),
           translationX.isFinite, y.isFinite {
            self = CGAffineTransform(translationX: translationX, y: y)
            return
        }

        // CGAffineTransform(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat)
        if args.count == 6,
           let aArg = functionCall.argument(named: "a"),
           let bArg = functionCall.argument(named: "b"),
           let cArg = functionCall.argument(named: "c"),
           let dArg = functionCall.argument(named: "d"),
           let txArg = functionCall.argument(named: "tx"),
           let tyArg = functionCall.argument(named: "ty"),
           let a = CGFloat(syntax: aArg.expression),
           let b = CGFloat(syntax: bArg.expression),
           let c = CGFloat(syntax: cArg.expression),
           let d = CGFloat(syntax: dArg.expression),
           let tx = CGFloat(syntax: txArg.expression),
           let ty = CGFloat(syntax: tyArg.expression),
           a.isFinite, b.isFinite, c.isFinite, d.isFinite, tx.isFinite, ty.isFinite {
            self = CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
            return
        }

        return nil
    }
}
