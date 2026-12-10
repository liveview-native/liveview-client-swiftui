#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=== 1. Release performance, leak & 6-framework conformance tests ==="
swift test -c release --filter PerformanceAndFrameworkConformanceTests

echo ""
echo "=== 2. Privacy & opt-in framework linkage audit (FyrePreviewApp Release) ==="
swift build -c release --product FyrePreviewApp
BIN="$ROOT_DIR/.build/release/FyrePreviewApp"
if otool -L "$BIN" | grep -E "CoreLocation|CoreMotion|UserNotifications"; then
  echo "FAIL: Core FyrePreviewApp linked a forbidden opt-in privacy framework!" >&2
  exit 1
else
  echo "PASS: Zero CoreLocation/CoreMotion/UserNotifications symbols linked into FyrePreviewApp."
fi

echo ""
echo "=== 3. DEBUG-only DX symbol stripping audit ==="
if nm -gU "$BIN" 2>/dev/null | grep -E "FyreDiagnosticsOverlay|FyreNodeHighlightOverlay|devToolsOptions|setHighlightedNode"; then
  echo "FAIL: DEBUG-only DX symbols leaked into Release binary!" >&2
  exit 1
else
  echo "PASS: Zero DEBUG-only DevTools/HUD/Highlight symbols in Release binary."
fi

echo ""
echo "=== 4. fyre-react-dom Node.js reconciler test suite ==="
if command -v node >/dev/null 2>&1 && [[ -d "$ROOT_DIR/js/fyre-react-dom/node_modules" ]]; then
  (cd "$ROOT_DIR/js/fyre-react-dom" && npm test)
else
  echo "SKIP: run 'cd js/fyre-react-dom && npm install' to execute Node tests."
fi
