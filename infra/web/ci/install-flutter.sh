#!/bin/bash
#
# Instala el SDK oficial de Flutter para Linux x64, en una version fija y con su
# SHA-256 comprobado antes de extraerlo. Nunca ejecuta `flutter upgrade`.
#
#   [FLUTTER_TAR_SHA256=...] infra/web/ci/install-flutter.sh VERSION SHA256 DESTINO [CACHE]
#
# El SHA-256 es el que publica Google en releases_linux.json para esa version: el del
# archivo .tar.xz.
#
# CACHE guarda el SDK entre ejecuciones, y se vuelve a comprobar cada vez, venga de
# donde venga:
#   * sin FLUTTER_TAR_SHA256, el .tar.xz, contra el SHA-256 de Google;
#   * con FLUTTER_TAR_SHA256, el .tar ya descomprimido, contra ese otro SHA-256. Se
#     extrae sin xz, que en un solo hilo se lleva casi todo el tiempo de instalar.
#
# FLUTTER_TAR_SHA256 es el SHA-256 de `xz -dc` sobre el archivo oficial. Cuando hay
# que crear el .tar, sale de un .tar.xz ya comprobado: si no da ese SHA-256, el
# script se para y dice cual da (asi se obtiene al cambiar de version).

set -euo pipefail
umask 022

die() { echo "install-flutter: $*" >&2; exit 1; }

version=${1:?falta la version}
digest=${2:?falta el SHA-256}
dest=${3:?falta el directorio de destino}
cache=${4:-}
tar_digest=${FLUTTER_TAR_SHA256:-}

[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version no valida: $version"
[[ $digest =~ ^[0-9a-f]{64}$ ]] || die 'el SHA-256 tiene que ser de 64 caracteres hexadecimales'
[ -z "$tar_digest" ] || [[ $tar_digest =~ ^[0-9a-f]{64}$ ]] ||
  die 'FLUTTER_TAR_SHA256 tiene que ser de 64 caracteres hexadecimales'
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || die 'solo para Linux x64'

archive=flutter_linux_${version}-stable.tar.xz
tarball=flutter_linux_${version}-stable.tar
url=https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/$archive
if [ -z "$cache" ]; then
  cache=$(mktemp -d)
  trap 'rm -rf "$cache"' EXIT
fi
mkdir -p "$cache"

matches() { printf '%s  %s\n' "$1" "$2" | sha256sum --check --status; }

# Deja en la cache el .tar.xz de Google, comprobado.
fetch_archive() {
  if [ -f "$cache/$archive" ] && matches "$digest" "$cache/$archive"; then
    echo "SDK $version de la cache, con el SHA-256 esperado"
    return
  fi
  rm -f "$cache/$archive"
  echo "Descargando $url"
  curl -fsSL --retry 3 --proto '=https' --tlsv1.2 -o "$cache/$archive.part" "$url"
  mv "$cache/$archive.part" "$cache/$archive"
  matches "$digest" "$cache/$archive" || { rm -f "$cache/$archive"; die "el SDK descargado no tiene el SHA-256 $digest"; }
  echo "SDK $version descargado, con el SHA-256 esperado"
}

if [ -z "$tar_digest" ]; then
  fetch_archive
  source=$cache/$archive
  decompress=J
elif [ -f "$cache/$tarball" ] && matches "$tar_digest" "$cache/$tarball"; then
  echo "SDK $version de la cache, ya descomprimido, con el SHA-256 esperado del .tar"
  source=$cache/$tarball
  decompress=
else
  # Un .tar con otro contenido no se usa nunca.
  rm -f "$cache/$tarball"
  fetch_archive
  xz -dc "$cache/$archive" >"$cache/$tarball.part"
  got=$(sha256sum "$cache/$tarball.part" | cut -d' ' -f1)
  if [ "$got" != "$tar_digest" ]; then
    rm -f "$cache/$tarball.part"
    die "el .tar del SDK comprobado tiene el SHA-256 $got, no el de FLUTTER_TAR_SHA256 ($tar_digest)"
  fi
  mv "$cache/$tarball.part" "$cache/$tarball"
  # La cache guarda una sola forma del SDK.
  rm -f "$cache/$archive"
  echo "SDK $version descomprimido, con el SHA-256 esperado del .tar"
  source=$cache/$tarball
  decompress=
fi

rm -rf "$dest"
mkdir -p "$dest"
tar "-x${decompress}f" "$source" -C "$dest" --strip-components=1 --no-same-owner

export PATH=$dest/bin:$PATH
# Ni analiticas ni mensajes de bienvenida en los logs.
flutter --disable-analytics >/dev/null
dart --disable-analytics >/dev/null

installed=$(flutter --version --machine | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')
[ "$installed" = "$version" ] || die "se esperaba Flutter $version y hay '$installed'"
flutter --version
