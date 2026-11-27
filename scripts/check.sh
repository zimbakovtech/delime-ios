#!/bin/zsh
# Full gate: regenerate project, package tests, app build (warnings listed), app tests.
# Usage: scripts/check.sh [--no-app-tests] [--release]   (--release adds the generic-iOS Release compile proof)
set -uo pipefail
cd "${0:A:h}/.."
SIM="${DELIME_SIM:-iPhone 17}"
DD="${DELIME_DD:-build/DerivedData}"
LOG="${DD:h}/check.log"
mkdir -p "${DD:h}"
fail=0

xcodegen generate --quiet || { echo "xcodegen failed"; exit 1; }

echo "== swift test (DelimeCore)"
swift test --package-path Packages/DelimeCore 2>&1 | tail -n 400 > "$LOG.core"
grep -E "error:|warning:|✘|failed" "$LOG.core" | grep -v "^.*Test run with" | head -40
grep -qE "Test run with .* passed" "$LOG.core" && grep -E "Test run with" "$LOG.core" || { echo "DelimeCore tests FAILED"; fail=1; }
grep -qE "^/.*warning:" "$LOG.core" && { echo "DelimeCore has warnings"; fail=1; }

echo "== app build ($SIM)"
xcodebuild -project Delime.xcodeproj -scheme Delime -destination "platform=iOS Simulator,name=$SIM" \
  -derivedDataPath "$DD" build > "$LOG" 2>&1
grep -E "^/.*(warning|error):" "$LOG" | sort -u | head -60
warnings=$(grep -E "^/.*warning:" "$LOG" | sort -u | wc -l | tr -d ' ')
if grep -q "BUILD SUCCEEDED" "$LOG"; then echo "BUILD SUCCEEDED, $warnings warning(s)"; else echo "BUILD FAILED"; grep -E "error" "$LOG" | head -20; exit 1; fi
[[ "$warnings" == "0" ]] || fail=1

if [[ " $* " != *" --no-app-tests "* ]]; then
  echo "== app tests"
  # Hard cap: xcodebuild can hang after a failing Swift Testing run.
  perl -e 'alarm shift; exec @ARGV' "${DELIME_TEST_TIMEOUT:-420}" \
    xcodebuild -project Delime.xcodeproj -scheme Delime -destination "platform=iOS Simulator,name=$SIM" \
    -derivedDataPath "$DD" -collect-test-diagnostics never test > "$LOG.test" 2>&1
  grep -E "error:|✘" "$LOG.test" | head -40
  grep -E "Test run with|TEST (SUCCEEDED|FAILED)" "$LOG.test" | tail -3
  grep -q "TEST SUCCEEDED" "$LOG.test" || fail=1
fi
if [[ " $* " == *" --release "* ]]; then
  echo "== Release build (generic iOS, no signing)"
  xcodebuild -project Delime.xcodeproj -scheme Delime -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "${DD}-release" CODE_SIGNING_ALLOWED=NO build > "$LOG.release" 2>&1
  grep -E "^/.*(warning|error):" "$LOG.release" | sort -u | head -40
  grep -q "BUILD SUCCEEDED" "$LOG.release" && echo "RELEASE BUILD SUCCEEDED" || { echo "RELEASE BUILD FAILED"; fail=1; }
  grep -qE "^/.*warning:" "$LOG.release" && fail=1
fi
if grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources > /dev/null; then
  echo "Networking code found:"; grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources; fail=1
fi
exit $fail
