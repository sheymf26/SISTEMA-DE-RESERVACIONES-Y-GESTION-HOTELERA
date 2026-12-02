#!/bin/sh
set -eu
[ "$(id -u)" -eq 0 ] || { echo "Ejecutar con sudo."; exit 1; }
image=${1:?Indicar hotel-api:oracle-x64 o hotel-api:oracle-arm64}
case "$image" in
    hotel-api:oracle-x64|hotel-api:oracle-arm64) ;;
    *) echo "Imagen no admitida por este script de pruebas."; exit 1 ;;
esac
case "$(uname -m)" in
    x86_64) expected=amd64 ;;
    aarch64) expected=arm64 ;;
    *) echo "Arquitectura no preparada."; exit 1 ;;
esac
[ "$(docker image inspect --format '{{.Architecture}}' "$image")" = "$expected" ] ||
    { echo "La imagen no coincide con la arquitectura del servidor."; exit 1; }
envfile=/etc/hotel-api/backend.env
[ -f "$envfile" ] || { echo "Falta la configuración privada del servidor."; exit 1; }
[ "$(stat -c '%a' "$envfile")" = 600 ] || { echo "El archivo privado requiere modo 600."; exit 1; }
[ "$(stat -c '%u' "$envfile")" = 0 ] || { echo "El archivo privado debe pertenecer a root."; exit 1; }
grep -qx 'ConnectionStrings__HotelDB=' "$envfile" ||
    { echo "Este arranque de pruebas exige SQL vacío."; exit 1; }
grep -qx 'Mantenimiento__Habilitado=false' "$envfile" ||
    { echo "El mantenimiento debe estar deshabilitado durante esta prueba."; exit 1; }
if docker container inspect hotel-api >/dev/null 2>&1; then
    echo "El contenedor ya existe. No se sustituyó ni se reinició."
    exit 0
fi
available=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo)
[ "$available" -ge 250000 ] || { echo "Memoria disponible insuficiente."; exit 1; }
docker run -d --name hotel-api --restart unless-stopped \
    --publish 127.0.0.1:8080:8080 \
    --memory 384m --memory-swap 384m --cpus 0.5 --pids-limit 128 \
    --user 1654:1654 --read-only --cap-drop ALL --security-opt no-new-privileges:true \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    --mount type=bind,src=/var/lib/hotel-api/data,dst=/data \
    --env-file "$envfile" --log-driver local --log-opt max-size=5m --log-opt max-file=3 \
    "$image"
