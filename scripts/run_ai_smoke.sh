#!/bin/sh
# Runs integration_test/ai_native_test.dart on an emulator, pushing the
# models from $MODELS (default: ./build/ai-models) once the test app has
# made its external files dir. Note: flutter test uninstalls the debug app
# afterwards, wiping its data. Usage: scripts/run_ai_smoke.sh [device-id]
set -u
DEV=${1:-emulator-5554}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
MODELS=${MODELS:-$ROOT/build/ai-models}
P=com.magpiethebrand.journal.debug
F0=/sdcard/Android/data/$P/files
(
  until adb -s "$DEV" shell "[ -d $F0 ] && echo yes" | grep -q yes; do sleep 2; done
  adb -s "$DEV" shell mkdir -p $F0/models &&
    adb -s "$DEV" push "$MODELS"/* "$ROOT"/integration_test/fixtures/* $F0/models/ >/dev/null &&
    adb -s "$DEV" shell touch $F0/models/done
) &
PUSH=$!
cd "$ROOT" && flutter test integration_test/ai_native_test.dart -d "$DEV"
STATUS=$?
kill $PUSH 2>/dev/null
exit $STATUS
