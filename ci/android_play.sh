#!/usr/bin/env bash
# Kører integrationstesten på emulatoren og tager skærmbilleder hvert 2. sekund.
# Miljø: ORIENT (portrait|landscape), FONT (fx 1.3), CUTOUT (fx corner), LEG (navn).
set -u
mkdir -p shots/all shots/steps
adb shell settings put global window_animation_scale 0 || true
adb shell settings put system font_scale "${FONT:-1.0}" || true
if [ -n "${CUTOUT:-}" ]; then
  adb shell cmd overlay enable "com.android.internal.display.cutout.emulation.${CUTOUT}" || true
fi
if [ "${ORIENT:-portrait}" = "landscape" ]; then
  adb shell settings put system accelerometer_rotation 0 || true
  adb shell settings put system user_rotation 1 || true
fi
adb shell wm size || true
adb shell wm density || true
( while true; do adb exec-out screencap -p > "shots/all/$(date +%s).png" 2>/dev/null; sleep 2; done ) &
SHOOTER=$!
flutter test integration_test/play_test.dart -d emulator-5554 2>&1 | tee play.log
STATUS=${PIPESTATUS[0]}
sleep 3
kill $SHOOTER || true
# Højst 30 billeder: hvert 2. af de sidste 60 (dvs. ét hvert 4. sekund).
n=0
for f in $(ls shots/all | sort -n | tail -60 | awk 'NR%2==0'); do
  n=$((n+1)); cp "shots/all/$f" "shots/steps/${LEG:-test}-$(printf '%03d' $n).png"
done
exit $STATUS
