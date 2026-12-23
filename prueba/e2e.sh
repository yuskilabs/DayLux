#!/bin/bash
# Actualización de verdad: DayLux 2.0.0 en Aplicaciones se actualiza desde un servidor local.
set -u
W=$(mktemp -d); mkdir -p "$W/src" "$W/srv"
cp -R . "$W/src/"; cd "$W/src"
sed -i '' 's/arm64-apple/x86_64-apple/' build.sh
sed -i '' 's#https://raw.githubusercontent.com/yuskilabs/DayLux/app/#http://localhost:8123/#' Sources/Updater.swift
sed -i '' 's#DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.checkIfDue(6 \* 3600) }#DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.check(); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.install() } }#' Sources/Updater.swift
grep -q 'self.install() } }' Sources/Updater.swift || exit 1
P=/usr/libexec/PlistBuddy
$P -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" Info.plist
mk() { $P -c "Set :CFBundleShortVersionString $1" Info.plist; SIGN_IDENTITY="$2" bash build.sh >/dev/null 2>&1 || exit 1; }
mk 2.9.0 "$SIGN_IDENTITY"; (cd build && ditto -c -k --keepParent DayLux.app "$W/srv/DayLux_v2.9.0.zip")
mk 2.9.1 ""; (cd build && ditto -c -k --keepParent DayLux.app "$W/srv/DayLux_v2.9.1.zip")
mk 2.0.0 "$SIGN_IDENTITY"
# Como en el Mac de Alejandro: sin confiar en el certificado.
sudo security remove-trusted-cert -d "$RUNNER_TEMP/firma.cer.pem"; security delete-keychain "$RUNNER_TEMP/firma.keychain-db"
(cd "$W/srv" && python3 -m http.server 8123 >/dev/null 2>&1 &)
L=~/Library/Logs/DayLux.log
try() { # versión publicada, versión que debe quedar
  pkill -x DayLux; sleep 1; rm -rf /Applications/DayLux.app; ditto build/DayLux.app /Applications/DayLux.app
  echo "DayLux v$1 · commit abc1234 · hoy" > "$W/srv/VERSION.txt"; rm -f $L
  open /Applications/DayLux.app; sleep 14
  V=$($P -c "Print :CFBundleShortVersionString" /Applications/DayLux.app/Contents/Info.plist)
  grep -E "actualización|arrancando" $L
  N=$(pgrep -x DayLux | wc -l | tr -d ' ')
  [ "$V" = "$2" ] && [ "$N" = 1 ] && echo "OK   publicada $1: queda $V, $N proceso" || { echo "FALLO publicada $1: queda $V, $N procesos"; R=1; }
}
R=0
try 2.9.1 2.0.0      # firmada por otro: se rechaza
try 2.0.0 2.0.0      # la misma: nada
try 2.9.0 2.9.0      # buena: se instala y arranca
find "$TMPDIR" /Applications -maxdepth 3 \( -name "anterior.app" -o -name "DayLux.zip" \) 2>/dev/null | grep . && { echo "FALLO restos"; R=1; } || echo "OK   sin restos"
xattr /Applications/DayLux.app; pkill -x DayLux; exit $R
