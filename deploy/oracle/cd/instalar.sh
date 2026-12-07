#!/bin/sh
# Instalación única con la cuenta administrativa, no mediante la clave de Actions.
set -eu
[ "$(id -u)" -eq 0 ] || { echo 'Ejecutar con sudo'; exit 1; }
cd "$(dirname "$0")"
key=${1:?Indicar ruta de la clave PUBLICA dedicada}
ssh-keygen -lf "$key" >/dev/null
grep -q '^ssh-ed25519 ' "$key"
id hotel-deploy >/dev/null 2>&1 || useradd --create-home --shell /bin/sh hotel-deploy
install -d -m 755 /usr/local/lib/hotel-api-cd
install -o root -g root -m 755 ssh-entry.py /usr/local/lib/hotel-api-cd/ssh-entry
install -o root -g root -m 755 hotel-api-cd.py /usr/local/sbin/hotel-api-cd
install -d -o root -g root -m 700 /var/lib/hotel-api/cd
# Baseline ya migrada y verificada antes de este trabajo. Nunca avanzar al desplegar.
if [ ! -e /var/lib/hotel-api/cd/esquema-verificado.txt ]; then
  printf '11\n' > /var/lib/hotel-api/cd/esquema-verificado.txt
  chmod 600 /var/lib/hotel-api/cd/esquema-verificado.txt
fi
install -d -o root -g root -m 755 /home/hotel-deploy/.ssh
# La cuenta no puede reemplazar el forced command ni sus claves autorizadas.
printf 'restrict,command="/usr/local/lib/hotel-api-cd/ssh-entry" %s\n' "$(cat "$key")" > /home/hotel-deploy/.ssh/authorized_keys
chown root:root /home/hotel-deploy /home/hotel-deploy/.ssh/authorized_keys
chmod 755 /home/hotel-deploy
chmod 644 /home/hotel-deploy/.ssh/authorized_keys
printf '%s\n' 'hotel-deploy ALL=(root) NOPASSWD: /usr/local/sbin/hotel-api-cd' > /etc/sudoers.d/hotel-api-cd
chmod 440 /etc/sudoers.d/hotel-api-cd
visudo -cf /etc/sudoers.d/hotel-api-cd
echo 'Entrada de despliegue instalada; no se detuvo ni modificó el backend.'
