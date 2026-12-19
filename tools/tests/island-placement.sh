#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/teum-island-placement.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
swiftc -module-cache-path "$tmp/cache" -swift-version 5 desktop/mac/IslandPlacement.swift desktop/mac/tests/IslandPlacementTests.swift -o "$tmp/test"
"$tmp/test"
