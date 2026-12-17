#!/bin/bash
#
# Instala el SDK oficial de Flutter para Linux x64, en una version fija y con su
# SHA-256 comprobado antes de extraerlo. Nunca ejecuta `flutter upgrade`.
#
#   infra/web/ci/install-flutter.sh VERSION SHA256 DESTINO [CACHE]
#
# El SHA-256 es el que publica Google en releases_linux.json para esa version.
# CACHE guarda el archivo descargado entre ejecuciones; se vuelve a comprobar cada
# vez, venga de donde venga.

set -euo pipefail
umask 022

die() { echo "install-flutter: $*" >&2; exit 1; }

version=${1:?falta la version}
digest=${2:?falta el SHA-256}
dest=${3:?falta el directorio de destino}
cache=${4:-}

[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version no valida: $version"
[[ $digest =~ ^[0-9a-f]{64}$ ]] || die 'el SHA-256 tiene que ser de 64 caracteres hexadecimales'
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || die 'solo para Linux x64'

archive=flutter_linux_${version}-stable.tar.xz
url=https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/$archive
if [ -z "$cache" ]; then
  cache=$(mktemp -d)
  trap 'rm -rf "$cache"' EXIT
fi
mkdir -p "$cache"

matches() { printf '%s  %s\n' "$digest" "$cache/$archive" | sha256sum --check --status; }

if [ -f "$cache/$archive" ] && matches; then
  echo "SDK $version de la cache, con el SHA-256 esperado"
else
  rm -f "$cache/$archive"
  echo "Descargando $url"
  curl -fsSL --retry 3 --proto '=https' --tlsv1.2 -o "$cache/$archive.part" "$url"
  mv "$cache/$archive.part" "$cache/$archive"
  matches || { rm -f "$cache/$archive"; die "el SDK descargado no tiene el SHA-256 $digest"; }
  echo "SDK $version descargado, con el SHA-256 esperado"
fi

rm -rf "$dest"
mkdir -p "$dest"
tar -xJf "$cache/$archive" -C "$dest" --strip-components=1 --no-same-owner

export PATH=$dest/bin:$PATH
# Ni analiticas ni mensajes de bienvenida en los logs.
flutter --disable-analytics >/dev/null
dart --disable-analytics >/dev/null

installed=$(flutter --version --machine | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')
[ "$installed" = "$version" ] || die "se esperaba Flutter $version y hay '$installed'"
flutter --version
