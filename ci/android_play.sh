#!/usr/bin/env bash
# Kører integrationstesten på emulatoren og tager skærmbilleder hvert 2. sekund.
set -u
mkdir -p shots
adb shell settings put global window_animation_scale 0 || true
( while true; do adb exec-out screencap -p > "shots/$(date +%s).png" 2>/dev/null; sleep 2; done ) &
SHOOTER=$!
flutter test integration_test/play_test.dart -d emulator-5554 2>&1 \
  | while IFS= read -r line; do echo "$(date +%s) $line"; done | tee play.log
STATUS=${PIPESTATUS[0]}
sleep 3
kill $SHOOTER || true
# Behold kun billedet tættest efter hver STEP-linje, så der er ét billede pr. trin.
mkdir -p shots/steps
grep -E " STEP " play.log | while read -r ts _ name; do
  best=$(ls shots/*.png | sed 's#shots/##; s#.png##' | awk -v t="$ts" '$1>=t+1{print; exit}')
  [ -n "$best" ] && cp "shots/$best.png" "shots/steps/$name.png"
done
exit $STATUS
