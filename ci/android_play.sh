#!/usr/bin/env bash
# Kører integrationstesten på emulatoren og tager skærmbilleder hvert 2. sekund,
# men kun mens appen er i forgrunden.
# Miljø: ORIENT (portrait|landscape), FONT (fx 1.3), CUTOUT (fx corner), LEG (navn).
set -u
mkdir -p shots/all shots/steps
adb shell settings put global window_animation_scale 0 || true
adb shell settings put system font_scale "${FONT:-1.0}" || true
if [ -n "${CUTOUT:-}" ]; then
  adb shell cmd overlay enable "com.android.internal.display.cutout.emulation.${CUTOUT}" || true
fi
adb shell wm size || true
adb shell wm density || true
(
  while true; do
    if adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp" | grep -q "dk.rpaasch.geogaet"; then
      # Liggende: drej skærmen, mens appen kører (hjemmeskærmen kan være låst på højkant).
      if [ "${ORIENT:-portrait}" = "landscape" ]; then
        adb shell settings put system accelerometer_rotation 0 >/dev/null 2>&1
        adb shell settings put system user_rotation 1 >/dev/null 2>&1
      fi
      adb exec-out screencap -p > "shots/all/$(date +%s).png" 2>/dev/null
    fi
    sleep 2
  done
) &
SHOOTER=$!
flutter test integration_test/play_test.dart -d emulator-5554 2>&1 | tee play.log
STATUS=${PIPESTATUS[0]}
sleep 2
kill $SHOOTER || true
# Alle billeder, gjort små (JPEG, 480 bred), med fortløbende numre.
n=0
for f in $(ls shots/all | sort -n); do
  [ -s "shots/all/$f" ] || continue
  n=$((n+1))
  convert "shots/all/$f" -resize 480x -quality 70 "shots/steps/${LEG:-test}-$(printf '%03d' $n).jpg" 2>/dev/null \
    || cp "shots/all/$f" "shots/steps/${LEG:-test}-$(printf '%03d' $n).png"
done
echo "Gemte $n billeder"
exit $STATUS
