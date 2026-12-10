#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="$ROOT_DIR/Example/FyreShowcase"
PROJECT_PATH="$PROJECT_DIR/FyreShowcase.xcodeproj"
PROJECT_YML="$PROJECT_DIR/project.yml"
DERIVED_DATA="${FYRE_SHOWCASE_TEST_DERIVED_DATA:-$ROOT_DIR/.build/simulator-tests-derived-data}"
LOG_DIR="${FYRE_SHOWCASE_TEST_LOG_DIR:-$ROOT_DIR/.build/simulator-test-logs}"

usage() {
  cat <<'EOF'
Fyre SwiftUI Multiplatform Test Runner
Runs native macOS Swift Testing plus Xcode simulator unit/hosting tests across
iOS, tvOS, watchOS, and visionOS simulators.

Usage:
  ./scripts/test-simulators.sh all                Run macOS + iOS + tvOS + watchOS + visionOS tests
  ./scripts/test-simulators.sh simulators         Run iOS + tvOS + watchOS + visionOS simulator tests
  ./scripts/test-simulators.sh macos              Run SwiftPM `swift test` + macOS `FyreShowcaseTests`
  ./scripts/test-simulators.sh ios [device]       Run `FyreShowcaseTests` on an iOS 18+ Simulator
  ./scripts/test-simulators.sh tvos [device]      Run `FyreShowcaseTests` on a tvOS 18+ Simulator
  ./scripts/test-simulators.sh watchos [device]   Run `FyreShowcaseWatchTests` on a watchOS 11+ Simulator
  ./scripts/test-simulators.sh visionos [device]  Run `FyreShowcaseTests` on a visionOS 2+ Simulator

Device selectors accept a Simulator UDID, device name substring, or "Name@OS"
(e.g. "iPhone 18 Pro", "iPad Pro 13-inch", "Apple Watch Ultra 4@27.0").

Environment variables:
  FYRE_SHOWCASE_TEST_DERIVED_DATA  Override DerivedData path
  FYRE_SHOWCASE_TEST_LOG_DIR       Override per-platform log output directory
EOF
}

ensure_project() {
  local pbxproj="$PROJECT_PATH/project.pbxproj"
  if [[ ! -f "$pbxproj" ]]; then
    if command -v xcodegen >/dev/null 2>&1; then
      echo "Generating FyreShowcase.xcodeproj with xcodegen..."
      (cd "$PROJECT_DIR" && xcodegen generate)
      return
    else
      echo "error: $PROJECT_PATH not found and xcodegen is not installed." >&2
      exit 1
    fi
  fi

  local regen_reason=""
  if [[ -f "$PROJECT_YML" && "$PROJECT_YML" -nt "$pbxproj" ]]; then
    regen_reason="project.yml updated"
  else
    local newer_input=""
    newer_input="$(find "$PROJECT_DIR" -path "$PROJECT_PATH" -prune -o \( -not -path "$PROJECT_DIR" \) -newer "$pbxproj" -print -quit 2>/dev/null || true)"
    if [[ -n "$newer_input" ]]; then
      regen_reason="Example inputs updated ($(basename "$newer_input"))"
    fi
  fi

  if [[ -n "$regen_reason" ]]; then
    if command -v xcodegen >/dev/null 2>&1; then
      echo "Regenerating FyreShowcase.xcodeproj ($regen_reason)..."
      (cd "$PROJECT_DIR" && xcodegen generate)
    else
      echo "warning: $regen_reason, but xcodegen is not installed; using existing project." >&2
    fi
  fi
}

# Prints "UDID|NAME|OS_NAME|OS_VERSION" for the newest compatible simulator.
resolve_simulator() {
  local platform_key="$1"
  local selector="${2:-}"

  python3 - "$platform_key" "$selector" <<'PY'
import json, re, subprocess, sys

platform_key = sys.argv[1].lower()
selector = sys.argv[2].strip()

platform_map = {
    "ios": ("iOS", (18, 0), "iPhone"),
    "tvos": ("tvOS", (18, 0), "Apple TV"),
    "watchos": ("watchOS", (11, 0), "Apple Watch"),
    "visionos": ("visionOS", (2, 0), "Apple Vision"),
}

if platform_key not in platform_map:
    sys.stderr.write(f"error: unknown simulator platform '{platform_key}'\n")
    sys.exit(1)

expected_os, min_ver, default_prefix = platform_map[platform_key]
raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

def parse_ver(v):
    return tuple(int(p) for p in re.findall(r"\d+", v))

def meets_min(v):
    padded = v + (0,) * max(0, len(min_ver) - len(v))
    return padded[:len(min_ver)] >= min_ver

selector_name = selector
selector_ver = None
if "@" in selector:
    selector_name, selector_ver = selector.split("@", 1)
    selector_name = selector_name.strip()
    selector_ver = selector_ver.strip()

candidates = []
for runtime, devices in data.get("devices", {}).items():
    m = re.search(r"SimRuntime\.([A-Za-z]+)-([\d-]+)$", runtime)
    if not m:
        continue
    os_name = m.group(1)
    if os_name == "xrOS":
        os_name = "visionOS"
    os_ver_str = m.group(2).replace("-", ".")
    os_ver = parse_ver(os_ver_str)
    if os_name != expected_os or not meets_min(os_ver):
        continue
    for d in devices:
        if not d.get("isAvailable", True):
            continue
        udid = d["udid"]
        name = d["name"]
        booted = d.get("state") == "Booted"
        if selector:
            if selector_ver and os_ver_str != selector_ver:
                continue
            if selector_name.lower() != udid.lower() and selector_name.lower() not in name.lower():
                continue
        else:
            if not name.startswith(default_prefix):
                continue
        # Prefer already-booted compatible simulator, then highest OS version, then flagship name
        priority = (
            1 if booted else 0,
            os_ver,
            1 if ("Pro" in name or "Ultra" in name or "4K" in name) else 0,
            name,
        )
        candidates.append((priority, udid, name, os_name, os_ver_str))

if not candidates:
    min_str = ".".join(str(x) for x in min_ver)
    sys.stderr.write(
        f"error: no available {expected_os} {min_str}+ simulator matched selector '{selector or default_prefix}'\n"
    )
    sys.exit(1)

candidates.sort(key=lambda item: item[0], reverse=True)
_, udid, name, os_name, os_ver_str = candidates[0]
print(f"{udid}|{name}|{os_name}|{os_ver_str}")
PY
}

print_failure_summary() {
  local log_file="$1"
  python3 - "$log_file" <<'PY' >&2
from collections import deque
import re, sys

path = sys.argv[1]
pattern = re.compile(r"error:|fatal error:|✘|recorded an issue|TEST FAILED|Testing failed")
matched = deque(maxlen=40)
tail = deque(maxlen=40)

with open(path, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        tail.append(line)
        if pattern.search(line):
            matched.append(line)

sys.stdout.writelines(matched if matched else tail)
PY
}

RESULTS=()

run_macos_tests() {
  mkdir -p "$LOG_DIR"
  echo "=== [macOS] Running SwiftPM test suite (swift test) ==="
  local spm_log="$LOG_DIR/macos-swiftpm.log"
  if (cd "$ROOT_DIR" && swift test) >"$spm_log" 2>&1; then
    local summary
    summary="$(grep -E "Test run with" "$spm_log" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
    echo "PASS [macOS SwiftPM]: $summary"
    RESULTS+=("PASS | macOS SwiftPM | $summary")
  else
    echo "FAIL [macOS SwiftPM] (log: $spm_log)" >&2
    print_failure_summary "$spm_log"
    RESULTS+=("FAIL | macOS SwiftPM | see $spm_log")
    return 1
  fi

  ensure_project
  echo "=== [macOS] Running Xcode FyreShowcaseTests ==="
  local xc_log="$LOG_DIR/macos-showcase.log"
  if xcodebuild -project "$PROJECT_PATH" \
      -scheme FyreShowcase \
      -configuration Debug \
      -destination "platform=macOS" \
      -derivedDataPath "$DERIVED_DATA" \
      -test-timeouts-enabled YES \
      -default-test-execution-time-allowance 120 \
      ONLY_ACTIVE_ARCH=YES \
      CODE_SIGNING_ALLOWED=NO \
      test >"$xc_log" 2>&1; then
    local summary
    summary="$(grep -E "Test run with" "$xc_log" | tail -n 1 || echo "TEST SUCCEEDED")"
    echo "PASS [macOS FyreShowcaseTests]: $summary"
    RESULTS+=("PASS | macOS FyreShowcaseTests | $summary")
  else
    echo "FAIL [macOS FyreShowcaseTests] (log: $xc_log)" >&2
    print_failure_summary "$xc_log"
    RESULTS+=("FAIL | macOS FyreShowcaseTests | see $xc_log")
    return 1
  fi
}

run_simulator_tests() {
  local platform_key="$1"
  local selector="${2:-}"

  ensure_project
  mkdir -p "$LOG_DIR"

  local resolved
  resolved="$(resolve_simulator "$platform_key" "$selector")" || return 1
  local udid name os_name os_ver
  IFS='|' read -r udid name os_name os_ver <<< "$resolved"

  local scheme="FyreShowcase"
  if [[ "$platform_key" == "watchos" ]]; then
    scheme="FyreShowcaseWatch"
  fi

  local log_file="$LOG_DIR/${platform_key}-simulator.log"
  echo "=== [$os_name] Running $scheme tests on $name ($os_name $os_ver, $udid) ==="
  if xcodebuild -project "$PROJECT_PATH" \
      -scheme "$scheme" \
      -configuration Debug \
      -destination "platform=${os_name} Simulator,id=${udid}" \
      -derivedDataPath "$DERIVED_DATA" \
      -test-timeouts-enabled YES \
      -default-test-execution-time-allowance 120 \
      ONLY_ACTIVE_ARCH=YES \
      CODE_SIGNING_ALLOWED=NO \
      test >"$log_file" 2>&1; then
    local summary
    summary="$(grep -E "Test run with" "$log_file" | tail -n 1 || echo "TEST SUCCEEDED")"
    local warnings
    warnings="$(grep -E ": warning:" "$log_file" | grep -v "appintentsmetadataprocessor" | wc -l | tr -d ' ')"
    echo "PASS [$os_name Simulator — $name]: $summary (warnings: $warnings)"
    RESULTS+=("PASS | $os_name ($name $os_ver) | $summary | warnings: $warnings")
  else
    echo "FAIL [$os_name Simulator — $name] (log: $log_file)" >&2
    print_failure_summary "$log_file"
    RESULTS+=("FAIL | $os_name ($name $os_ver) | see $log_file")
    return 1
  fi
}

cmd="${1:-all}"
selector="${2:-}"

status=0
case "$cmd" in
  -h|--help|help)
    usage
    exit 0
    ;;
  all)
    run_macos_tests || status=1
    run_simulator_tests ios || status=1
    run_simulator_tests tvos || status=1
    run_simulator_tests watchos || status=1
    run_simulator_tests visionos || status=1
    ;;
  simulators)
    run_simulator_tests ios || status=1
    run_simulator_tests tvos || status=1
    run_simulator_tests watchos || status=1
    run_simulator_tests visionos || status=1
    ;;
  macos)
    run_macos_tests || status=1
    ;;
  ios|tvos|watchos|visionos)
    run_simulator_tests "$cmd" "$selector" || status=1
    ;;
  *)
    echo "error: unknown target '$cmd'" >&2
    usage >&2
    exit 1
    ;;
esac

echo ""
echo "================ Multiplatform Test Summary ================"
for row in "${RESULTS[@]}"; do
  echo "  $row"
done
echo "============================================================"
exit "$status"
