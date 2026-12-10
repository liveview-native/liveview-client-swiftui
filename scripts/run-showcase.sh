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
    else
      echo "error: $PROJECT_PATH not found and xcodegen is not installed." >&2
      exit 1
    fi
  elif [[ -f "$PROJECT_YML" && "$PROJECT_YML" -nt "$pbxproj" ]]; then
    if command -v xcodegen >/dev/null 2>&1; then
      echo "Regenerating FyreShowcase.xcodeproj (project.yml updated)..."
      (cd "$PROJECT_DIR" && xcodegen generate)
    else
      echo "warning: $PROJECT_YML is newer than $pbxproj, but xcodegen is not installed; using existing project." >&2
    fi
  fi
}

list_simulators() {
  python3 - <<'PY'
import json, subprocess

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

platform_order = {"iOS": 0, "visionOS": 1, "watchOS": 2, "tvOS": 3}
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
    grouped.append((platform_order[plat], tuple(-x for x in ver_tuple), plat, version, avail))

grouped.sort()
for _, _, plat, version, devices in grouped:
    print(f"=== {plat} {version} ===")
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

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)

candidates = []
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
        if name_filter:
            if udid.lower() == name_filter.lower():
                candidates.append((100, is_booted, ver_tuple, plat, udid, name, version))
            elif name.lower() == name_filter.lower():
                candidates.append((90, is_booted, ver_tuple, plat, udid, name, version))
            elif name_filter.lower() in name.lower():
                candidates.append((70, is_booted, ver_tuple, plat, udid, name, version))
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
            candidates.append((rank, is_booted, ver_tuple, plat, udid, name, version))

if not candidates:
    sys.stderr.write(f"error: No available Simulator matched '{query or kind}'. Run './scripts/run-showcase.sh list' to inspect devices.\n")
    sys.exit(1)

if name_filter:
    # Explicit selector: best name match -> newest OS -> already booted
    candidates.sort(key=lambda item: (item[0], item[2], item[1]), reverse=True)
else:
    # Default selector: already booted first for instant launch -> flagship rank -> newest OS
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
    *)        echo "error: unknown platform $1" >&2; exit 1 ;;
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
    grep -E "error:|fatal error:" "$log_file" | tail -n 30 >&2 || tail -n 30 "$log_file" >&2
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
    grep -E "error:|fatal error:" "$log_file" | tail -n 30 >&2 || tail -n 30 "$log_file" >&2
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
  xcrun simctl boot "$udid" 2>/dev/null || true
  open_simulator_ui
  xcrun simctl bootstatus "$udid" -b >/dev/null

  echo "Installing $(basename "$app_path") on $name..."
  xcrun simctl terminate "$udid" "$bundle_id" 2>/dev/null || true
  xcrun simctl install "$udid" "$app_path"

  echo "Launching $bundle_id on $name..."
  xcrun simctl launch "$udid" "$bundle_id"
}

launch_targets() {
  local -a targets=("$@")
  local built_ios=0 built_visionos=0 built_watchos=0 built_tvos=0

  for target in "${targets[@]}"; do
    IFS=$'\t' read -r plat _ _ _ <<< "$target"
    case "$plat" in
      ios)      if [[ $built_ios -eq 0 ]]; then build_simulator_platform ios; built_ios=1; fi ;;
      visionos) if [[ $built_visionos -eq 0 ]]; then build_simulator_platform visionos; built_visionos=1; fi ;;
      watchos)  if [[ $built_watchos -eq 0 ]]; then build_simulator_platform watchos; built_watchos=1; fi ;;
      tvos)     if [[ $built_tvos -eq 0 ]]; then build_simulator_platform tvos; built_tvos=1; fi ;;
    esac
  done

  open_simulator_ui

  for target in "${targets[@]}"; do
    IFS=$'\t' read -r plat udid name version <<< "$target"
    launch_on_simulator "$plat" "$udid" "$name" "$version"
  done

  echo ""
  echo "Launched FyreShowcase across ${#targets[@]} simulator device(s)!"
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
    MACOS_BIN_PATTERN="FyreShowcase\.app/Contents/MacOS/FyreShowcase"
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
    launch_targets "$(resolve_simulator "${1:-}" "iphone")"
    ;;

  ipad)
    launch_targets "$(resolve_simulator "${1:-}" "ipad")"
    ;;

  vision|visionos)
    launch_targets "$(resolve_simulator "${1:-}" "vision")"
    ;;

  watch|watchos)
    launch_targets "$(resolve_simulator "${1:-}" "watch")"
    ;;

  tv|tvos)
    launch_targets "$(resolve_simulator "${1:-}" "tv")"
    ;;

  multi)
    declare -a targets=()
    if [[ $# -eq 0 ]]; then
      targets+=("$(resolve_simulator "" "iphone")")
      targets+=("$(resolve_simulator "" "ipad")")
    else
      for q in "$@"; do
        targets+=("$(resolve_simulator "$q" "any")")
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
        echo "warning: Skipping $kind — no available Simulator runtime/device found." >&2
      fi
    done
    if [[ ${#targets[@]} -eq 0 ]]; then
      echo "error: No available Simulator runtimes found for any platform. Run './scripts/run-showcase.sh list' to inspect devices." >&2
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
