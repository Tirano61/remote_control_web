#!/bin/bash
#
# Empaqueta la consola ya compilada (infra/web/ci/build-web.sh) del commit actual.
#
#   infra/web/ci/build-artifact.sh DIRECTORIO_DE_SALIDA
#
# Escribe `web.tar.gz` y `web.tar.gz.sha256`. Dentro van los ficheros de build/web que
# el navegador usa, `release.txt` (commit, backend, versiones: es publico) y
# `.sha256sums` (el SHA-256 de cada fichero; el servidor lo comprueba y Nginx no lo
# sirve). El mismo commit compilado con la misma version de Flutter da el mismo
# fichero, byte a byte.

set -euo pipefail
umask 022
export LC_ALL=C

output=$(mkdir -p "$1" && cd "$1" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../.."

die() { echo "build-artifact: $*" >&2; exit 1; }

git diff --quiet HEAD || die 'hay cambios sin commit'
[ -f build/web/main.dart.js ] || die 'falta build/web: ejecutar infra/web/ci/build-web.sh'
commit=$(git rev-parse HEAD)
backend=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["BACKEND_BASE_URL"])' \
  config/production.json)
version=$(python3 -I -c 'import json,sys; v=json.load(open(sys.argv[1])); print(v["version"]+"+"+v["build_number"])' \
  build/web/version.json)
flutter_version=$(flutter --version --machine | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["frameworkVersion"])')
# Si falta flutter_bootstrap.js, lo dice check-bundle.sh mas abajo.
engine=$(sed -n 's/.*"engineRevision":"\([0-9a-f]*\)".*/\1/p' build/web/flutter_bootstrap.js 2>/dev/null || :)

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/web"
cp -R build/web/. "$staging/web/"
# Ni el identificador de la compilacion local ni los simbolos de depuracion de
# CanvasKit (casi 10 MB): el navegador no los pide nunca.
rm -f "$staging/web/.last_build_id"
find "$staging/web" -name '*.symbols' -type f -delete

cat >"$staging/web/release.txt" <<TXT
commit $commit
backend $backend
version $version
flutter $flutter_version
engine $engine
TXT

"$here/check-bundle.sh" "$staging/web" "$backend"

# Fuera del directorio: si se escribiera dentro, find podria listar el propio
# manifiesto a medio escribir.
(cd "$staging/web" && find . -type f -printf '%P\n' | sort | xargs -d '\n' sha256sum >"$staging/sha256sums")
mv "$staging/sha256sums" "$staging/web/.sha256sums"
# La misma comprobacion que hara el servidor.
(cd "$staging/web" && sha256sum --check --strict --quiet .sha256sums) || die 'el manifiesto no cuadra'

tar --sort=name --owner=0 --group=0 --numeric-owner --mode='u=rwX,go=rX' \
  --mtime="@$(git log -1 --format=%ct)" -C "$staging/web" -cf - . | gzip -n9 >"$output/web.tar.gz"
(cd "$output" && sha256sum web.tar.gz | tee web.tar.gz.sha256)
echo "Artefacto: $(du -h "$output/web.tar.gz" | cut -f1) comprimido, $(du -sh "$staging/web" | cut -f1) instalado, $(find "$staging/web" -type f | wc -l) ficheros"
