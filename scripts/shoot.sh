#!/bin/zsh
# Screenshot one screen in light, dark and AX5 with demo data.
# Usage: scripts/shoot.sh <name> [route] [extra launch args...]   (build first with scripts/check.sh)
# Example: scripts/shoot.sh settle settle
# Writes screenshots/<name>-light.png, -dark.png, -ax5.png. Routes: see Delime/App/AppRoute.swift.
set -euo pipefail
cd "${0:A:h}/.."
SIM="${DELIME_SIM:-iPhone 17}"
DD="${DELIME_DD:-build/DerivedData}"
APP="$DD/Build/Products/Debug-iphonesimulator/Delime.app"
name=$1; route=${2:-trips}; shift $(( $# < 2 ? $# : 2 ))
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b > /dev/null
xcrun simctl install "$SIM" "$APP"
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
mkdir -p screenshots
for mode in ${=DELIME_SHOT_MODES:-light dark ax5}; do
  case $mode in
    light) xcrun simctl ui "$SIM" appearance light; xcrun simctl ui "$SIM" content_size large ;;
    dark)  xcrun simctl ui "$SIM" appearance dark;  xcrun simctl ui "$SIM" content_size large ;;
    ax5)   xcrun simctl ui "$SIM" appearance light; xcrun simctl ui "$SIM" content_size accessibility-extra-extra-extra-large ;;
  esac
  sleep 1 # let the appearance and text size settle before launching
  xcrun simctl terminate "$SIM" dev.zimbakov.delime 2> /dev/null || true
  xcrun simctl launch "$SIM" dev.zimbakov.delime -DelimeDemoData YES -DelimeSkipLock YES -DelimeRoute "$route" "$@" > /dev/null
  sleep "${DELIME_SHOT_DELAY:-3}"
  xcrun simctl io "$SIM" screenshot "screenshots/$name-$mode.png" > /dev/null
  echo "screenshots/$name-$mode.png"
done
xcrun simctl ui "$SIM" appearance light
xcrun simctl ui "$SIM" content_size large
