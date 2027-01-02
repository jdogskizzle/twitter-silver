#!/bin/bash
# Runs the tests in a simulator, then takes screenshots of the demo.
# Usage: test.sh DEVICE IOS_VERSION
set -euo pipefail
device=$1 ios=$2 app=com.jdogskizzle.twittersilver

id=$(xcrun simctl create silver "$device" "iOS$ios")
# Starts now, so that the rush after its first start is over by the time the tests run.
xcrun simctl boot "$id"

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

run() {
  xcodebuild "$1" -project TwitterSilver.xcodeproj -scheme TwitterSilver -destination "id=$id" \
    -derivedDataPath build | grep -E 'error|warning: |failed|passed|✘|✔|\*\*'
}
products=build/Build/Products/Debug-iphonesimulator
run build-for-testing

# iOS 18.4 and 18.5 simulators keep this library where apps don't look for it, and every app that
# uses WebKit stops at launch. Devices are fine. https://bugs.webkit.org/show_bug.cgi?id=293831
if [[ $ios == 18.* ]]; then
  root=$(xcrun simctl list runtimes -j | python3 -c "
import json, sys
print(next(r['runtimeRoot'] for r in json.load(sys.stdin)['runtimes'] if r['version'] == '$ios'))")
  library=$(find "$root/" -name libswiftWebKit.dylib 2>/dev/null | head -1 || true)
  echo "libswiftWebKit: ${library:-not on disk}"
  if [ -n "$library" ]; then cp "$library" "$products/"; fi
  search="$PWD/$products:/System/Cryptexes/OS/usr/lib/swift"
  export TEST_RUNNER_DYLD_FALLBACK_LIBRARY_PATH=$search SIMCTL_CHILD_DYLD_FALLBACK_LIBRARY_PATH=$search
fi

xcrun simctl bootstatus "$id" -b
run test-without-building

mkdir -p shots
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" "$products/TwitterSilver.app"
shot() {
  xcrun simctl terminate "$id" "$app" 2>/dev/null || true
  xcrun simctl launch "$id" "$app" "${@:2}"
  sleep 6
  xcrun simctl io "$id" screenshot "shots/$1.png"
}
shot welcome
shot home -demo
shot tweet -demo -open https://twitter.com/wren_example/status/2005000000000000001
# The replies never come here, so this is what opening a tweet shows first.
shot opening -demo -slow -open https://twitter.com/wren_example/status/2005000000000000008
shot limited -demo -open https://twitter.com/harbourheron/status/2005000000000000010
shot profile -demo -open https://twitter.com/wren_example
shot search -demo -tab search
shot notifications -demo -tab activity
shot purple -demo -highlight purple

# Small copies in the log, as the full ones are only kept with the build.
for name in opening limited; do
  sips -Z 900 -s format jpeg -s formatOptions 45 "shots/$name.png" --out "build/$name.jpg" >/dev/null
  echo "shot:$name:$(base64 -i "build/$name.jpg" | tr -d '\n')"
done
