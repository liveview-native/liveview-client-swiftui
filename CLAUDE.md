# CLAUDE.md

Engineering guide for **FyreSwiftUI** — a zero-dependency Swift 6 multiplatform SwiftUI rendering runtime for VML (View Markup Language) documents across **iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, and visionOS 2+**.

## Package Architecture

`Package.swift` uses `swift-tools-version: 6.2` with **zero external package dependencies** (`dependencies: []`):

| Target / Folder | Role |
| --- | --- |
| `Sources/FyreBridge` | Actor-agnostic protocol and value layer (`FyreEngineHost`, `FyreHostDelegate`, `RenderCommit`, `RenderOp`, `FyreSubtreeNode`, `FyreInputEvent`, `FyreControlState`, `GeometrySnapshot`, `LocalVMLMockHost`, `ProgrammaticMockHost`). Uses `Sendable` value types and `Synchronization.Mutex` with no `@MainActor` coupling. |
| `Sources/FyreSwiftUI` | `@MainActor` + `@Observable` SwiftUI runtime: `FyreEngine`, `FyreTabSession`, `FyreView`, `FyreNodeStore`, `FyreNode`, `NodeView`, `NavigationCoordinator`, `FyreElementRegistry`, `FyreDiagnostics`, zero-dependency `ModifierSyntaxParser` + LRU-cached `ModifierParser`, 140 `SyntaxConvertible` converters, 432 hand-maintained SwiftUI modifiers, and 58 SwiftUI view files. |
| `Sources/FyreShowcaseKit` | Shared 12-screen interactive showcase (`ShowcaseController`, `ShowcaseRootView`, `ShowcaseRoute`, and platform-tailored VML fixtures for iOS/macOS/visionOS, tvOS, and watchOS). |
| `Sources/FyrePreviewApp` | SwiftPM CLI/desktop showcase runner (`swift run FyrePreviewApp`). |
| `Example/FyreShowcase` | Multiplatform Xcode app & simulator test targets (`FyreShowcaseTests`, `FyreShowcaseWatchTests`) generated from `project.yml` via XcodeGen. |
| `Tests/FyreBridgeTests`, `Tests/FyreSwiftUITests` | Swift Testing (`Testing`) suites covering hosts, geometry, parser, modifiers, views, navigation, resiliency, and showcase fixtures. |

## Build, Test & Showcase Commands

```bash
swift build                                      # Build all SwiftPM targets
swift build --target FyreSwiftUI                 # Build a single target
swift test                                       # Run all SwiftPM unit tests (macOS)
swift test -c release                            # Run all SwiftPM unit tests in Release mode
swift test --filter "ModifierParserTests"        # Run a filtered test suite/case

# Run automated simulator unit/hosting tests across all 5 Apple platforms
./scripts/test-simulators.sh all                 # macOS + iOS + tvOS + watchOS + visionOS
./scripts/test-simulators.sh simulators          # iOS + tvOS + watchOS + visionOS simulators
./scripts/test-simulators.sh ios                 # iOS 18+ Simulator (FyreShowcaseTests)
./scripts/test-simulators.sh tvos                # tvOS 18+ Simulator (FyreShowcaseTests)
./scripts/test-simulators.sh watchos             # watchOS 11+ Simulator (FyreShowcaseWatchTests)
./scripts/test-simulators.sh visionos            # visionOS 2+ Simulator (FyreShowcaseTests)

# Run the 12-screen showcase via SwiftPM (macOS)
swift run FyrePreviewApp
swift run FyrePreviewApp --route /navigation
swift run FyrePreviewApp --route=/benchmark

# Build & launch the multiplatform Xcode app across Apple Simulators & macOS
./scripts/run-showcase.sh list                   # List available simulators & min OS compatibility
./scripts/run-showcase.sh macos                  # Native macOS .app bundle
./scripts/run-showcase.sh iphone                 # iPhone Simulator (iOS 18.0+)
./scripts/run-showcase.sh ipad                   # iPad Simulator (iOS 18.0+)
./scripts/run-showcase.sh vision                 # Apple Vision Pro Simulator (visionOS 2.0+)
./scripts/run-showcase.sh watch                  # Apple Watch Simulator (watchOS 11.0+)
./scripts/run-showcase.sh tv                     # Apple TV Simulator (tvOS 18.0+)
./scripts/run-showcase.sh multi                  # Side-by-side multi-simulator launch
./scripts/run-showcase.sh all                    # Launch across all 5 Apple simulator families
./scripts/run-showcase.sh xcode                  # Open Example/FyreShowcase/FyreShowcase.xcodeproj
```

## Code Style & Concurrency Guidelines

### Imports
Order: System frameworks (`Foundation`, `Observation`, `os`, `SwiftUI`, `Synchronization`, etc.) → Local modules (`FyreBridge`, `FyreSwiftUI`, `FyreShowcaseKit`).

### Naming & Type Patterns
- **Types / Protocols**: `PascalCase` (`FyreEngine`, `FyreTabSession`, `FyreNodeStore`, `RuntimeViewModifier`).
- **Variables / Functions / Enum Cases**: `camelCase`.
- **Swift 6 Strict Concurrency**:
  - Mark UI/runtime classes `@MainActor` (`FyreEngine`, `FyreTabSession`, `FyreNodeStore`, `FyreNode`, `FyreElementRegistry`, `ModifierParser`, `ShowcaseController`).
  - Keep `FyreBridge` types actor-agnostic `Sendable`, using `Synchronization.Mutex` for cross-thread shared state (`GeometrySnapshot`, mock hosts). Never invoke caller closures or release caller-owned objects while holding a `Mutex`.
  - Use `@Observable` for reactive SwiftUI state and `final class` for non-inheritable reference types.
  - Do not use `isolated deinit` unless gated to macOS 15.4+ / iOS 18.4+ (deployment targets are iOS 18.0 / macOS 15.0 / tvOS 18.0 / watchOS 11.0 / visionOS 2.0).
  - Use iterative DFS / iterative teardown on DOM and snapshot trees (`FyreNode`, `FyreNodeSnapshot`, `FyreSubtreeNode`) to prevent stack overflow on deeply nested documents.
- **SwiftUI Type Collisions**:
  - `FyreSwiftUI` defines internal view structs sharing SwiftUI names (`Text`, `Button`, `Toggle`, `Group`, `List`, `VStack`, etc.).
  - Always qualify the underlying framework type with `SwiftUI.` (e.g., `SwiftUI.Group`, `SwiftUI.Toggle`, `SwiftUI.Text`) inside view implementations.

## VML Markup Rules

### Tag Names (Exact Case-Sensitive PascalCase)
- VML tags match exact SwiftUI type names in **PascalCase**: `<VStack>`, `<HStack>`, `<Text>`, `<Button>`, `<Toggle>`, `<NavigationStack>`, `<ScrollView>`, etc.
- Lowercase tags (e.g., `<vstack>`) are **not** registered; `FyreElementRegistry` emits a non-blocking `FYRE-TAG-002` ("Did you mean `<VStack>`?") diagnostic and degrades gracefully to rendering child nodes.

### Modifiers (`style="..."`)
- SwiftUI modifiers are written in the `style` attribute using SwiftUI dot-chain syntax and parsed at runtime by the zero-dependency `ModifierSyntaxParser` + LRU-cached `ModifierParser`.
- Do **not** invent ad-hoc XML attributes for view modifiers.

```xml
<!-- Correct -->
<Text style="font(.largeTitle).bold().foregroundStyle(.secondary)">
    Hello World
</Text>

<!-- Incorrect -->
<Text font="largeTitle" bold="true" foregroundStyle="secondary">
    Hello World
</Text>
```

### Named Templates (`template="..."`)
- Use the `template` attribute for named view slots: `<Text template="label">Label</Text>`, `<Text template="header">Section Title</Text>`, `<ScrollView template="destination">...</ScrollView>`, `<VStack template="phase.empty">...</VStack>`.
- Access slotted children in SwiftUI view implementations via `node.children(in: "label")` or `node.childrenViews(in: "label")`.

## Form Controls & Bidirectional State (`FyreControlState`)

Form controls (`Toggle`, `Slider`, `Stepper`, `TextField`, `SecureField`, `TextEditor`, `Picker`, `DatePicker`, `MultiDatePicker`, `ColorPicker`) treat `FyreNode` (`node.controlState` + `node.attributes`) as the authoritative host-synced model and send edits back through `FyreTabSession.editControl(_:state:)`:

```swift
struct Toggle: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    @MainActor
    static func resolveIsOn(for node: FyreNode) -> Bool {
        if case let .checked(value) = node.controlState {
            return value
        }
        if node.attributeValue(for: "isOn") != nil {
            return node.boolAttribute("isOn")
        }
        return node.boolAttribute("checked")
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { Self.resolveIsOn(for: node) },
            set: { newValue in
                guard !isDisabled, newValue != Self.resolveIsOn(for: node) else { return }
                activeSession?.editControl(node.id, state: .checked(newValue))
            }
        )
    }

    var body: some View {
        SwiftUI.Toggle(isOn: isOn) {
            node.childrenViews()
        }
        .disabled(isDisabled)
    }
}
```

Always check `session ?? fyreContext.session` (and `node ?? fyreContext.node` in modifiers) so controls and modifiers stay connected across SwiftUI presentation boundaries (sheets, menus, alerts, popovers, toolbars).

## Hand-Maintained Modifiers & `ModifierSyntaxParser`

`FyreSwiftUI` ships **434 hand-maintained modifiers** parsed by a zero-dependency lexer/parser (`ModifierSyntax.swift` + `ModifierSyntaxParser.swift`). There is no `SwiftSyntax` dependency and no code-generation step.

### Modifier Protocols

```swift
// Generic SwiftUI View modifier
public protocol RuntimeViewModifier: ViewModifier {
    static var baseName: String { get }
    init(syntax: ModifierCall) throws
}

// Text-specific modifier (bold, italic, font, foregroundStyle, etc.)
@MainActor
public protocol RuntimeTextModifier {
    static var baseName: String { get }
    init(syntax: ModifierCall) throws
    func textBody(content: SwiftUI.Text) -> SwiftUI.Text
}

// Image-specific modifier (resizable)
@MainActor
public protocol RuntimeImageModifier {
    static var baseName: String { get }
    init(syntax: ModifierCall) throws
    func imageBody(content: SwiftUI.Image) -> SwiftUI.Image
}

// Shape-specific modifier (fill, stroke, strokeBorder, trim, boolean ops, etc.)
@MainActor
public protocol RuntimeShapeModifier {
    static var baseName: String { get }
    init(syntax: ModifierCall) throws
    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult
}
```

### Adding a New Modifier

1. Create `Sources/FyreSwiftUI/Modifiers/<Name>Modifier.swift` conforming to `RuntimeViewModifier` (and `RuntimeTextModifier` / `RuntimeImageModifier` / `RuntimeShapeModifier` where applicable).
2. Validate arguments strictly using `syntax.validateArguments(allowedLabels:maxUnlabeled:modifier:)`, `syntax.unlabeledArgument(at:)`, and `syntax.argument(named:)`. Guard numeric parameters against `NaN` / `±.infinity` before forwarding to SwiftUI or CoreGraphics.
3. Add any needed `SyntaxConvertible` (`init?(syntax: ModifierExpr)`) converters under `Sources/FyreSwiftUI/Modifiers/SyntaxConvertible/`.
4. Register the modifier in `Sources/FyreSwiftUI/Modifiers/ModifierRegistration.swift` (`registerViewModifier`, `registerTextModifier`, `registerImageModifier`, or `registerShapeModifier`) with accurate `#if os(...)` and `#available(...)` guards for all 5 Apple platforms.

### Context-Specific Modifiers

Elements registered with `contextSpecificModifiers: true` (`Text`, `Image`, `AsyncImage`, and the 6 `Shape` primitives `Rectangle`, `RoundedRectangle`, `Circle`, `Capsule`, `Ellipse`, `UnevenRoundedRectangle`) handle their own `style` chain so context-specific modifiers run before generic `ViewModifier`s:

```xml
<!-- Text modifiers first, then generic View modifiers -->
<Text style="font(.title).bold().padding(10).background(.blue)">
    Hello World
</Text>

<!-- Image resizable() followed by View frame() -->
<Image systemName="star.fill" style="resizable().frame(width: 50, height: 50)" />

<!-- Shape trim() -> stroke() followed by View rotationEffect() and frame() -->
<Circle style="trim(from: 0, to: 0.72).stroke(.blue, lineWidth: 10).rotationEffect(.degrees(-90)).frame(width: 110, height: 110)" />
```

## Modifier Bindings (`NodeBinding`)

Modifiers accepting SwiftUI `Binding<T>` parameters (such as `alert(isPresented:)`, `sheet(isPresented:)`, `confirmationDialog(isPresented:)`, `popover(isPresented:)`) use `NodeBinding<Value>` parsed from `$identifier` syntax:

```xml
<VStack style='alert("Delete Item?", isPresented: $showDeleteAlert, actions: alertActions)'>
    <Button template="alertActions" role="destructive">
        <Text>Delete</Text>
    </Button>
    <Button id="btn-trigger">
        <Text>Show Alert</Text>
    </Button>
</VStack>
```

- `$showDeleteAlert` parses into `NodeBinding<Bool>(attributeName: "showDeleteAlert")` with `eventName == "showDeleteAlertChanged"`.
- At runtime, resolve via `isPresented.binding(node: node, session: session)` which reads from `node.attributes` and calls `session.updateBinding(...)` on writes.

## Event-Dispatching Modifiers

Modifiers taking SwiftUI closures (`onTapGesture(perform:)`, `onLongPressGesture(perform:)`, `onAppear(perform:)`, `onDisappear(perform:)`, `onSubmit(action:)`, `refreshable(action:)`, `task(action:)`, etc.) accept an event identifier parsed via `$0.expression.identifierName` and dispatch through `session.dispatchCustomEvent(node.id, name: eventName, detail: ...)`:

```xml
<VStack style="onTapGesture(count: 2, perform: doubleTapped)">
    <Text>Double-tap me</Text>
</VStack>
<List style="refreshable(action: reload)">
    ...
</List>
```

Skip dispatching lifecycle/event callbacks whenever `@Environment(\.fyreIsFrozenSnapshot)` is `true` so frozen swipe-back navigation snapshots never emit duplicate events against the live tab.

## Diagnostics & Fault Isolation (`FyreDiagnostics`)

`FyreSwiftUI` degrades gracefully on malformed VML rather than crashing the host app, emitting structured diagnostics (`FyreDiagnostics.emit(...)`) with stable error codes:
- `FYRE-TAG-001` / `FYRE-TAG-002`: Unregistered tag / casing mismatch suggestion.
- `FYRE-MOD-001`..`004`: Unknown modifier, invalid argument, context ordering violation, or syntax/budget error.
- `FYRE-ATTR-001`: Invalid or non-finite control attribute (sanitized to safe bounds).
- `FYRE-VIEW-001`: Throwing view builder isolated with children fallback.
- `FYRE-EVT-001` / `FYRE-EVT-002`: Event payload serialization or stale node activation.
- `FYRE-NAV-003`: Navigation route failure surfaced via a non-blocking banner with Retry/Dismiss.
