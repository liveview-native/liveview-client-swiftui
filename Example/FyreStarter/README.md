# FyreStarter

Minimal SwiftPM / SwiftUI starter template showing how to embed **FyreSwiftUI** in a multiplatform Apple app (iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, visionOS 2+).

## What It Demonstrates

- **Booting `FyreEngine` & mounting `FyreView`** in ~30 lines ([FyreStarterApp.swift](Sources/FyreStarterApp.swift)).
- **Static VML route + declarative `<FontFace>`** for remote `.ttf`/`.otf` web fonts with automatic CoreText registration and swap ([StarterRoutes.swift](Sources/StarterRoutes.swift)).
- **RFC 9110 `Accept`-negotiated dynamic route** (`/profile`) reading the live `FyreClientProfile` (`target`, `os`, `color-scheme`, `orientation`, `dynamic-type`, `locale`) synchronized automatically by `FyreView`.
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
| `Sources/FyreStarterApp.swift` | `@main` SwiftUI `App` wiring `LocalVMLMockHost` -> `FyreEngine` -> `FyreView`. |
| `Sources/StarterRoutes.swift` | Static `/` route, `<FontFace>`, negotiated `/profile` route, and `onInput` diff handler. |

## Next Steps

- Replace `LocalVMLMockHost` with your own `FyreEngineHost` implementation (or Crane host) to stream VML commits from a live server or local JS bundle.
- Pair with [`Packages/fyre-react-dom/`](../../Packages/fyre-react-dom/README.md) to author interactive VML UIs in React / JSX with exact PascalCase tags and string `style="..."` modifier chains.
