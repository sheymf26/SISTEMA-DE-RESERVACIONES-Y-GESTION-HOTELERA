#!/bin/sh
# Instalación administrativa FUTURA; no activa mantenimiento ni reinicia contenedores/Caddy.
set -eu
[ "$(id -u)" -eq 0 ] || { echo 'Requiere sudo administrativo'; exit 1; }
cd "$(dirname "$0")"
test -f /usr/local/sbin/hotel-api-cd
test -f /etc/caddy/Caddyfile
test ! -L /etc/caddy/Caddyfile
test ! -e /var/lib/hotel-api/cd/active.json
test ! -e /var/lib/hotel-api/cd/mantenimiento.json
python3 - <<'PY'
from pathlib import Path
expected=Path('../Caddyfile').read_text()
actual=Path('/etc/caddy/Caddyfile').read_text()
if actual!=expected:
    raise SystemExit('Caddy tiene cambios ajenos al baseline: revisar sin sobrescribirlos')
PY
caddy validate --config Caddyfile.mantenimiento --adapter caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
install -d -o root -g root -m 755 /usr/local/lib/hotel-api-cd
backup=$(mktemp /var/lib/hotel-api/cd/desplegador-antes-mantenimiento.XXXXXX)
cp -p /usr/local/sbin/hotel-api-cd "$backup"
if [ ! -e /usr/local/lib/hotel-api-cd/Caddyfile.abierto ]; then
    install -o root -g root -m 600 /etc/caddy/Caddyfile /usr/local/lib/hotel-api-cd/Caddyfile.abierto
else
    cmp /etc/caddy/Caddyfile /usr/local/lib/hotel-api-cd/Caddyfile.abierto
fi
install -o root -g root -m 600 Caddyfile.mantenimiento /usr/local/lib/hotel-api-cd/Caddyfile.mantenimiento
install -o root -g root -m 755 hotel-api-cd.py /usr/local/sbin/hotel-api-cd
install -o root -g root -m 755 hotel-api-mantenimiento.py /usr/local/sbin/hotel-api-mantenimiento
printf 'Herramientas instaladas sin activar mantenimiento. Respaldo: %s\n' "$backup"
