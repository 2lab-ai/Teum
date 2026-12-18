#!/usr/bin/env bash
set -euo pipefail

# Spinnered xcodebuild runner that streams warnings/errors immediately.
# Usage examples:
#   Scripts/run-build-spinner.sh --mode sim \
#     --project Teum.xcodeproj --scheme Teum --simulator "iPhone 16 Pro" --derived-data ./build
#   Scripts/run-build-spinner.sh --mode device --project Teum.xcodeproj --scheme Teum --derived-data ./build
#   Scripts/run-build-spinner.sh --mode archive --project Teum.xcodeproj --scheme Teum --derived-data ./build

RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[1;33m"
BLUE="\033[0;34m"
NC="\033[0m"

MODE="sim"                       # sim | device | archive
PROJECT="Teum.xcodeproj"
SCHEME="Teum"
SIMULATOR="iPhone 17 Pro"
DERIVED_DATA="./build"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      MODE="$2"; shift 2;;
    --project)
      PROJECT="$2"; shift 2;;
    --scheme)
      SCHEME="$2"; shift 2;;
    --simulator)
      SIMULATOR="$2"; shift 2;;
    --derived-data)
      DERIVED_DATA="$2"; shift 2;;
    *)
      echo -e "${YELLOW}Unknown arg: $1${NC}"; shift;;
  esac
done

spinner() {
  local pid=$1 label=$2
  local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
  local i=0
  while kill -0 "$pid" 2>/dev/null; do
    printf "\r${BLUE}%s${NC} %s" "${frames[$i]}" "$label"
    i=$(( (i+1) % ${#frames[@]} ))
    sleep 0.1
  done
  printf "\r\033[K" # clear line
}

# Print warnings/errors in realtime from xcodebuild/xcbeautify output
filter_build_issues() {
  awk '
    {
      line=$0
      if (line ~ /^❌/ ||
          line ~ /^⚠️/ ||
          line ~ /(^|\s)error: / || line ~ /^error:/ ||
          line ~ /(^|\s)warning: / || line ~ /^warning:/ ||
          line ~ /fatal error:/ ||
          line ~ /Undefined symbols for architecture/ ||
          line ~ /ld: error:/) {
        print line
        fflush()
      }
    }
  '
}

# Build command selection
label=""
build_cmd=(xcodebuild -project "$PROJECT" -scheme "$SCHEME")

case "$MODE" in
  sim)
    label="Building (simulator: $SIMULATOR)…"
    build_cmd+=(
      -configuration Debug
      -destination "platform=iOS Simulator,name=$SIMULATOR"
      -derivedDataPath "$DERIVED_DATA"
      clean build
    )
    ;;
  device)
    label="Building (device)…"
    # Prefer xcodebuild's destinations to ensure the UDID matches what the build system sees
    XCB_DESTS=$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -showdestinations 2>/dev/null || true)
    DEVICE_UUID=$(echo "$XCB_DESTS" | awk '/platform:iOS/ && $0 !~ /Simulator/ && $0 !~ /Any iOS Device/ { print }' | sed -n 's/.*id:\([^,}]*\).*/\1/p' | head -1)
    if [[ -n "${DEVICE_UUID}" ]]; then
      echo -e "${BLUE}Using device UUID (xcodebuild): ${DEVICE_UUID}${NC}"
      build_cmd+=(
        -destination "platform=iOS,id=${DEVICE_UUID}"
        -configuration Debug
        -sdk iphoneos
        -derivedDataPath "$DERIVED_DATA"
        -allowProvisioningUpdates
        clean build
      )
    else
      echo -e "${YELLOW}No concrete device from xcodebuild -showdestinations; building for generic iOS device.${NC}"
      build_cmd+=(
        -destination "generic/platform=iOS"
        -configuration Debug
        -derivedDataPath "$DERIVED_DATA"
        -allowProvisioningUpdates
        clean build
      )
    fi
    ;;
  archive)
    label="Archiving (Release)…"
    build_cmd+=(
      -configuration Release
      -destination "generic/platform=iOS"
      -derivedDataPath "$DERIVED_DATA"
      -allowProvisioningUpdates
      CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)"
      archive -archivePath "$DERIVED_DATA/Teum.xcarchive"
    )
    ;;
  *)
    echo -e "${RED}Unknown mode: $MODE (use sim|device|archive)${NC}"; exit 1;;
esac

HAS_XCBEAUTIFY=false
if command -v xcbeautify &>/dev/null; then HAS_XCBEAUTIFY=true; fi

tmpout=$(mktemp)

# Kick off build with filtering
(
  set -o pipefail
  if $HAS_XCBEAUTIFY; then
    "${build_cmd[@]}" 2>&1 | xcbeautify
  else
    "${build_cmd[@]}" 2>&1
  fi
) | tee -a "$tmpout" | filter_build_issues &
runner_pid=$!

spinner "$runner_pid" "$label"

step_failed=false
wait "$runner_pid" || step_failed=true

if $step_failed; then
  echo -e "${RED}✖ Build failed. See diagnostics above.${NC}"
  if [[ "$MODE" == "device" ]]; then
    echo -e "${YELLOW}Tips:${NC}\n  1. Open Xcode and build once manually\n  2. Unlock device and trust this computer\n  3. Enable Developer Mode on device"
  fi
  exit 1
else
  echo -e "${GREEN}✅ Build succeeded!${NC}"
fi
