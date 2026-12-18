#!/usr/bin/env zsh
# zsh-safe mode
set -euo pipefail

# SwiftLint categorized report generator
# - Runs SwiftLint
# - Categorizes violations into Easy, Naming, Complex
# - Prints a formatted summary table and per-group breakdown

# Resolve repo root relative to this script (zsh path modifiers)
SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
cd "$ROOT_DIR"

if ! command -v swiftlint >/dev/null 2>&1; then
  echo "⚠️  SwiftLint not installed. Install via 'brew install swiftlint'."
  exit 0
fi

mkdir -p reports

SWIFTLINT_OUT="reports/swiftlint.xcode.log"
RULE_COUNTS_FILE="reports/swiftlint_rule_counts.txt"

echo "🔍 Running SwiftLint (quiet, xcode reporter)"
# Capture output but do not fail the script on violations
swiftlint --quiet --reporter xcode > "$SWIFTLINT_OUT" || true

# Extract rule identifiers from the SwiftLint output lines ending with (rule_id)
# Then count occurrences per rule
sed -n 's/.*(\([a-zA-Z0-9_\.-]\+\))$/\1/p' "$SWIFTLINT_OUT" \
  | sort | uniq -c | sort -nr > "$RULE_COUNTS_FILE" || true

# When no violations, the counts file will be empty
if [ ! -s "$RULE_COUNTS_FILE" ]; then
  echo "" 
  echo "✅ No SwiftLint violations found!"
  exit 0
fi

# Rule groupings
EASY_RULES=(
  line_length
  trailing_whitespace
  trailing_newline
  trailing_comma
  comma
  operator_function_whitespace
)
NAMING_RULES=(
  identifier_name
)
# Any other rule will be categorized as Complex

is_in_list() {
  local needle="$1"; shift
  for item in "$@"; do
    if [ "$needle" = "$item" ]; then
      return 0
    fi
  done
  return 1
}

EASY_TOTAL=0
NAMING_TOTAL=0
COMPLEX_TOTAL=0

EASY_TMP="$(mktemp)" 
NAMING_TMP="$(mktemp)"
COMPLEX_TMP="$(mktemp)"

while read -r COUNT RULE; do
  # Normalize RULE to plain token (defensive)
  RULE="${RULE##*(}"
  RULE="${RULE%%)*}"

  if is_in_list "$RULE" "${EASY_RULES[@]}"; then
    EASY_TOTAL=$((EASY_TOTAL + COUNT))
    printf "%s %s\n" "$COUNT" "$RULE" >> "$EASY_TMP"
  elif is_in_list "$RULE" "${NAMING_RULES[@]}"; then
    NAMING_TOTAL=$((NAMING_TOTAL + COUNT))
    printf "%s %s\n" "$COUNT" "$RULE" >> "$NAMING_TMP"
  else
    COMPLEX_TOTAL=$((COMPLEX_TOTAL + COUNT))
    printf "%s %s\n" "$COUNT" "$RULE" >> "$COMPLEX_TMP"
  fi
done < "$RULE_COUNTS_FILE"

TOTAL=$((EASY_TOTAL + NAMING_TOTAL + COMPLEX_TOTAL))

print_hr() {
  local w=${1:-80}
  local c=${2:--}
  printf '%*s\n' "$w" '' | tr ' ' "$c"
}

print_summary_table() {
  echo "📋 SwiftLint Summary"
  print_hr 80 '='
  printf "%-28s | %7s | %-40s\n" "Category" "Count" "Action"
  print_hr 80 '-'
  printf "%-28s | %7d | %-40s\n" "🟢 Easy Formatting Issues" "$EASY_TOTAL" "Run 'swiftlint --fix' or SwiftFormat"
  printf "%-28s | %7d | %-40s\n" "🟡 Naming Issues" "$NAMING_TOTAL" "Rename or justify; semi-automatic"
  printf "%-28s | %7d | %-40s\n" "🔴 Complex Refactoring" "$COMPLEX_TOTAL" "Refactor/split; manual changes"
  print_hr 80 '='
  printf "%-28s | %7d | %-40s\n" "Total Violations" "$TOTAL" ""
}

print_group_details() {
  local title="$1"; shift
  local file="$1"; shift
  local action="$1"; shift

  if [ ! -s "$file" ]; then
    echo ""
    echo "$title: none"
    return
  fi

  echo ""
  echo "$title"
  print_hr 80 '-'
  printf "%-32s | %7s | %-36s\n" "Rule" "Count" "Action"
  print_hr 80 '.'
  while read -r COUNT RULE; do
    printf "%-32s | %7d | %-36s\n" "$RULE" "$COUNT" "$action"
  done < <(sort -k2,2 "$file")
}

echo ""
echo "🔎 SwiftLint Categorized Report"
print_summary_table

print_group_details "🟢 Easy Formatting Issues" "$EASY_TMP" "Auto-fixable (swiftlint --fix)"
print_group_details "🟡 Naming Issues" "$NAMING_TMP" "Semi-auto (rename or disable)"
print_group_details "🔴 Complex Refactoring" "$COMPLEX_TMP" "Manual refactor/split"

echo ""
echo "ℹ️  Report artifacts:"
echo " - Raw output: $SWIFTLINT_OUT"
echo " - Rule counts: $RULE_COUNTS_FILE"

# Exit non-zero if any violations exist so CI can fail on lint
if [ "$TOTAL" -gt 0 ]; then
  exit 2
fi
