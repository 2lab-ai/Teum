#!/bin/bash
# Runs the UITests bundle on a simulator without xcodebuild's test launcher.
#
# Why: xcodebuild starts the test runner suspended and resumes it through Xcode's
# instruments hub (DTServiceHub). When that hub cannot start on the build host,
# the runner never resumes. Here the runner is launched
# directly with an XCTestConfiguration file, so it runs the tests by itself and prints
# the usual XCTest output.
#
# Usage: Scripts/run-ui-tests-direct.sh [simulator-udid]   (default: first booted simulator)
# Needs: a prior `xcodebuild ... -derivedDataPath ./build build-for-testing`.
set -euo pipefail

cd "$(dirname "$0")/.."
PRODUCTS="$PWD/build/Build/Products/Debug-iphonesimulator"
XCODE_DEV="$(xcode-select -p)"
SIM_DEV="$XCODE_DEV/Platforms/iPhoneSimulator.platform/Developer"
MAC_DEV="$XCODE_DEV/Platforms/MacOSX.platform/Developer"
APP_ID="study.labforadvanced.Mono"
RUNNER_ID="study.labforadvanced.UITests.xctrunner"

[ -d "$PRODUCTS/UITests-Runner.app" ] || { echo "build first: build-for-testing (no $PRODUCTS/UITests-Runner.app)" >&2; exit 2; }
SIM="${1:-$(xcrun simctl list devices booted | sed -n 's/.*(\([0-9A-F-]\{36\}\)) (Booted).*/\1/p' | head -1)}"
[ -n "$SIM" ] || { echo "no booted simulator; pass a UDID" >&2; exit 2; }

WORK="$(mktemp -d -t teum-uitests)"
CONFIG="$WORK/uitests.xctestconfiguration"

# XCTestConfiguration is XCTest's own (non-public) class; macOS XCTest of the same Xcode
# archives it in the format the simulator's XCTest reads.
cat > "$WORK/config.swift" <<EOF
import Foundation
_ = dlopen("$MAC_DEV/Library/PrivateFrameworks/XCTestCore.framework/XCTestCore", RTLD_NOW)
_ = dlopen("$MAC_DEV/Library/Frameworks/XCTest.framework/XCTest", RTLD_NOW)
guard let type = NSClassFromString("XCTestConfiguration") as? NSObject.Type else { fatalError("no XCTestConfiguration") }
let c = type.init()
c.setValue(URL(fileURLWithPath: "$PRODUCTS/UITests-Runner.app/PlugIns/UITests.xctest"), forKey: "testBundleURL")
c.setValue("$PRODUCTS/Mono.app", forKey: "targetApplicationPath")
c.setValue("$APP_ID", forKey: "targetApplicationBundleID")
c.setValue("UITests", forKey: "productModuleName")
c.setValue("/Developer/Library/PrivateFrameworks/XCTAutomationSupport.framework", forKey: "automationFrameworkPath")
c.setValue(true, forKey: "initializeForUITesting")
c.setValue(false, forKey: "reportResultsToIDE")
c.setValue(false, forKey: "testsDrivenByIDE")
c.setValue(UUID(), forKey: "sessionIdentifier")
try NSKeyedArchiver.archivedData(withRootObject: c, requiringSecureCoding: false).write(to: URL(fileURLWithPath: "$CONFIG"))
EOF
DYLD_FRAMEWORK_PATH="$MAC_DEV/Library/Frameworks:$MAC_DEV/Library/PrivateFrameworks" swift "$WORK/config.swift"

# A fresh app install, as a user who has just installed the build.
xcrun simctl uninstall "$SIM" "$APP_ID" 2>/dev/null || true
xcrun simctl install "$SIM" "$PRODUCTS/Mono.app"
xcrun simctl install "$SIM" "$PRODUCTS/UITests-Runner.app"

LOG="$WORK/uitests.log"
LAUNCH=""
cleanup() {
    [ -n "$LAUNCH" ] && kill "$LAUNCH" 2>/dev/null || true
    xcrun simctl terminate "$SIM" "$RUNNER_ID" 2>/dev/null || true
    xcrun simctl terminate "$SIM" "$APP_ID" 2>/dev/null || true
}
trap cleanup EXIT

SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="$PRODUCTS:$PRODUCTS/PackageFrameworks:$SIM_DEV/Library/Frameworks:$SIM_DEV/Library/PrivateFrameworks" \
SIMCTL_CHILD_DYLD_LIBRARY_PATH="$PRODUCTS:$SIM_DEV/usr/lib" \
SIMCTL_CHILD_XCTestConfigurationFilePath="$CONFIG" \
SIMCTL_CHILD_XCTestBundlePath="PlugIns/UITests.xctest" \
SIMCTL_CHILD_NSUnbufferedIO=YES \
xcrun simctl launch --console-pty --terminate-running-process "$SIM" "$RUNNER_ID" > "$LOG" 2>&1 &
LAUNCH=$!

# The runner keeps running after the last suite; stop once the summary line is out, the
# runner is gone, or the time is up.
timeout=${UITESTS_TIMEOUT:-300}
deadline=$(( $(date +%s) + timeout ))
summary="^Test Suite 'All tests' \(passed\|failed\)"
until grep -q "$summary" "$LOG"; do
    if ! kill -0 "$LAUNCH" 2>/dev/null; then echo "the test runner exited before the tests finished" >&2; break; fi
    if [ "$(date +%s)" -ge "$deadline" ]; then echo "no test summary within ${timeout}s" >&2; break; fi
    sleep 1
done

grep -E "^Test (Suite|Case)|error:|^A4 |Executed [0-9]+ test" "$LOG" || tail -20 "$LOG"
echo "full log: $LOG"
grep -q "^Test Suite 'All tests' passed" "$LOG"
