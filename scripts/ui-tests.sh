#!/usr/bin/env bash
# Builds once, then runs the unit and UI tests on a simulator with a stopwatch.
# Hosted simulators sometimes freeze (an app launch that never returns), which used to eat the whole job.
# A frozen or never-started run is retried on a restarted simulator. A test that really fails is not retried.
#   bash scripts/ui-tests.sh <simulator udid>
set -uo pipefail
UDID="$1"
LIMIT="${TEST_LIMIT_SECONDS:-720}"
TRIES="${TEST_TRIES:-3}"
LOG=build/xcodebuild.log
mkdir -p build
COMMON=(-project Forma.xcodeproj -scheme Forma -destination "id=$UDID" -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO FORMA_TEAM_ID=)

if ! xcodebuild build-for-testing "${COMMON[@]}" > build/build.log 2>&1; then
  grep -E "error:|\*\* " build/build.log | tail -40
  exit 1
fi

for try in $(seq 1 "$TRIES"); do
  echo "Test run $try of $TRIES"
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
  [ "$try" -gt 1 ] && xcrun simctl erase "$UDID"
  xcrun simctl boot "$UDID" || true
  xcrun simctl bootstatus "$UDID" >/dev/null 2>&1 &
  boot=$!
  for _ in $(seq 1 60); do kill -0 "$boot" 2>/dev/null || break; sleep 5; done
  kill "$boot" 2>/dev/null || true

  rm -rf build/Tests.xcresult
  xcodebuild test-without-building "${COMMON[@]}" -resultBundlePath build/Tests.xcresult > "$LOG" 2>&1 &
  pid=$!
  start=$SECONDS
  stalled=0
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - start)) -ge "$LIMIT" ]; then
      stalled=1
      # Where the app was when it froze: tells a frozen simulator from a freeze of our own.
      app=$(pgrep -x Forma | tail -1 || true)
      [ -n "$app" ] && sample "$app" 3 -file "build/stall-$try.txt" >/dev/null 2>&1
      kill -9 "$pid" 2>/dev/null
      break
    fi
    sleep 5
  done
  wait "$pid" 2>/dev/null
  cp "$LOG" "build/xcodebuild-$try.log"
  grep -E "Test Case.*(passed|failed)|error:|\*\* " "$LOG" | cut -c1-300 | tail -40

  if [ "$stalled" = 0 ] && grep -q "\*\* TEST EXECUTE SUCCEEDED \*\*\|\*\* TEST SUCCEEDED \*\*" "$LOG"; then xcrun simctl shutdown all; exit 0; fi
  if [ "$stalled" = 1 ]; then
    echo "::warning::Tests did not finish in $LIMIT seconds (run $try); last line: $(tail -1 "$LOG" | cut -c1-200)"
  elif grep -qE "never finished bootstrapping|Failed to get launch progress" "$LOG"; then
    echo "::warning::The simulator did not start the app (run $try)"
  else
    exit 1
  fi
done
echo "::error::The tests never finished in $TRIES runs; see the stall files in the artifact"
exit 1
