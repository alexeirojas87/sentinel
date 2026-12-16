#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/bundle.sh

DIST="dist"
DMG="$DIST/TempSentinel.dmg"
mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "TempSentinel.app" "$STAGE/TempSentinel.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/LEEME.txt" <<'TXT'
TempSentinel
============

1. Arrastra TempSentinel.app a la carpeta Applications.
2. Abrilo una vez desde Aplicaciones. Como la app no está notarizada por Apple,
   macOS puede decir "no se puede verificar" o "desarrollador no identificado".
   - macOS 14 o anterior: clic derecho sobre la app > Abrir > Abrir.
   - macOS 15 o posterior: Ajustes del Sistema > Privacidad y seguridad >
     "Abrir de todos modos" (abajo, en Seguridad).
3. El dron aparece arriba a la derecha de la pantalla y un icono en la barra
   de menús. Clic derecho en el dron: Analizar el disco, Ocultar en la barra, Salir.

La app lee la temperatura del SoC (SMC), analiza procesos y disco, y puede
matar procesos o mover archivos a la papelera siempre pidiendo confirmación.
TXT

hdiutil create -volname "TempSentinel" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "Created $DMG ($(du -h "$DMG" | awk '{print $1}'))"
