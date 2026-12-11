# fyre-react-dom

Custom case-preserving React reconciler (React 18 `react-reconciler` 0.29 + React 19 `react-reconciler` 0.31+ compatible), automatic JSX runtime, and strict XML serializer for **Fyre / Crane** targeting SwiftUI View Markup Language (`text/swiftui+vml`).

## Why `fyre-react-dom`?

Standard `react-dom` assumes an HTML DOM and breaks SwiftUI VML:

- **Exact PascalCase tag preservation (`VML_NS`):** Creates elements via `document.createElementNS(VML_NS, tagName)` (falling back to `createElement` for minimal hosts) so XML/Crane DOM preserves `<VStack>`, `<TextField>`, `<FontFace>`, `<GlassEffectContainer>`, `<TabSection>`, and `<RealityView>` verbatim.
- **String & array `style="..."` modifier chains:** Accepts `style="font(.headline).padding(8)"`, arrays (`style={['padding(8)', active && 'bold()']}`), and the ergonomic `modifiers(...)` helper — rejecting accidental CSS objects with a descriptive `TypeError`.
- **CamelCase & boolean VML attributes:** Preserves `systemName`, `navigationTitle`, `cornerRadius`, `dateStyle`, `fontStyle`, `scrollDisabled`, and `template="label"` verbatim; removes presence booleans (`disabled={false}`) while keeping explicit-false VML booleans (`isOn={false}`, `showsIndicators={false}`).
- **Direct DOM events, controlled inputs & zero-leak teardown:** Bridges `onClick`, `onPress`, `onChange`, `onInput`, `onSubmit`, `onFocus`, `onBlur`, `onRefresh`, `onLoad`, `onError`, capture events, and custom camelCase `NodeBinding` events (`onShowSheetChanged` -> `showSheetChanged`) with iterative subtree cleanup on unmount.
- **Strict XML 1.0 SSR Serializer:** `renderToVML(element)` and `serializeDOMToVML(node)` produce strict XML-escaped `text/swiftui+vml` markup with tag/attribute injection guards.

## Usage

### React 18 / 19 (`createRoot`)

```tsx
import { useState } from 'react';
import { createRoot, modifiers } from 'fyre-react-dom';
import {
  VStack,
  Text,
  Button,
  TextField,
  FontFace,
  GlassEffectContainer,
} from 'fyre-react-dom/elements';

function App() {
  const [name, setName] = useState('World');
  const [highlighted, setHighlighted] = useState(false);

  return (
    <VStack spacing={12} style="padding(16)">
      <FontFace
        family="StarterDisplay"
        src="https://fonts.example.com/Inter-Bold.ttf"
        weight="bold"
      />
      <GlassEffectContainer spacing={8}>
        <Text style={modifiers('font(.title)', highlighted && 'bold()')}>
          Hello {name}
        </Text>
        <TextField
          value={name}
          style="textFieldStyle(.roundedBorder)"
          onInput={(e) => setName(e.target.value)}
        />
        <Button
          style="buttonStyle(.borderedProminent)"
          onPress={() => setHighlighted((v) => !v)}
        >
          <Text template="label">Toggle Highlight</Text>
        </Button>
      </GlassEffectContainer>
    </VStack>
  );
}

createRoot(document.getElementById('root')).render(<App />);
```

### Subpath Exports

| Subpath | Contents |
| --- | --- |
| `fyre-react-dom` | Full unified API (`createRoot`, `createPortal`, `flushSync`, `createFyreHostConfig`, `modifiers`, `renderToVML`, `vml`, `Elements`, and all SwiftUI VML tag exports). |
| `fyre-react-dom/client` | `createRoot`, `createPortal`, `flushSync` backed by `react-reconciler`. |
| `fyre-react-dom/elements` | All PascalCase SwiftUI VML tag constants (`VStack`, `FontFace`, `GlassEffectContainer`, `TabSection`, `RealityView`, ...), `VML_TAGS`, and `vmlTag`. |
| `fyre-react-dom/host-config` | `fyreReconciler`, `fyreHostConfig`, `createFyreHostConfig`, `createReactReconciler`, `VML_NS`, `modifiers`, `parseEventProp`, `normalizeStyleValue`. |
| `fyre-react-dom/jsx-runtime` | Automatic JSX transform (`jsx`, `jsxs`, `jsxDEV`, `Fragment`, `vml`). |
| `fyre-react-dom/serializer` | Zero-dependency strict VML serializer (`renderToVML`, `serializeDOMToVML`, `escapeXMLText`, `escapeXMLAttribute`, `assertValidXMLName`). |
| `fyre-react-dom/standalone` | Zero-dependency lightweight VML reconciler (`createStandaloneRoot`, `flushStandaloneSync`, hooks) for embedded/test runtimes without `react`. |

## Test & Typecheck

```bash
cd js/fyre-react-dom
npm test
npm run typecheck
```
