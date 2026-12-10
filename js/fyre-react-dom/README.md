# fyre-react-dom

Lightweight `react-reconciler` host renderer for **Fyre / Crane** targeting strict case-sensitive SwiftUI VML DOM trees (`<VStack>`, `<TextField>`, `style="font(.title).bold()"`).

## Usage

```jsx
import { createRoot } from 'fyre-react-dom/client';
import { VStack, Text, Button, TextField } from 'fyre-react-dom/elements';

function App() {
  const [name, setName] = useState('World');
  return (
    <VStack spacing="12" style="padding(16)">
      <Text style="font(.title).bold()">Hello {name}</Text>
      <TextField
        value={name}
        style="textFieldStyle(.roundedBorder)"
        onInput={(e) => setName(e.target.value)}
      />
      <Button
        style="buttonStyle(.borderedProminent)"
        onClick={() => setName('Fyre')}
      >
        Reset
      </Button>
    </VStack>
  );
}

createRoot(document.getElementById('root')).render(<App />);
```

## Key differences from `react-dom`

- **Exact tag and attribute casing:** `document.createElement("VStack")` and `setAttribute("isOn", "false")` are preserved verbatim without HTML lowercasing.
- **String & array `style` props:** `style="font(.headline).padding(8)"` (or `style={['padding(8)', active && 'bold()']}`) writes directly to the `style` attribute without React's CSS-object error.
- **Standard DOM + custom camelCase events:** `onClick` -> `click`, `onInput` -> `input`, and custom Fyre `NodeBinding` events like `onShowSheetChanged` -> `showSheetChanged`.
- **Real DOM refs & portals:** `ref.current` points to the live Crane DOM element (`getBoundingClientRect()`, `.focus()`, `.value`), and `createPortal` targets arbitrary VML subtrees.

## Test

```bash
npm install
npm test
```
