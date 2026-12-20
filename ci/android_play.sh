#!/usr/bin/env bash
# Kører integrationstesten på emulatoren og tager skærmbilleder hvert 2. sekund.
set -u
mkdir -p shots/all shots/steps
adb logcat -c || true
adb logcat -v epoch -s flutter:I > flutter.log &
LOGCAT=$!
( while true; do adb exec-out screencap -p > "shots/all/$(date +%s).png" 2>/dev/null; sleep 2; done ) &
SHOOTER=$!
flutter test integration_test/play_test.dart -d emulator-5554 2>&1 | tee play.log
STATUS=${PIPESTATUS[0]}
sleep 3
kill $SHOOTER $LOGCAT || true
# Alle billeder med fortløbende numre (ét hvert 2. sekund), højst 80.
n=0
for f in $(ls shots/all | sort -n | tail -80); do
  n=$((n+1)); cp "shots/all/$f" "shots/steps/$(printf '%03d' $n).png"
done
exit $STATUS
