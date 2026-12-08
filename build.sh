#!/bin/zsh
# Compila "Grabador de Audio.app" sin necesidad de Xcode (solo Command Line Tools).
#   ./build.sh            → binario para la arquitectura de esta Mac
#   ./build.sh universal  → binario universal (Apple Silicon + Intel) y build/Grabador-de-Audio.zip
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Grabador de Audio.app"
BIN="$APP/Contents/MacOS/GrabadorAudio"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() {
  swiftc -O -swift-version 5 -target "$1-apple-macos14.4" -parse-as-library Sources/*.swift -o "$2"
}

if [[ "${1:-}" == "universal" ]]; then
  compile arm64 build/GrabadorAudio-arm64
  compile x86_64 build/GrabadorAudio-x86_64
  lipo -create build/GrabadorAudio-arm64 build/GrabadorAudio-x86_64 -output "$BIN"
  rm build/GrabadorAudio-arm64 build/GrabadorAudio-x86_64
else
  compile "$(uname -m)" "$BIN"
fi

cp Info.plist "$APP/Contents/Info.plist"
[[ -f AppIcon.icns ]] && cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"

if [[ "${1:-}" == "universal" ]]; then
  rm -f build/Grabador-de-Audio.zip
  ditto -c -k --keepParent "$APP" build/Grabador-de-Audio.zip
  echo "Listo: build/Grabador-de-Audio.zip"
fi
echo "Listo: $APP"
