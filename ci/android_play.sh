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
# Ét billede pr. trin: det første, der er taget mindst 1,5 s efter STEP-linjen.
grep -E "STEP " flutter.log | while read -r line; do
  ts=$(echo "$line" | awk '{print int($1)}')
  name=$(echo "$line" | sed 's/.*STEP //')
  best=$(ls shots/all | sed 's/.png//' | sort -n | awk -v t="$ts" '$1>=t+2{print; exit}')
  [ -n "$best" ] && cp "shots/all/$best.png" "shots/steps/$name.png"
done
# Altid det sidste billede med.
last=$(ls shots/all | sort -n | tail -1); [ -n "$last" ] && cp "shots/all/$last" shots/steps/99-sidst.png
exit $STATUS
