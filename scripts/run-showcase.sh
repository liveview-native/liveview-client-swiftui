#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="$ROOT_DIR/Example/FyreShowcase"
PROJECT_PATH="$PROJECT_DIR/FyreShowcase.xcodeproj"
PROJECT_YML="$PROJECT_DIR/project.yml"
SCHEME_MAIN="FyreShowcase"
SCHEME_WATCH="FyreShowcaseWatch"
BUNDLE_ID_MAIN="dev.fyre.showcase"
BUNDLE_ID_WATCH="dev.fyre.showcase.watch"
DERIVED_DATA="${FYRE_SHOWCASE_DERIVED_DATA:-$ROOT_DIR/.build/showcase-derived-data}"

usage() {
  cat <<'EOF'
Fyre SwiftUI Showcase Multi-Device Launcher
Supports iPhone, iPad, Mac, Apple Vision Pro, Apple Watch, and Apple TV.
Minimum Simulator OS versions: iOS 18.0+, tvOS 18.0+, watchOS 11.0+, visionOS 2.0+.

Usage:
  ./scripts/run-showcase.sh list                       List available Simulators across iOS, visionOS, watchOS & tvOS
  ./scripts/run-showcase.sh macos                      Build and open the native macOS .app bundle
  ./scripts/run-showcase.sh iphone [device]            Build & launch on an iPhone Simulator
  ./scripts/run-showcase.sh ipad [device]              Build & launch on an iPad Simulator
  ./scripts/run-showcase.sh vision [device]            Build & launch on Apple Vision Pro Simulator
  ./scripts/run-showcase.sh watch [device]             Build & launch on an Apple Watch Simulator
  ./scripts/run-showcase.sh tv [device]                Build & launch on an Apple TV Simulator
  ./scripts/run-showcase.sh multi [device1 device2..]  Build needed SDKs once & launch side-by-side on multiple devices
                                                       (default: newest iPhone + newest iPad)
  ./scripts/run-showcase.sh all                        Launch iPhone + iPad + Apple Watch + Apple Vision Pro + Apple TV
  ./scripts/run-showcase.sh xcode                      Open Example/FyreShowcase/FyreShowcase.xcodeproj in Xcode

Device selectors accept:
  - Exact Simulator UDID (e.g. 066A9919-B673-4A3D-8517-E2664F7C8890)
  - Device name substring (e.g. "iPhone 18 Pro", "iPad mini", "Apple Watch Ultra 4", "Apple Vision Pro", "Apple TV 4K")
  - Name + OS hint (e.g. "iPhone 16 Pro@18.6", "Apple Watch Series 12@27.0")

Environment variables:
  FYRE_SHOWCASE_NO_BUILD=1   Skip xcodebuild and reuse existing .app builds
  FYRE_SHOWCASE_DERIVED_DATA Override DerivedData directory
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
      regen_reason="Example sources or resources updated ($(basename "$newer_input"))"
    fi
  fi

  if [[ -n "$regen_reason" ]]; then
    if command -v xcodegen >/dev/null 2>&1; then
      echo "Regenerating FyreShowcase.xcodeproj ($regen_reason)..."
      (cd "$PROJECT_DIR" && xcodegen generate)
    else
      echo "warning: FyreShowcase inputs are newer than $pbxproj ($regen_reason), but xcodegen is not installed; using existing project." >&2
    fi
  fi
}

print_build_errors() {
  local log_file="$1"
  python3 - "$log_file" <<'PY' >&2
from collections import deque
import re, sys

path = sys.argv[1]
pattern = re.compile(r"error:|fatal error:")
matched = deque(maxlen=30)
tail = deque(maxlen=30)

try:
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            tail.append(line)
            if pattern.search(line):
                matched.append(line)
except OSError as exc:
    sys.stderr.write(f"error: unable to read build log {path}: {exc}\n")
    sys.exit(0)

sys.stdout.writelines(matched if matched else tail)
PY
}

list_simulators() {
  python3 - <<'PY'
import json, subprocess

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

platform_order = {"iOS": 0, "visionOS": 1, "watchOS": 2, "tvOS": 3}
min_versions = {
    "iOS": (18, 0),
    "visionOS": (2, 0),
    "watchOS": (11, 0),
    "tvOS": (18, 0),
}

def meets_min_version(ver_tuple, min_ver):
    padded = ver_tuple + (0,) * max(0, len(min_ver) - len(ver_tuple))
    return padded[:len(min_ver)] >= min_ver

grouped = []
for rt, devices in data.get("devices", {}).items():
    avail = [d for d in devices if d.get("isAvailable", True)]
    if not avail:
        continue
    if "SimRuntime.iOS-" in rt:
        plat = "iOS"
        version = rt.split("SimRuntime.iOS-")[-1].replace("-", ".")
    elif "SimRuntime.xrOS-" in rt:
        plat = "visionOS"
        version = rt.split("SimRuntime.xrOS-")[-1].replace("-", ".")
    elif "SimRuntime.watchOS-" in rt:
        plat = "watchOS"
        version = rt.split("SimRuntime.watchOS-")[-1].replace("-", ".")
    elif "SimRuntime.tvOS-" in rt:
        plat = "tvOS"
        version = rt.split("SimRuntime.tvOS-")[-1].replace("-", ".")
    else:
        continue

    ver_tuple = tuple(int(p) for p in version.split(".") if p.isdigit())
    supported = meets_min_version(ver_tuple, min_versions[plat])
    grouped.append((platform_order[plat], tuple(-x for x in ver_tuple), plat, version, supported, avail))

grouped.sort()
for _, _, plat, version, supported, devices in grouped:
    min_ver = ".".join(str(x) for x in min_versions[plat])
    suffix = "" if supported else f" [unsupported: requires {plat} {min_ver}+]"
    print(f"=== {plat} {version}{suffix} ===")
    for d in devices:
        state = f" [{d['state']}]" if d.get("state") == "Booted" else ""
        print(f"  {d['name']:<34} {d['udid']}{state}")
    print()
PY
}

# Outputs: platform\tudid\tname\tversion
# platform is one of: ios | visionos | watchos | tvos
resolve_simulator() {
  local query="$1"
  local kind="$2" # iphone | ipad | vision | watch | tv | any
  python3 - "$query" "$kind" <<'PY'
import json, subprocess, sys

query = sys.argv[1].strip()
kind = sys.argv[2].strip()

os_filter = None
name_filter = query
if "@" in query:
    name_filter, os_filter = query.rsplit("@", 1)
    name_filter = name_filter.strip()
    os_filter = os_filter.strip()

min_versions = {
    "ios": (18, 0),
    "tvos": (18, 0),
    "watchos": (11, 0),
    "visionos": (2, 0),
}
platform_labels = {
    "ios": "iOS",
    "tvos": "tvOS",
    "watchos": "watchOS",
    "visionos": "visionOS",
}

def meets_min_version(ver_tuple, min_ver):
    if not ver_tuple:
        return False
    padded = ver_tuple + (0,) * max(0, len(min_ver) - len(ver_tuple))
    return padded[:len(min_ver)] >= min_ver

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

candidates = []
incompatible_matches = []
for rt, devices in data.get("devices", {}).items():
    if "SimRuntime.iOS-" in rt:
        plat = "ios"
        version = rt.split("SimRuntime.iOS-")[-1].replace("-", ".")
    elif "SimRuntime.xrOS-" in rt:
        plat = "visionos"
        version = rt.split("SimRuntime.xrOS-")[-1].replace("-", ".")
    elif "SimRuntime.watchOS-" in rt:
        plat = "watchos"
        version = rt.split("SimRuntime.watchOS-")[-1].replace("-", ".")
    elif "SimRuntime.tvOS-" in rt:
        plat = "tvos"
        version = rt.split("SimRuntime.tvOS-")[-1].replace("-", ".")
    else:
        continue

    ver_tuple = tuple(int(p) for p in version.split(".") if p.isdigit())
    if os_filter and not (version == os_filter or version.startswith(os_filter + ".")):
        continue

    is_supported_runtime = meets_min_version(ver_tuple, min_versions[plat])

    for d in devices:
        if not d.get("isAvailable", True):
            continue
        name = d["name"]
        udid = d["udid"]
        if kind == "iphone" and not (plat == "ios" and name.startswith("iPhone")):
            continue
        if kind == "ipad" and not (plat == "ios" and name.startswith("iPad")):
            continue
        if kind == "vision" and plat != "visionos":
            continue
        if kind == "watch" and plat != "watchos":
            continue
        if kind == "tv" and plat != "tvos":
            continue

        is_booted = 1 if d.get("state") == "Booted" else 0
        entry = None
        if name_filter:
            if udid.lower() == name_filter.lower():
                entry = (100, is_booted, ver_tuple, plat, udid, name, version)
            elif name.lower() == name_filter.lower():
                entry = (90, is_booted, ver_tuple, plat, udid, name, version)
            elif name_filter.lower() in name.lower():
                entry = (70, is_booted, ver_tuple, plat, udid, name, version)
        else:
            rank = 0
            if plat == "ios":
                rank = 2 if ("Pro" in name and "Max" not in name) else (1 if "Pro" in name else 0)
            elif plat == "watchos":
                rank = 2 if "Ultra" in name else (1 if "46mm" in name else 0)
            elif plat == "tvos":
                rank = 2 if ("4K" in name and "1080p" not in name) else 1
            elif plat == "visionos":
                rank = 2 if "2732" not in name else 1
            entry = (rank, is_booted, ver_tuple, plat, udid, name, version)

        if entry is None:
            continue

        if is_supported_runtime:
            candidates.append(entry)
        else:
            incompatible_matches.append(entry)

if not candidates:
    if incompatible_matches:
        incompatible_matches.sort(key=lambda item: (item[0], item[2], item[1]), reverse=True)
        _, _, _, plat, udid, name, version = incompatible_matches[0]
        min_ver = ".".join(str(x) for x in min_versions[plat])
        label = platform_labels[plat]
        sys.stderr.write(
            f"error: Matched Simulator '{name}' ({label} {version}) [{udid}] is below the minimum deployment target ({label} {min_ver}+). "
            "Run './scripts/run-showcase.sh list' to inspect supported devices.\n"
        )
    else:
        sys.stderr.write(
            f"error: No supported available Simulator matched '{query or kind}' "
            "(minimums: iOS 18.0+, tvOS 18.0+, watchOS 11.0+, visionOS 2.0+). "
            "Run './scripts/run-showcase.sh list' to inspect devices.\n"
        )
    sys.exit(1)

if name_filter:
    # Explicit selector: best name match -> newest compatible OS -> already booted
    candidates.sort(key=lambda item: (item[0], item[2], item[1]), reverse=True)
else:
    # Default selector: already booted compatible simulator first -> flagship rank -> newest OS
    candidates.sort(key=lambda item: (item[1], item[0], item[2]), reverse=True)
_, _, _, plat, udid, name, version = candidates[0]
print(f"{plat}\t{udid}\t{name}\t{version}")
PY
}

app_path_for_platform() {
  case "$1" in
    ios)      echo "$DERIVED_DATA/Build/Products/Debug-iphonesimulator/FyreShowcase.app" ;;
    visionos) echo "$DERIVED_DATA/Build/Products/Debug-xrsimulator/FyreShowcase.app" ;;
    tvos)     echo "$DERIVED_DATA/Build/Products/Debug-appletvsimulator/FyreShowcase.app" ;;
    watchos)  echo "$DERIVED_DATA/Build/Products/Debug-watchsimulator/FyreShowcaseWatch.app" ;;
    *)        echo "error: unknown platform '$1'" >&2; exit 1 ;;
  esac
}

bundle_id_for_platform() {
  case "$1" in
    watchos) echo "$BUNDLE_ID_WATCH" ;;
    *)       echo "$BUNDLE_ID_MAIN" ;;
  esac
}

build_simulator_platform() {
  local plat="$1"
  local app_path
  app_path="$(app_path_for_platform "$plat")"
  ensure_project

  if [[ "${FYRE_SHOWCASE_NO_BUILD:-0}" == "1" && -d "$app_path" ]]; then
    echo "Reusing existing $plat Simulator build."
    return
  fi

  local scheme="$SCHEME_MAIN"
  local dest=""
  local host_arch
  host_arch="$(uname -m)"
  case "$plat" in
    ios)      dest="generic/platform=iOS Simulator" ;;
    visionos) dest="generic/platform=visionOS Simulator" ;;
    tvos)     dest="generic/platform=tvOS Simulator" ;;
    watchos)  scheme="$SCHEME_WATCH"; dest="generic/platform=watchOS Simulator" ;;
    *)        echo "error: unknown simulator platform '$plat'" >&2; exit 1 ;;
  esac

  mkdir -p "$DERIVED_DATA"
  local log_file="$DERIVED_DATA/build-$plat.log"
  echo "Building $scheme for $plat Simulator ($host_arch)..."
  if ! xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$scheme" \
    -configuration Debug \
    -destination "$dest" \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS="$host_arch" \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO \
    build >"$log_file" 2>&1; then
    echo "error: Build failed for $plat Simulator. Last errors (full log: $log_file):" >&2
    print_build_errors "$log_file"
    exit 1
  fi
  echo "Build succeeded ($plat)."
}

build_macos() {
  ensure_project
  if [[ "${FYRE_SHOWCASE_NO_BUILD:-0}" == "1" && -d "$DERIVED_DATA/Build/Products/Debug/FyreShowcase.app" ]]; then
    echo "Reusing existing macOS build."
    return
  fi

  local host_arch
  host_arch="$(uname -m)"
  mkdir -p "$DERIVED_DATA"
  local log_file="$DERIVED_DATA/build-macos.log"
  echo "Building $SCHEME_MAIN for macOS ($host_arch)..."
  if ! xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME_MAIN" \
    -configuration Debug \
    -destination "platform=macOS" \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS="$host_arch" \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGN_IDENTITY="-" \
    build >"$log_file" 2>&1; then
    echo "error: Build failed for macOS. Last errors (full log: $log_file):" >&2
    print_build_errors "$log_file"
    exit 1
  fi
  echo "Build succeeded (macOS)."
}

open_simulator_ui() {
  local dev_dir
  dev_dir="$(xcode-select -p 2>/dev/null || echo "/Applications/Xcode.app/Contents/Developer")"
  if [[ -d "$dev_dir/Applications/Simulator.app" ]]; then
    open "$dev_dir/Applications/Simulator.app"
  elif [[ -d "$dev_dir/../Applications/DeviceHub.app" ]]; then
    open "$dev_dir/../Applications/DeviceHub.app"
  else
    open -a Simulator 2>/dev/null || open -a DeviceHub 2>/dev/null || true
  fi
}

launch_on_simulator() {
  local plat="$1"
  local udid="$2"
  local name="$3"
  local version="$4"
  local app_path
  local bundle_id
  app_path="$(app_path_for_platform "$plat")"
  bundle_id="$(bundle_id_for_platform "$plat")"

  if [[ ! -d "$app_path" ]]; then
    echo "error: Built app not found at $app_path" >&2
    exit 1
  fi

  echo "Booting $name ($plat $version) [$udid]..."
  local boot_err=""
  if ! boot_err="$(xcrun simctl boot "$udid" 2>&1)"; then
    if [[ "$boot_err" != *"Unable to boot device in current state: Booted"* ]]; then
      echo "error: Failed to boot simulator $name [$udid]: $boot_err" >&2
      exit 1
    fi
  fi
  xcrun simctl bootstatus "$udid" -b >/dev/null

  echo "Installing $(basename "$app_path") on $name..."
  xcrun simctl terminate "$udid" "$bundle_id" 2>/dev/null || true
  xcrun simctl install "$udid" "$app_path"

  echo "Launching $bundle_id on $name..."
  xcrun simctl launch "$udid" "$bundle_id"
}

launch_targets() {
  if [[ $# -eq 0 ]]; then
    echo "error: No simulator targets provided to launch." >&2
    exit 1
  fi

  local -a unique_targets=()
  local seen_udids="|"
  local target plat udid name version

  for target in "$@"; do
    IFS=$'\t' read -r plat udid name version <<< "$target"
    if [[ -z "$plat" || -z "$udid" ]]; then
      echo "error: Invalid simulator target specification: '$target'" >&2
      exit 1
    fi
    if [[ "$seen_udids" == *"|$udid|"* ]]; then
      echo "Skipping duplicate simulator target: $name [$udid]"
      continue
    fi
    seen_udids="${seen_udids}${udid}|"
    unique_targets+=("$target")
  done

  if [[ ${#unique_targets[@]} -eq 0 ]]; then
    echo "error: No valid simulator targets to launch." >&2
    exit 1
  fi

  local built_ios=0 built_visionos=0 built_watchos=0 built_tvos=0
  for target in "${unique_targets[@]}"; do
    IFS=$'\t' read -r plat _ _ _ <<< "$target"
    case "$plat" in
      ios)      if [[ $built_ios -eq 0 ]]; then build_simulator_platform ios; built_ios=1; fi ;;
      visionos) if [[ $built_visionos -eq 0 ]]; then build_simulator_platform visionos; built_visionos=1; fi ;;
      watchos)  if [[ $built_watchos -eq 0 ]]; then build_simulator_platform watchos; built_watchos=1; fi ;;
      tvos)     if [[ $built_tvos -eq 0 ]]; then build_simulator_platform tvos; built_tvos=1; fi ;;
      *)        echo "error: unknown platform '$plat'" >&2; exit 1 ;;
    esac
  done

  open_simulator_ui

  for target in "${unique_targets[@]}"; do
    IFS=$'\t' read -r plat udid name version <<< "$target"
    launch_on_simulator "$plat" "$udid" "$name" "$version"
  done

  echo ""
  echo "Launched FyreShowcase across ${#unique_targets[@]} simulator device(s)!"
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  list)
    list_simulators
    ;;

  xcode)
    ensure_project
    open "$PROJECT_PATH"
    ;;

  macos)
    build_macos
    APP_PATH="$DERIVED_DATA/Build/Products/Debug/FyreShowcase.app"
    APP_BIN="$APP_PATH/Contents/MacOS/FyreShowcase"
    ESCAPED_BIN="$(printf '%s' "$APP_BIN" | sed -e 's/[][\.^$*+?(){}|/]/\\&/g')"
    MACOS_BIN_PATTERN="^${ESCAPED_BIN}($|[[:space:]])"
    if pgrep -f "$MACOS_BIN_PATTERN" >/dev/null 2>&1; then
      echo "Terminating existing macOS FyreShowcase instance..."
      osascript -e 'tell application id "'"$BUNDLE_ID_MAIN"'" to quit' >/dev/null 2>&1 || true
      for _ in {1..20}; do
        if ! pgrep -f "$MACOS_BIN_PATTERN" >/dev/null 2>&1; then
          break
        fi
        sleep 0.1
      done
      pkill -f "$MACOS_BIN_PATTERN" >/dev/null 2>&1 || true
    fi
    echo "Opening $APP_PATH..."
    open "$APP_PATH"
    ;;

  iphone)
    target="$(resolve_simulator "${1:-}" "iphone")" || exit 1
    launch_targets "$target"
    ;;

  ipad)
    target="$(resolve_simulator "${1:-}" "ipad")" || exit 1
    launch_targets "$target"
    ;;

  vision|visionos)
    target="$(resolve_simulator "${1:-}" "vision")" || exit 1
    launch_targets "$target"
    ;;

  watch|watchos)
    target="$(resolve_simulator "${1:-}" "watch")" || exit 1
    launch_targets "$target"
    ;;

  tv|tvos)
    target="$(resolve_simulator "${1:-}" "tv")" || exit 1
    launch_targets "$target"
    ;;

  multi)
    declare -a targets=()
    if [[ $# -eq 0 ]]; then
      target="$(resolve_simulator "" "iphone")" || exit 1
      targets+=("$target")
      target="$(resolve_simulator "" "ipad")" || exit 1
      targets+=("$target")
    else
      for q in "$@"; do
        target="$(resolve_simulator "$q" "any")" || exit 1
        targets+=("$target")
      done
    fi
    launch_targets "${targets[@]}"
    ;;

  all)
    declare -a targets=()
    for kind in iphone ipad watch vision tv; do
      if target="$(resolve_simulator "" "$kind" 2>/dev/null)"; then
        targets+=("$target")
      else
        echo "warning: Skipping $kind — no supported available Simulator runtime/device found." >&2
      fi
    done
    if [[ ${#targets[@]} -eq 0 ]]; then
      echo "error: No supported available Simulator runtimes found for any platform. Run './scripts/run-showcase.sh list' to inspect devices." >&2
      exit 1
    fi
    launch_targets "${targets[@]}"
    ;;

  -h|--help|help)
    usage
    ;;

  *)
    echo "Unknown command: $cmd" >&2
    usage
    exit 1
    ;;
esac
