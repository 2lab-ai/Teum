#!/bin/bash
set -euo pipefail

# Navigate to project root (from Teum/Scripts to root)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/.."

# Configuration
SIMULATOR="iPhone 17 Pro"
BUNDLE_ID="study.labforadvanced.Mono"
APP_SIM_PATH="build/Build/Products/Debug-iphonesimulator/Teum.app"

echo "🔵 Booting simulator if needed..."
xcrun simctl boot "$SIMULATOR" 2>/dev/null || true

echo "🟡 Removing old app (if exists)..."
xcrun simctl uninstall booted "$BUNDLE_ID" 2>/dev/null || true

echo "🔵 Installing fresh build from $APP_SIM_PATH"
if [ ! -d "$APP_SIM_PATH" ]; then
  echo "❌ App not found at $APP_SIM_PATH. Run 'make build ENV=dev' first." >&2
  exit 1
fi
xcrun simctl install booted "$APP_SIM_PATH"
echo "✅ App installed on simulator"
