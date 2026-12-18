#!/usr/bin/env bash
set -euo pipefail

# Teum test runner with spinner and real-time error surfacing.
# - Streams only errors while tests are running
# - Shows a spinner during execution
# - Prints aggregate counts on success

RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[1;33m"
BLUE="\033[0;34m"
NC="\033[0m"

include_app_tests=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --include-app-tests)
      include_app_tests=true
      shift
      ;;
    *)
      shift
      ;;
  esac
done

declare -a STEPS
if $include_app_tests; then
  STEPS+=(
    "App:xcodebuild -project Teum.xcodeproj -scheme Teum -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath ./build -parallel-testing-enabled NO -enableCodeCoverage YES test"
  )
fi

# Package tests write files: keep every write under a throwaway folder, never the real
# App Group container or ~/Documents (see StorageLocation in Packages/TeumApple).
TEUM_STORAGE_ROOT="$(mktemp -d -t teum-tests)"
export TEUM_STORAGE_ROOT
trap 'rm -rf "$TEUM_STORAGE_ROOT"' EXIT

STEPS+=(
  "Contract:node contract/reference/teum.mjs vectors --check"
  "TeumCore:(cd Packages/TeumCore && swift test)"
  "TeumApple:(cd Packages/TeumApple && swift test)"
  "BrainGames:(cd Packages/BrainGames && swift test)"
)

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

# Real-time filter: print only error lines
filter_errors() {
  awk '
    {
      line=$0
      # Surface common error patterns immediately (avoid false-positives like "correctly failed")
      if (line ~ /^✘/ ||
          line ~ / recorded an issue / ||
          line ~ / failed after / ||
          line ~ /^error:/ || line ~ /(^|\s)error: / ||
          line ~ /fatal error:/ ||
          line ~ /Expectation failed:/ ||
          line ~ /\bXCTAssert.*failed/ ||
          line ~ /^\s*Failing tests:/ ||
          line ~ /^\s*Test Case .* failed/) {
        print line
        fflush()
      }
    }
  '
}

sum_tests_from_file() {
  local file=$1
  # Swift Testing run summary: "✔ Test run with N tests [in M suites] passed"
  local n1=0
  n1=$(grep -Eo '✔ Test run with [0-9]+ tests?( in [0-9]+ suites?)? passed' "$file" | awk '{sum+=$5} END{print sum+0}')
  # XCTest prints "Executed N tests" per suite and again for the whole run; the last line is the total.
  local n2=0
  n2=$(grep -Eo 'Executed [0-9]+ tests?, with 0 failures' "$file" | tail -1 | awk '{print $2+0}')
  echo $((n1+${n2:-0}))
}

total_tests=0
overall_failure=false

for entry in "${STEPS[@]}"; do
  label=${entry%%:*}
  cmd=${entry#*:}
  echo -e "${BLUE}• Running ${label} tests...${NC}"

  tmpout=$(mktemp)
  # Run command, tee to tmpout; stream through filter to show only errors
  step_failed=false
  (
    set -o pipefail
    bash -lc "$cmd" 2>&1 | tee -a "$tmpout" | filter_errors
  ) &
  runner_pid=$!

  spinner "$runner_pid" "${label} tests running…"

  wait "$runner_pid" || step_failed=true

  # Aggregate counts after step
  step_tests=$(sum_tests_from_file "$tmpout")
  total_tests=$(( total_tests + step_tests ))

  if $step_failed; then
    echo -e "${RED}✖ ${label} tests failed. See errors above.${NC}"
    overall_failure=true
  else
    echo -e "${GREEN}✔ ${label} tests passed (${step_tests} tests).${NC}"
  fi

  rm -f "$tmpout"
done

if $overall_failure; then
  echo -e "${RED}❌ Tests failed.${NC}"
  exit 1
else
  echo -e "${GREEN}✅ All tests passed! Total: ${total_tests} tests.${NC}"
fi
