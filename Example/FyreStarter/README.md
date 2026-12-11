# FyreStarter

Minimal SwiftPM / SwiftUI starter template showing how to embed **FyreSwiftUI** in a multiplatform Apple app (iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, visionOS 2+).

## What It Demonstrates

- **Booting `FyreEngine` & mounting `FyreView`** in under 40 lines ([FyreStarterApp.swift](Sources/FyreStarterApp.swift)), passing app-bundled lifecycle templates and a `FyreReachabilityMonitor`.
- **VML §3.1/§3.3 `<vml><head><body>` envelope & lifecycle templates** ([StarterRoutes.swift](Sources/StarterRoutes.swift)):
  - App-bundled `launch`, `connecting`, `disconnected`, and `error` fallbacks (`StarterRoutes.bundledLifecycleVML`) passed to `FyreEngine(host:bundledLifecycleTemplates:)`.
  - Server-delivered `<head>` templates on `/` (`disconnected` with `presentation="overlay"` and `error` with `presentation="replace"` + `<Text context="errorMessage">`) that override and cache per-origin once connected, alongside declarative `<FontFace>` in `<head>`.
- **PWA-aware reachability & offline-cached routes**: `FyreReachabilityMonitor` wired into `FyreView(url:engine:reachability:)` alongside offline-cached `/` and RFC 9110 `Accept`-negotiated `/profile` routes (`registerOfflineCachedRoute` / `registerDynamicOfflineCachedRoute`).
- **Interactive button & text input handling** via `LocalVMLMockHost.onInput` emitting atomic `RenderOp.setText` diffs without re-parsing the view tree.

## Build & Run

```bash
# Build cleanly with Swift 6 strict concurrency
swift build --package-path Example/FyreStarter

# Launch the starter app on macOS
swift run --package-path Example/FyreStarter
```

## Structure

| File | Purpose |
| --- | --- |
| `Package.swift` | Minimal SwiftPM manifest depending on `FyreBridge` and `FyreSwiftUI` (`../..`). |
| `Sources/FyreStarterApp.swift` | `@main` SwiftUI `App` wiring `LocalVMLMockHost`, bundled lifecycle templates, `FyreReachabilityMonitor`, `FyreEngine`, and `FyreView`. |
| `Sources/StarterRoutes.swift` | Bundled `<vml><head>` lifecycle templates, spec-compliant `<!doctype swiftui+vml>` `/` and `/profile` offline-cached routes, `<FontFace>`, and `onInput` diff handler. |

## Next Steps

- Replace `LocalVMLMockHost` with your own `FyreEngineHost` implementation (or Crane host) to stream VML commits from a live server or local JS bundle.
- Pair with [`Packages/fyre-react-dom/`](../../Packages/fyre-react-dom/README.md) to author interactive VML UIs in React / JSX with exact PascalCase tags and string `style="..."` modifier chains.
