#!/usr/bin/env bash
set -euo pipefail

# SwiftLint runner with spinner and realtime surfacing of warnings/errors.
# Usage:
#   Scripts/run-lint-spinner.sh            # run in repo root
#   Succeeds (exit 0) if no violations; exits non‑zero otherwise.

RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[1;33m"
BLUE="\033[0;34m"
NC="\033[0m"

if ! command -v swiftlint >/dev/null 2>&1; then
  echo -e "${YELLOW}SwiftLint not installed. Run 'make install' first.${NC}"
  exit 1
fi

spinner() {
  local pid=$1 label=$2
  local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
  local i=0
  while kill -0 "$pid" 2>/dev/null; do
    printf "\r${BLUE}%s${NC} %s" "${frames[$i]}" "$label"
    i=$(( (i+1) % ${#frames[@]} ))
    sleep 0.1
  done
  printf "\r\033[K"
}

# Stream only warning/error lines while lint runs
filter_lint_issues() {
  # Surface lines that look like Xcode reporter diagnostics: ": warning:" or ": error:"
  awk '
    {
      line=$0
      if (line ~ /: [Ww]arning:/ || line ~ /: [Ee]rror:/) {
        print line
        fflush()
      }
    }
  '
}

echo -e "${BLUE}Running SwiftLint with spinner...${NC}"

tmpout=$(mktemp)
lint_failed=false

(
  set -o pipefail
# Use xcode reporter for editor-friendly paths; --strict to fail on warnings
# Stream matching diagnostics as they arrive; still capture full output to tmpout
swiftlint --reporter xcode --strict 2>&1 | tee -a "$tmpout" | filter_lint_issues || true
) &
runner_pid=$!

spinner "$runner_pid" "Linting Swift files…"

wait "$runner_pid" || lint_failed=true

# Count diagnostics from captured output (xcode reporter format)
warnings=$(grep -E ": [Ww]arning:" "$tmpout" | wc -l | tr -d ' ')
errors=$(grep -E ": [Ee]rror:" "$tmpout" | wc -l | tr -d ' ')
total=$((warnings + errors))

rm -f "$tmpout"

if $lint_failed || [ "$total" -gt 0 ]; then
  echo -e "${RED}❌ Lint failed.${NC}"
  echo -e "${YELLOW}Summary:${NC} ${errors} errors, ${warnings} warnings (total ${total})"
  exit 2
else
  echo -e "${GREEN}✅ Lint clean! No violations found.${NC}"
fi
