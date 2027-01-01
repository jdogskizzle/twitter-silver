#!/bin/bash
# Runs the tests in a simulator, then takes screenshots of the demo.
# Usage: test.sh DEVICE IOS_VERSION
set -euo pipefail
device=$1 ios=$2 app=com.jdogskizzle.twittersilver

id=$(xcrun simctl create silver "$device" "iOS$ios")

finish() {
  if [ $? -ne 0 ]; then
    for report in $(ls -t ~/Library/Logs/DiagnosticReports/TwitterSilver*.ips 2>/dev/null | head -1); do
      echo "Crash report: $report"
      python3 scripts/crash_summary.py "$report"
    done
  fi
  xcrun simctl delete "$id"
}
trap finish EXIT

xcodebuild test -project TwitterSilver.xcodeproj -scheme TwitterSilver -destination "id=$id" \
  -derivedDataPath build | grep -E 'error|warning: |failed|passed|✘|✔|\*\*'

mkdir -p shots
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/Build/Products/Debug-iphonesimulator/TwitterSilver.app
shot() {
  xcrun simctl terminate "$id" "$app" 2>/dev/null || true
  xcrun simctl launch "$id" "$app" "${@:2}"
  sleep 6
  xcrun simctl io "$id" screenshot "shots/$1.png"
}
shot welcome
shot home -demo
shot tweet -demo -open https://twitter.com/wren_example/status/2005000000000000001
shot profile -demo -open https://twitter.com/wren_example
