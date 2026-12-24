#!/bin/bash
# Confere se um app está protegido contra código de fora e se declara só o que se espera.
# Uso: conferir.sh <app> [declarações em JSON]
set -euo pipefail
marcas=$(codesign -dv "$1" 2>&1 | sed -n 's/.*flags=[^(]*(\(.*\)) .*/\1/p')
case $marcas in
*library-validation,runtime) ;;
*) echo "FALHOU: $1 está sem a proteção: $marcas" && exit 1 ;;
esac
declarou=$(codesign -d --entitlements - --xml "$1" 2>/dev/null)
[ -z "$declarou" ] || declarou=$(plutil -convert json -o - - <<<"$declarou")
[ "$declarou" = "${2:-}" ] || { echo "FALHOU: $1 declara outra coisa: ${declarou:-nada}" && exit 1; }
echo "ok: $1 está protegido e declara ${declarou:-nada}"
