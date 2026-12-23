#!/bin/bash
# DayLux 2.0.0 en Aplicaciones se actualiza desde un servidor local. Esta máquina no conoce el certificado, como el Mac de Alejandro.
set -u
cd paquetes; P=/usr/libexec/PlistBuddy; L=~/Library/Logs/DayLux.log; R=0
nohup python3 -m http.server 8123 </dev/null >/dev/null 2>&1 & S=$!
echo prueba > VERSION.txt; for i in $(seq 40); do curl -s -m 2 http://localhost:8123/VERSION.txt && break; sleep 0.5; done
ver() { $P -c "Print :CFBundleShortVersionString" /Applications/DayLux.app/Contents/Info.plist; }
try() { # versión publicada, versión que debe quedar, línea del registro que marca el final
  pkill -x DayLux; sleep 1; rm -rf /Applications/DayLux.app; ditto -x -k DayLux_v2.0.0.zip /Applications
  echo "DayLux v$1 · commit abc1234 · hoy" > VERSION.txt; rm -f $L
  open /Applications/DayLux.app
  for i in $(seq 15); do sleep 1; grep -q "$3" $L 2>/dev/null && break; done; sleep 3
  cat $L
  N=$(pgrep -x DayLux | wc -l | tr -d ' ')
  if [ "$(ver)" = "$2" ] && [ "$N" = 1 ]; then echo "OK   publicada $1: queda $(ver), $N proceso"; else echo "FALLO publicada $1: queda $(ver), $N procesos"; R=1; fi
}
try 2.9.1 2.0.0 "firma de Yuskilabs"     # firmada por otro: se rechaza
grep -q "firma de Yuskilabs" $L && echo "OK   rechazada por la firma" || { echo "FALLO no consta el rechazo"; R=1; }
try 2.0.0 2.0.0 "no debe aparecer"       # la misma: nada
try 2.9.0 2.9.0 "DayLux 2.9.0 arrancando"
if find "$TMPDIR" /Applications -maxdepth 3 \( -name anterior.app -o -name DayLux.zip \) 2>/dev/null | grep .; then echo "FALLO restos"; R=1; else echo "OK   sin restos"; fi
pkill -x DayLux; kill $S; exit $R
