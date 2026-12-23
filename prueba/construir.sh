#!/bin/bash
# Una sola compilación (Intel); de ella salen las tres versiones, cada una con su firma.
set -eu
W="$RUNNER_TEMP/src"; O="$PWD/paquetes"; mkdir -p "$W" "$O"; cp -R . "$W/"; cd "$W"
sed -i '' 's/arm64-apple/x86_64-apple/' build.sh
sed -i '' 's#https://raw.githubusercontent.com/yuskilabs/DayLux/app/#http://localhost:8123/#' Sources/Updater.swift
sed -i '' 's#DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.checkIfDue(6 \* 3600) }#DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.check(); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.install() } }#' Sources/Updater.swift
grep -q 'self.install() } }' Sources/Updater.swift
P=/usr/libexec/PlistBuddy
$P -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" Info.plist
bash build.sh
for x in "2.0.0 $SIGN_IDENTITY" "2.9.0 $SIGN_IDENTITY" "2.9.1 -"; do set -- $x
  $P -c "Set :CFBundleShortVersionString $1" build/DayLux.app/Contents/Info.plist
  codesign --force --sign "$2" --identifier com.yuskilabs.daylux build/DayLux.app
  (cd build && ditto -c -k --keepParent DayLux.app "$O/DayLux_v$1.zip")
done
