#!/bin/sh
# ChargeGuard — empacota o módulo em build/chargeguard-<versão>.zip (versão do module.prop)
# Requer: zip  (module.prop precisa ficar na raiz do zip)
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
VERSION=$(sed -n 's/^version=//p' "$ROOT/module.prop" | head -n 1)
[ -n "$VERSION" ] || VERSION=v1.0.1
OUT="$ROOT/build"
ZIP="$OUT/chargeguard-$VERSION.zip"
mkdir -p "$OUT"
rm -f "$ZIP"
cd "$ROOT"
# o zip do módulo não inclui docs/ (os prints ficam só no README do GitHub)
zip -r "$ZIP" \
  META-INF README.md action.sh bin customize.sh defaults lib module.prop \
  service.sh tests uninstall.sh webroot
echo "OK: $ZIP"
