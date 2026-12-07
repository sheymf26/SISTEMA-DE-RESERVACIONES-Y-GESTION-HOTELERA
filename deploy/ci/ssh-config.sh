#!/usr/bin/env bash
# Se carga en el mismo paso que utiliza ssh. No imprimir estas variables.
set -euo pipefail
: "${ORACLE_DEPLOY_KEY:?Falta ORACLE_DEPLOY_KEY}"
: "${ORACLE_KNOWN_HOSTS:?Falta ORACLE_KNOWN_HOSTS}"
HOTEL_SSH_DIR=$(mktemp -d)
export HOTEL_SSH_DIR
chmod 700 "$HOTEL_SSH_DIR"
trap 'rm -rf -- "$HOTEL_SSH_DIR"' EXIT
umask 077
printf '%s\n' "$ORACLE_DEPLOY_KEY" > "$HOTEL_SSH_DIR/key"
printf '%s\n' "$ORACLE_KNOWN_HOSTS" > "$HOTEL_SSH_DIR/known_hosts"
unset ORACLE_DEPLOY_KEY ORACLE_KNOWN_HOSTS
ssh-keygen -y -f "$HOTEL_SSH_DIR/key" > /dev/null
HOTEL_SSH=(-i "$HOTEL_SSH_DIR/key" -o IdentitiesOnly=yes -o BatchMode=yes
  -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$HOTEL_SSH_DIR/known_hosts"
  -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)
