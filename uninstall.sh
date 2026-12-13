#!/system/bin/sh
# ChargeGuard — remoção: devolve a carga ao normal
MODDIR=${0%/*}
CG_MODDIR=$MODDIR; export CG_MODDIR
sh "$MODDIR/bin/cgctl" stop >/dev/null 2>&1
sh "$MODDIR/bin/cgctl" restore --quiet >/dev/null 2>&1
rm -f /data/adb/ksu/bin/cg /data/adb/ap/bin/cg /data/adb/magisk/cg
rm -rf /data/adb/chargeguard/state
# configs e logs ficam em /data/adb/chargeguard (apague manualmente se quiser)
