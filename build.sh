#!/bin/bash
# Compila BrilloSolar.app. Requiere las Command Line Tools de Xcode (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

if [ "$(uname -m)" != "arm64" ]; then
  echo "Esta versión es para Macs con Apple Silicon (M1/M2/M3/M4)."
  exit 1
fi

APP="build/BrilloSolar.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -parse-as-library \
  -target arm64-apple-macos13.0 \
  -import-objc-header Sources/Bridging.h \
  -framework IOKit -framework CoreLocation -framework ServiceManagement \
  -framework SwiftUI -framework AppKit \
  Sources/*.swift \
  -o "$APP/Contents/MacOS/BrilloSolar"

cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp assets/banner-claro.png assets/banner-oscuro.png "$APP/Contents/Resources/"
# Firma: con el certificado estable si está disponible (SIGN_IDENTITY), si no, ad hoc.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.yuskilabs.brillosolar "$APP"
else
  codesign --force --sign - "$APP"
fi

echo ""
echo "Listo: $APP"
echo "Prueba rápida de DDC:  $APP/Contents/MacOS/BrilloSolar --probe"
echo "Instalar:              cp -R $APP /Applications/ && open /Applications/BrilloSolar.app"
