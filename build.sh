#!/bin/bash
# Compila DayLux.app. Requiere las Command Line Tools de Xcode (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

if [ "$(uname -m)" != "arm64" ]; then
  echo "Esta versión es para Macs con Apple Silicon (M1/M2/M3/M4)."
  exit 1
fi

APP="build/DayLux.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -parse-as-library \
  -target arm64-apple-macos13.0 \
  -import-objc-header Sources/Bridging.h \
  -framework IOKit -framework CoreLocation -framework ServiceManagement \
  -framework SwiftUI -framework AppKit \
  Sources/*.swift \
  -o "$APP/Contents/MacOS/DayLux"

cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp assets/banner-claro.png assets/banner-oscuro.png assets/yuskilabs-claro.svg assets/yuskilabs-oscuro.svg "$APP/Contents/Resources/"
# Icono con versión clara y oscura (formato Icon Composer). Necesita Xcode (actool);
# si no está, se queda el AppIcon.icns de siempre.
if xcrun --find actool >/dev/null 2>&1; then
  if xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" \
      --app-icon AppIcon --platform macosx --target-device mac \
      --minimum-deployment-target 13.0 --output-partial-info-plist build/icon-partial.plist \
      --output-format human-readable-text --notices --warnings --errors; then
    echo "Icono claro/oscuro compilado (Assets.car)"
  else
    echo "AVISO: actool falló; se usa solo AppIcon.icns"
  fi
fi
# Firma: con el certificado estable si está disponible (SIGN_IDENTITY), si no, ad hoc.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.yuskilabs.daylux "$APP"
else
  codesign --force --sign - "$APP"
fi

echo ""
echo "Listo: $APP"
echo "Prueba rápida de DDC:  $APP/Contents/MacOS/DayLux --probe"
echo "Instalar:              cp -R $APP /Applications/ && open /Applications/DayLux.app"
