#!/usr/bin/env bash
set -euo pipefail
APK="$1"
PACKAGE=com.giandomenicodonofrio.aac_adaptive_poc
adb install -r "$APK"
adb shell input keyevent 82
adb logcat -c
adb shell am start -W -n "$PACKAGE/.MainActivity"
sleep 8
adb shell pidof "$PACKAGE"
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | grep -F "$PACKAGE"
adb logcat -d -b crash > /tmp/caa-crash.txt
if grep -Fq "$PACKAGE" /tmp/caa-crash.txt; then
  cat /tmp/caa-crash.txt
  exit 1
fi
adb shell am force-stop "$PACKAGE"
adb shell am start -W -n "$PACKAGE/.MainActivity"
sleep 5
adb shell pidof "$PACKAGE"
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | grep -F "$PACKAGE"
adb logcat -d -b crash > /tmp/caa-crash.txt
if grep -Fq "$PACKAGE" /tmp/caa-crash.txt; then
  cat /tmp/caa-crash.txt
  exit 1
fi
echo "APK install, launch and relaunch smoke test passed."
if [ "$#" -ge 2 ]; then
  adb install -r "$2"
  adb shell am instrument -w "$PACKAGE.test/androidx.test.runner.AndroidJUnitRunner" | tee /tmp/caa-archive-tests.txt
  grep -Eq '^OK \(3 tests\)' /tmp/caa-archive-tests.txt
  if grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED' /tmp/caa-archive-tests.txt; then
    exit 1
  fi
fi
