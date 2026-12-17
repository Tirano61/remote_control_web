#!/bin/bash
#
# Prepara el servidor para recibir despliegues de la consola web. Como root, en
# Ubuntu 24.04, una vez. Se puede repetir: tambien sirve para actualizar el comando de
# despliegue o cambiar la clave.
#
#   infra/web/setup-vps.sh CLAVE_PUBLICA
#
# CLAVE_PUBLICA es la de GitHub Actions -> servidor (.pub) del repositorio web.
# Exclusiva: ni la del backend ni una que abra root.
#
# Crea el usuario `rc-web-deploy`, sus directorios y el comando `rc-web-deploy`. NO
# instala Flutter, Dart ni Node, NO crea servicios, NO da sudo, y NO toca Nginx, el
# backend, coturn, Docker, el cortafuegos, el DNS ni la configuracion de SSH.

set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 022

HERE=$(cd "$(dirname "$0")" && pwd)
readonly HERE
readonly DEPLOY_USER=rc-web-deploy
readonly DEPLOY_HOME=/var/lib/rc-web-deploy
readonly NGINX_GROUP=www-data
readonly BASE=/opt/teamviewer-propio/web
readonly COMMAND=/usr/local/sbin/rc-web-deploy
# Claves que nunca pueden ser tambien la de este repositorio.
readonly OTHER_KEYS=(/var/lib/rc-backend-deploy/.ssh/authorized_keys /root/.ssh/authorized_keys)

die() { echo "setup-vps: $*" >&2; exit 1; }
warn() { echo "AVISO: $*" >&2; }

# --- Comprobaciones, antes de cambiar nada -----------------------------------

[ "$(id -u)" = 0 ] || die 'hay que ejecutarlo como root'
key_file=${1:?falta el fichero de la clave publica de GitHub Actions}

for tool in bash tar gzip sha256sum flock logger runuser curl find stat ssh-keygen useradd; do
  command -v "$tool" >/dev/null || die "falta $tool"
done

grep -q 'PRIVATE KEY' "$key_file" && die "$key_file es la clave PRIVADA; hace falta la .pub"
[ "$(grep -c . "$key_file")" = 1 ] && ssh-keygen -lf "$key_file" >/dev/null ||
  die "$key_file no contiene exactamente una clave publica"
key=$(tr -d '\r\n' <"$key_file")
read -r _ blob _ <<<"$key"
for other in "${OTHER_KEYS[@]}"; do
  [ -f "$other" ] && grep -qF -- "$blob" "$other" &&
    die "esa clave ya esta en $other: el repositorio web necesita una propia"
done

getent group "$NGINX_GROUP" >/dev/null || die "no existe el grupo $NGINX_GROUP (el de Nginx)"
if id "$DEPLOY_USER" >/dev/null 2>&1; then
  [ "$(getent passwd "$DEPLOY_USER" | cut -d: -f6)" = "$DEPLOY_HOME" ] ||
    die "ya existe un usuario $DEPLOY_USER que no creo este script: no se toca"
  groups=$(id -nG "$DEPLOY_USER")
  [ "$groups" = "$DEPLOY_USER" ] ||
    die "$DEPLOY_USER pertenece a otros grupos ($groups): quitarselos antes de seguir"
fi
if [ -e "$BASE/current" ] && [ ! -L "$BASE/current" ]; then
  die "$BASE/current existe y no es un enlace: no se toca"
fi

# --- Usuario -----------------------------------------------------------------

# Recibe los despliegues. sshd ejecuta `command=` con la shell del usuario, asi que
# necesita una real; lo que no tiene es forma de elegir que ejecutar. `*`: ninguna
# contrasena sirve. Ningun grupo mas que el suyo: ni sudo, ni docker, ni www-data.
id "$DEPLOY_USER" >/dev/null 2>&1 ||
  useradd --system --user-group --no-create-home --home-dir "$DEPLOY_HOME" \
    --shell /bin/sh --password '*' "$DEPLOY_USER"

# Su directorio y su authorized_keys son de root: no puede ampliar sus permisos.
install -d -o root -g root -m 0755 "$DEPLOY_HOME" "$DEPLOY_HOME/.ssh"
authorized=$(mktemp)
printf 'restrict,command="%s --ssh" %s\n' "$COMMAND" "$key" >"$authorized"
install -o root -g root -m 0644 "$authorized" "$DEPLOY_HOME/.ssh/authorized_keys"
rm -f "$authorized"

# --- Directorios -------------------------------------------------------------

install -d -o root -g root -m 0755 /opt/teamviewer-propio
# Nginx entra por su grupo; el resto de usuarios (el backend incluido) no.
install -d -o "$DEPLOY_USER" -g "$NGINX_GROUP" -m 0750 "$BASE"
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0755 "$BASE/releases"
# Historial, cerrojo y releases comprobadas: Nginx no los necesita.
install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0750 "$BASE/shared" "$BASE/shared/verified"

# --- Comando -----------------------------------------------------------------

bash -n "$HERE/bin/rc-web-deploy" || die 'rc-web-deploy no es un script valido'
install -o root -g root -m 0755 "$HERE/bin/rc-web-deploy" "$COMMAND"

# --- Avisos ------------------------------------------------------------------

# Solo se mira: la configuracion de SSH y la de Nginx son del administrador.
if sshd=$(sshd -T -C "user=$DEPLOY_USER,host=localhost,addr=127.0.0.1" 2>/dev/null); then
  grep -qx 'pubkeyauthentication yes' <<<"$sshd" || warn 'sshd no admite claves publicas'
  while read -r line; do
    warn "sshd limita quien entra y puede dejar fuera a $DEPLOY_USER: $line"
  done < <(grep -E '^(allow|deny)(users|groups) ' <<<"$sshd" || :)
fi
if [ -n "$(sudo -n -l -U "$DEPLOY_USER" 2>/dev/null | grep -E '^\s+\(' || :)" ]; then
  warn "$DEPLOY_USER tiene reglas de sudo y no deberia: revisar /etc/sudoers.d"
fi
if ! command -v nginx >/dev/null; then
  warn 'Nginx no esta instalado: las releases se instalaran, pero nadie las servira'
elif ! grep -Rqs "$BASE/current" /etc/nginx/sites-enabled /etc/nginx/conf.d; then
  warn "Nginx todavia no sirve $BASE/current: ver docs/GITHUB_ACTIONS_DEPLOYMENT.md (Nginx)"
fi

cat <<TXT

Preparado. No se ha publicado nada.
  Releases:  $BASE/releases
  Activa:    $BASE/current (cuando exista)
  Estado:    rc-web-deploy status
  Historial: $BASE/shared/deployments.log y journalctl -t rc-web-deploy
TXT
