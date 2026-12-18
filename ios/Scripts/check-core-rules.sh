#!/usr/bin/env bash
# TeumCore rules (.prd/02-architecture.md §2). Lists every violation; exits 1 if there is any.
#   - imports other than Foundation and TeumNative (shared Rust library)
#   - #if os(...)
#   - Calendar.current, TimeZone.current, Locale.current, .autoupdatingCurrent
#     (time calculations take an explicit gregorian calendar and time zone)
#   - UserDefaults, App Group containers, Bundle.main (storage and the app bundle belong to the app side)
set -euo pipefail
cd "$(dirname "$0")/../Packages/TeumCore/Sources"

violations=$(
  {
    grep -rnE '^[[:space:]]*(@testable[[:space:]]+)?import[[:space:]]+' --include='*.swift' . \
      | grep -vE 'import[[:space:]]+(Foundation|TeumNative)[[:space:]]*$' | sed 's/$/   <- import/' || true
    grep -rnE '#if[[:space:]]+os\(' --include='*.swift' . | sed 's/$/   <- #if os/' || true
    grep -rnE '(Calendar|TimeZone|Locale)\.(current|autoupdatingCurrent)' --include='*.swift' . \
      | sed 's/$/   <- device calendar, zone or locale/' || true
    grep -rnE 'UserDefaults|containerURL\(|Bundle\.main' --include='*.swift' . | sed 's/$/   <- app-side storage/' || true
  } | sort
)

if [[ -z "$violations" ]]; then
  echo "TeumCore rules: 0 violations"
  exit 0
fi
printf '%s\n' "$violations"
echo "TeumCore rules: $(printf '%s\n' "$violations" | wc -l | tr -d ' ') violations (.prd/02-architecture.md §2)"
exit 1
