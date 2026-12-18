#!/system/bin/sh
# ChargeGuard — remoção: devolve a carga ao normal
MODDIR=${0%/*}
CG_MODDIR=$MODDIR; export CG_MODDIR
. "$MODDIR/lib/cg-common.sh"
sh "$MODDIR/bin/cgctl" stop >/dev/null 2>&1
sh "$MODDIR/bin/cgctl" restore --quiet >/dev/null 2>&1
# devolve o Phantom Process Killer ao valor original (agora ou no próximo boot)
cg_phantom_restore
rm -f /data/adb/ksu/bin/cg /data/adb/ap/bin/cg /data/adb/magisk/cg
rm -rf /data/adb/chargeguard/state
# configs e logs ficam em /data/adb/chargeguard (apague manualmente se quiser)
