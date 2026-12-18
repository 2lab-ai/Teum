#!/bin/bash
set -euo pipefail

# Navigate to project root (from Teum/Scripts to root)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/.."

# Configuration
BUNDLE_ID="study.labforadvanced.Mono"
SIMULATOR="iPhone 17 Pro"

echo "🚀 Launching app on simulator..."

# Make sure simulator is booted
if ! xcrun simctl list devices | grep -q "Booted"; then
    echo "📱 Booting $SIMULATOR..."
    xcrun simctl boot "$SIMULATOR" 2>/dev/null || true
    sleep 2
fi

# Open Simulator app and bring to foreground
echo "📱 Opening Simulator..."
open -a Simulator
sleep 1

# Activate Simulator window (bring to foreground)
osascript -e 'tell application "Simulator" to activate' 2>/dev/null || true

# Launch the app
echo "🚀 Launching $BUNDLE_ID..."
xcrun simctl launch booted "$BUNDLE_ID" || true

# Bring Simulator to foreground again after launch
osascript -e 'tell application "Simulator" to activate' 2>/dev/null || true

echo "✅ Launch requested!"