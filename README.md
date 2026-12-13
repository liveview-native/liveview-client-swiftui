<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/fyre-project/fyre-brand/main/svg/fyre-lockup-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/fyre-project/fyre-brand/main/svg/fyre-lockup-light.svg" />
    <img alt="fyre" src="https://raw.githubusercontent.com/fyre-project/fyre-brand/main/svg/fyre-lockup-dark.svg" height="64" />
  </picture>
</p>

# FyreSwiftUI

A zero-dependency Swift 6 multiplatform SwiftUI runtime that renders native Apple UIs from live VML (View Markup Language) trees and atomic `RenderOp` diffs across **iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, and visionOS 2+**.

## Highlights

- **Zero External Dependencies** — Pure Swift 6 (`swift-tools-version: 6.2`) using only Apple platform frameworks (`SwiftUI`, `Observation`, `Synchronization`, `Foundation`, `os`).
- **5 Apple Platforms** — Native support and platform-aware guards for iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, and visionOS 2+.
- **Atomic Tree Diffing** — `FyreNodeStore` applies sequenced `RenderCommit` / `RenderOp` batches (`resetDocument`, `insertSubtree`, `removeSubtree`, `setAttribute`, `removeAttribute`, `setText`, `setControlState`, `setInteractionStates`, `setFocus`) with fine-grained `@Observable` SwiftUI invalidation.
- **Zero-Dependency Modifier Parser** — `ModifierSyntaxParser` and LRU-cached `ModifierParser` parse standard SwiftUI `style="..."` chains into **432 hand-maintained SwiftUI modifiers** across generic views, `Text`, `Image`, and `Shape` contexts, backed by 140 `SyntaxConvertible` type converters.
- **Native Navigation, Sheets & Dialogs** — `NavigationCoordinator` bridges host history traversal with SwiftUI `NavigationStack`, frozen outgoing swipe-back snapshots, native `.sheet` / `.fullScreenCover` presentations, and `alert()` / `confirm()` / `prompt()` dialogs.
- **Thread-Safe Layout Geometry** — `GeometrySnapshot` exposes layout boxes, scroll metrics, rendered text, and synchronous hit-testing via `Synchronization.Mutex` without hopping onto `@MainActor`.
- **Browser-Grade Fault Isolation** — Unknown tags, casing typos, bad modifier arguments, `NaN`/inverted control ranges, and throwing view builders degrade cleanly while emitting structured `FyreDiagnostics`.

## Package Modules

| Module | Description |
| --- | --- |
| **`FyreBridge`** | Actor-agnostic host protocol (`FyreEngineHost`), `RenderCommit` / `RenderOp` diff wire types, `FyreInputEvent`, `FyreControlState`, `GeometrySnapshot`, `LocalVMLMockHost`, and `ProgrammaticMockHost`. |
| **`FyreSwiftUI`** | Reactive SwiftUI runtime (`FyreEngine`, `FyreTabSession`, `FyreView`, `FyreNodeStore`, `FyreNode`, `NavigationCoordinator`, `FyreElementRegistry`, `ModifierSyntaxParser`, `ModifierParser`, 432 modifiers, and built-in SwiftUI views). |
| **`FyreShowcaseKit`** | Shared 12-screen interactive multiplatform showcase (`ShowcaseController`, `ShowcaseRootView`, and tailored VML fixtures for iOS/macOS/visionOS, tvOS, and watchOS). |
| **`FyrePreviewApp`** | SwiftPM executable launching the showcase directly on macOS (`swift run FyrePreviewApp`). |
| **`Example/FyreShowcase`** | Multiplatform Xcode app project (`project.yml` + XcodeGen) targeting iPhone, iPad, Mac, Apple Vision Pro, Apple TV, and Apple Watch. |

## Quick Start

### Rendering Local VML with `FyreEngine` and `FyreView`

```swift
import SwiftUI
import FyreBridge
import FyreSwiftUI

struct DemoView: View {
    @State private var engine: FyreEngine

    init() {
        let host = LocalVMLMockHost()
        host.registerRoute(
            "/hello",
            vml: """
            <VStack spacing="16" style="padding(24)">
                <Text style="font(.largeTitle).bold().foregroundStyle(.blue)">
                    Hello from Fyre
                </Text>
                <Button id="btn-greet" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="sparkles">
                        <Text>Tap Me</Text>
                    </Label>
                </Button>
            </VStack>
            """
        )
        _engine = State(initialValue: FyreEngine(host: host))
    }

    var body: some View {
        FyreView(url: URL(string: "fyre://local/hello")!, engine: engine)
    }
}
```

### Running the 12-Screen Multiplatform Showcase

Launch directly via SwiftPM on macOS:

```bash
swift run FyrePreviewApp
swift run FyrePreviewApp --route /navigation
swift run FyrePreviewApp --route=/benchmark
```

Or build and run the bundled `.app` on macOS and all Apple Simulators using `./scripts/run-showcase.sh`:

```bash
./scripts/run-showcase.sh list       # Inspect available simulators & supported OS versions
./scripts/run-showcase.sh macos      # Build & launch native macOS .app
./scripts/run-showcase.sh iphone     # Build & launch on iPhone Simulator (iOS 18.0+)
./scripts/run-showcase.sh ipad       # Build & launch on iPad Simulator (iOS 18.0+)
./scripts/run-showcase.sh vision     # Build & launch on Apple Vision Pro Simulator (visionOS 2.0+)
./scripts/run-showcase.sh watch      # Build & launch on Apple Watch Simulator (watchOS 11.0+)
./scripts/run-showcase.sh tv         # Build & launch on Apple TV Simulator (tvOS 18.0+)
./scripts/run-showcase.sh multi      # Launch side-by-side on iPhone + iPad (or custom selectors)
./scripts/run-showcase.sh all        # Launch across all 5 Apple simulator families
./scripts/run-showcase.sh xcode      # Open Example/FyreShowcase/FyreShowcase.xcodeproj
```

### Running Tests

```bash
# macOS SwiftPM test suite (Debug & Release)
swift test
swift test -c release

# Full multiplatform test suite across macOS + iOS, tvOS, watchOS, and visionOS Simulators
./scripts/test-simulators.sh all
./scripts/test-simulators.sh simulators   # iOS + tvOS + watchOS + visionOS only
./scripts/test-simulators.sh ios          # Single simulator platform (ios | tvos | watchos | visionos | macos)
```

## VML Markup Overview

### PascalCase Tags & `style="..."` Modifiers

VML uses exact case-sensitive SwiftUI tag names and applies modifiers via the `style` attribute:

```xml
<ScrollView>
    <VStack alignment="leading" spacing="12" style="padding(20)">
        <Text style="font(.title2).bold().foregroundStyle(.primary)">
            Typography &amp; Layout
        </Text>
        <Text style="font(.body).foregroundStyle(.secondary)">
            Nested <Text style="bold().foregroundStyle(.blue)">Text</Text> spans and
            inline <Image systemName="bolt.fill" /> SF Symbols compose natively.
        </Text>
        <Image systemName="star.fill" style="resizable().scaledToFit().frame(width: 48, height: 48).foregroundStyle(.orange)" />
        <Circle style="trim(from: 0, to: 0.75).stroke(.blue, lineWidth: 8).rotationEffect(.degrees(-90)).frame(width: 80, height: 80)" />
    </VStack>
</ScrollView>
```

### Named Templates

Containers with multiple view slots accept children marked with `template="..."`:

```xml
<Form style='formStyle(.grouped).navigationTitle("Settings")'>
    <Section>
        <Text template="header">Account</Text>
        <LabeledContent>
            <Text template="label">Status</Text>
            <Text template="content" style="foregroundStyle(.green)">Connected</Text>
        </LabeledContent>
    </Section>
</Form>
```

### Modifier Bindings (`$identifier`) & Events

Modifiers requiring `Binding` values bind to element attributes via `$attributeName`, and closure-based modifiers dispatch named custom events:

```xml
<VStack style='alert("Confirm Action?", isPresented: $showAlert, actions: alertActions).onTapGesture(perform: cardTapped)'>
    <Button template="alertActions" role="destructive">
        <Text>Confirm</Text>
    </Button>
    <Text>Tap to dispatch cardTapped</Text>
</VStack>
```

## Extending FyreSwiftUI

- **Custom Views**: Register PascalCase tags on `FyreElementRegistry` using `registry.registerView("MyCard") { node in MyCardView(node: node) }` or `registerThrowingView(...)` for automatic error-boundary fallback.
- **Custom Modifiers**: Conform to `RuntimeViewModifier` (or `RuntimeTextModifier`, `RuntimeImageModifier`, `RuntimeShapeModifier`), implement `init(syntax: ModifierCall) throws`, and register on `FyreElementRegistry` (built-in modifiers live in `Sources/FyreSwiftUI/Modifiers/` and are registered in `Sources/FyreSwiftUI/Modifiers/ModifierRegistration.swift`).
- **Custom Hosts**: Implement `FyreEngineHost` in `FyreBridge` to connect `FyreSwiftUI` to a live browser engine, WebSocket transport, or embedded runtime.

See [CLAUDE.md](CLAUDE.md) for detailed architecture conventions and contributor guidelines.
