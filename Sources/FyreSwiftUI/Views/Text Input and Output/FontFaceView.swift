import SwiftUI
import FyreBridge

/// Declarative VML `@font-face` element that loads a remote (or local `file://`) font file
/// into `FyreEngine.fontRegistry` as soon as the DOM commit lands (zero layout footprint or
/// stack spacing impact; triggers reactive SwiftUI redraws automatically on completion).
///
/// ## Attributes
/// * `family` — Required CSS font family alias referenced by `font(.custom("...", size: ...))`.
/// * `src` — Required `http://`, `https://`, or `file://` URL to a `.ttf`, `.otf`, or `.ttc` font file.
/// * `weight` — Optional CSS weight (`100`–`900`, `regular`, `bold`, `semibold`, etc.; default `regular`).
/// * `fontStyle` — Optional CSS style (`normal`, `italic`, `oblique`; default `normal`).
/// * `display` — Optional CSS `font-display` policy (`swap`, `block`, `fallback`, `optional`, `auto`; default `swap`).
struct FontFaceView: View {
    let node: FyreNode

    var body: some View {
        SwiftUI.EmptyView()
    }

    @MainActor
    static func descriptor(for node: FyreNode, baseURL: URL?) -> FyreFontFaceDescriptor? {
        guard node.kind == .element,
              node.tagName == "FontFace",
              let rawFamily = node.attributeValue(for: "family")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawFamily.isEmpty,
              let rawSrc = node.attributeValue(for: "src")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawSrc.isEmpty else {
            return nil
        }

        let resolvedURL: URL?
        if let direct = URL(string: rawSrc), direct.scheme != nil {
            resolvedURL = direct
        } else if let baseURL {
            resolvedURL = URL(string: rawSrc, relativeTo: baseURL)?.absoluteURL
        } else {
            resolvedURL = nil
        }
        guard let resolvedURL else { return nil }

        let weight = node.attributeValue(for: "weight").flatMap(FyreFontWeight.init(cssValue:)) ?? .regular
        let style = (node.attributeValue(for: "fontStyle") ?? node.attributeValue(for: "font-style"))
            .flatMap(FyreFontStyle.init(cssValue:)) ?? .normal
        let display = node.attributeValue(for: "display").flatMap(FyreFontDisplay.init(cssValue:)) ?? .swap

        return FyreFontFaceDescriptor(
            family: rawFamily,
            sourceURL: resolvedURL,
            weight: weight,
            style: style,
            display: display
        )
    }
}
