#!/bin/bash
#
# Envia un artefacto de la consola web al servidor y lo activa. Lo usa el workflow;
# no hay nada en el que no se pueda ejecutar desde otra maquina con la misma clave.
#
#   VPS_HOST=... VPS_SSH_KNOWN_HOSTS=... VPS_SSH_PRIVATE_KEY=... \
#     infra/web/ci/deploy-over-ssh.sh ARTEFACTO SHA SHA256
#
# Entra como `rc-web-deploy`, que solo puede ejecutar rc-web-deploy. La identidad del
# servidor sale SOLO de VPS_SSH_KNOWN_HOSTS: si no coincide, no se conecta. Nunca
# imprime la clave.

set -euo pipefail
umask 077

readonly USER_AT=rc-web-deploy
artifact=$1 commit=$2 digest=$3

fail() {
  echo "::error::$*"
  echo "**No desplegado.** $*" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
  exit 1
}

missing=
for name in VPS_HOST VPS_SSH_KNOWN_HOSTS VPS_SSH_PRIVATE_KEY; do
  [ -n "${!name:-}" ] || missing="$missing $name"
done
[ -z "$missing" ] || fail "Falta configurar en GitHub:$missing"

printf '%s  %s\n' "$digest" "$artifact" | sha256sum --check --status ||
  fail 'El artefacto descargado no es el que paso las comprobaciones'

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Un secreto pegado desde Windows puede traer CRLF o venir sin el salto final.
printf '%s\n' "$VPS_SSH_PRIVATE_KEY" | tr -d '\r' >"$work/key"
printf '%s\n' "$VPS_SSH_KNOWN_HOSTS" | tr -d '\r' >"$work/known_hosts"
unset VPS_SSH_PRIVATE_KEY
ssh-keygen -y -P '' -f "$work/key" >/dev/null 2>&1 ||
  fail 'VPS_SSH_PRIVATE_KEY no es una clave privada valida y sin contrasena'
ssh-keygen -F "$VPS_HOST" -f "$work/known_hosts" >/dev/null ||
  fail "VPS_SSH_KNOWN_HOSTS no tiene la clave de $VPS_HOST"

remote() {
  ssh -F /dev/null -i "$work/key" \
    -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes \
    -o StrictHostKeyChecking=yes -o UpdateHostKeys=no \
    -o UserKnownHostsFile="$work/known_hosts" -o GlobalKnownHostsFile=/dev/null \
    -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 \
    "$USER_AT@$VPS_HOST" "$@"
}

remote upload "$commit" "$digest" <"$artifact" ||
  fail 'No se pudo instalar la release: el sitio sigue como estaba'

status=0
remote activate "$commit" </dev/null || status=$?
case $status in
  0) result="**Release activa en el servidor:** \`$commit\`, instalada y comprobada en el VPS. El sitio publico se comprueba en el paso siguiente" ;;
  1) result='**No desplegado.** El sitio sigue como estaba' ;;
  10) result="**Fallo.** \`$commit\` no supero la comprobacion; la version anterior esta activa de nuevo" ;;
  11) result='**Fallo, y la version anterior tampoco supera la comprobacion.** Revisar Nginx en el servidor: `rc-web-deploy status`' ;;
  12) result='**Fallo.** No habia una version anterior a la que volver: no hay nada publicado' ;;
  # El servidor termina por su cuenta, rollback incluido: hay que preguntarle.
  255) result='**Resultado desconocido:** se corto la conexion. En el servidor: `rc-web-deploy status`' ;;
  *) result="**Fallo inesperado** ($status)" ;;
esac
echo "$result" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
[ $status = 0 ] || echo "::error::$result"
exit $status
