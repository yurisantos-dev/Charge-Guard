#!/bin/sh
# ChargeGuard — empacota o módulo em build/chargeguard-v1.0.zip
# Requer: zip  (module.prop precisa ficar na raiz do zip)
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
VERSION=v1.0
OUT="$ROOT/build"
ZIP="$OUT/chargeguard-$VERSION.zip"
mkdir -p "$OUT"
rm -f "$ZIP"
cd "$ROOT"
zip -r "$ZIP" \
  META-INF README.md action.sh bin customize.sh defaults lib module.prop \
  service.sh tests uninstall.sh webroot
echo "OK: $ZIP"
