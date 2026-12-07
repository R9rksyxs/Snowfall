#!/usr/bin/env bash
# Builds Snowfall.app (universal arm64 + x86_64) and packs it into build/Snowfall.dmg.
# Requires macOS with Xcode command line tools.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Snowfall"
VERSION="${VERSION:-1.0.0}"
OUT="build"
APP="$OUT/$APP_NAME.app"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> Compiling (release, universal)"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> Assembling $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose=2 "$APP"

echo "==> Creating DMG"
STAGE="$OUT/dmg-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/LEEME.txt" <<'EOF'
Snowfall
========
1. Arrastra Snowfall a la carpeta Aplicaciones.
2. La primera vez: clic derecho sobre Snowfall > Abrir > Abrir.
   (La app no esta notarizada por Apple. Si macOS la bloquea:
   Ajustes del Sistema > Privacidad y seguridad > "Abrir igualmente".)
3. Aparecera un copo de nieve en la barra de menus: desde ahi se configura todo.
EOF

hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$OUT/$APP_NAME.dmg"
rm -rf "$STAGE"

echo "==> Done: $OUT/$APP_NAME.dmg"
lipo -info "$APP/Contents/MacOS/$APP_NAME" || true
ls -lh "$OUT/$APP_NAME.dmg"
