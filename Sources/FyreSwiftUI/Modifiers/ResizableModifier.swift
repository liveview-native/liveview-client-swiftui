//
//  ResizableModifier.swift
//  FyreSwiftUI
//
//  Auto-generated modifier for Image.resizable()
//

import SwiftUI

/// Image modifier for `resizable(capInsets:resizingMode:)`
@MainActor
enum ResizableModifier: RuntimeImageModifier {
    case resizable0
    case resizable1(capInsets: EdgeInsets)
    case resizable2(resizingMode: Image.ResizingMode)
    case resizable3(capInsets: EdgeInsets, resizingMode: Image.ResizingMode)
    
    static let baseName = "resizable"
    
    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["capInsets", "resizingMode"], maxUnlabeled: 0, modifier: "ResizableModifier")
        let args = syntax.arguments

        if args.isEmpty {
            self = .resizable0
            return
        }

        var capInsets: EdgeInsets?
        var resizingMode: Image.ResizingMode?

        for arg in args {
            switch arg.label {
            case "capInsets":
                guard let parsed = EdgeInsets(syntax: arg.expression),
                      parsed.top.isFinite, parsed.leading.isFinite,
                      parsed.bottom.isFinite, parsed.trailing.isFinite else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "ResizableModifier",
                        argument: "capInsets",
                        reason: "could not parse '\(arg.expression.trimmedDescription)' as finite EdgeInsets"
                    )
                }
                capInsets = parsed
            case "resizingMode":
                guard let parsed = Image.ResizingMode(syntax: arg.expression) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "ResizableModifier",
                        argument: "resizingMode",
                        reason: "could not parse '\(arg.expression.trimmedDescription)' as Image.ResizingMode"
                    )
                }
                resizingMode = parsed
            default:
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ResizableModifier",
                    argument: arg.label ?? "",
                    reason: "unknown argument label '\(arg.label ?? "")'"
                )
            }
        }

        if let capInsets, let resizingMode {
            self = .resizable3(capInsets: capInsets, resizingMode: resizingMode)
        } else if let capInsets {
            self = .resizable1(capInsets: capInsets)
        } else if let resizingMode {
            self = .resizable2(resizingMode: resizingMode)
        } else {
            throw ModifierParseError.noMatchingVariant(modifier: "ResizableModifier", errors: [])
        }
    }
    
    func imageBody(content: SwiftUI.Image) -> SwiftUI.Image {
        switch self {
        case .resizable0:
            return content.resizable()
        case .resizable1(let capInsets):
            return content.resizable(capInsets: capInsets)
        case .resizable2(let resizingMode):
            return content.resizable(resizingMode: resizingMode)
        case .resizable3(let capInsets, let resizingMode):
            return content.resizable(capInsets: capInsets, resizingMode: resizingMode)
        }
    }
}
