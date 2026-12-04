#!/usr/bin/env bash
# Hace N peticiones al proxy y cuenta qué réplica respondió cada una.
# Sirve para demostrar que el balanceo reparte entre todas las instancias.
#   ./distribucion.sh 192.168.1.10 30
set -euo pipefail

HOST="${1:?Uso: $0 <IP[:puerto]> [peticiones]}"
N="${2:-30}"

echo "== $N peticiones a http://$HOST/api"
for _ in $(seq "$N"); do
  R="$(curl -s "http://$HOST/api")"
  INST="$(grep -o '"contenedor": "[^"]*"' <<<"$R" | cut -d'"' -f4 || true)"
  [ -n "$INST" ] || INST="$(grep -o '"instancia": "[^"]*"' <<<"$R" | cut -d'"' -f4 || true)"
  NODO="$(grep -o '"nodo": "[^"]*"' <<<"$R" | cut -d'"' -f4 || true)"
  echo "$INST ($NODO)"
done | sort | uniq -c | sort -rn | awk '{printf "  %4d peticiones -> %s %s\n", $1, $2, $3}'
