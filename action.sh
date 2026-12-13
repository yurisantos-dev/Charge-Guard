#!/system/bin/sh
# Botão "Ação" do gerenciador: mostra o status e o fim do log
MODDIR=${0%/*}
CG_MODDIR=$MODDIR; export CG_MODDIR
sh "$MODDIR/bin/cgctl" status
echo
echo "--- últimas linhas do log ---"
sh "$MODDIR/bin/cgctl" log 8
