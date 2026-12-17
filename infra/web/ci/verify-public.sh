#!/bin/bash
#
# Comprueba, desde fuera del servidor y por HTTPS, que el sitio publico sirve la
# release desplegada y con la configuracion de Nginx esperada.
#
#   infra/web/ci/verify-public.sh URL SHA
#
# URL es el origen publico (WEB_PUBLIC_URL), por ejemplo
# https://soporte.balanzashook.com.ar. Vacia: no se comprueba nada, y se dice. Es lo
# que corresponde mientras no existan el DNS o el certificado.
#
# Un fallo aqui no deshace el despliegue: la release ya esta activa y comprobada en
# el servidor. Lo que falla esta entre el servidor e Internet (DNS, certificado,
# Nginx), y volver a la release anterior no lo arreglaria.

set -euo pipefail

url=${1:-} commit=${2:?falta el commit}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}

if [ -z "$url" ]; then
  echo 'Sitio publico: NO comprobado. WEB_PUBLIC_URL no esta definida (DNS o certificado pendientes)'
  echo '**Sitio publico: no comprobado.** Falta `WEB_PUBLIC_URL`; la release solo esta comprobada en el servidor' >>"$summary"
  exit 0
fi
url=${url%/}
[[ $url =~ ^https://[a-z0-9.-]+$ ]] || { echo "::error::WEB_PUBLIC_URL no es un origen https://: $url"; exit 1; }
host=${url#https://}

problems=0
fail() { echo "::error::$*"; problems=$((problems + 1)); }
get() { # RUTA [opciones de curl]: cabeceras y cuerpo en $work/h y $work/b; imprime el codigo
  local path=$1; shift
  curl -sS -m 15 --proto =https --tlsv1.2 -H 'Cache-Control: no-cache' -D "$work/h" -o "$work/b" \
    -w '%{http_code}' "$@" "$url$path" || echo 000
}
header() { grep -i "^$1:" "$work/h" | head -n 1 | cut -d: -f2- | tr -d '\r' | sed 's/^ *//'; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# La release: puede tardar unos segundos si hay una cache delante.
served=
for _ in $(seq 12); do
  if [ "$(get "/release.txt?v=$RANDOM")" = 200 ] && grep -qx "commit $commit" "$work/b"; then
    served=yes; break
  fi
  sleep 5
done
[ -n "$served" ] || fail "$url/release.txt no es la del commit $commit ($(head -c 200 "$work/b" 2>/dev/null | tr '\n' ' '))"

code=$(get /)
[ "$code" = 200 ] && grep -qF 'flutter_bootstrap.js' "$work/b" || fail "/ responde $code, sin la consola"
[[ $(header Cache-Control) == *no-cache* ]] || fail 'index.html se puede guardar en cache sin revalidar'
[ -n "$(header Strict-Transport-Security)" ] || fail 'falta Strict-Transport-Security'
[ "$(header X-Frame-Options)" = DENY ] || fail 'falta X-Frame-Options: DENY'
[ "$(header X-Content-Type-Options)" = nosniff ] || fail 'falta X-Content-Type-Options: nosniff'

# Recargar una ruta de la aplicacion da la aplicacion; un fichero que no existe, 404.
code=$(get /consola/ruta/inexistente)
[ "$code" = 200 ] && grep -qF 'flutter_bootstrap.js' "$work/b" || fail "una ruta de la aplicacion responde $code"
code=$(get /no-existe.js)
[ "$code" = 404 ] || fail "un .js inexistente responde $code en vez de 404"
code=$(get /.sha256sums)
[ "$code" = 404 ] || fail "los metadatos internos responden $code en vez de 404"

code=$(get /main.dart.js -I)
[ "$code" = 200 ] && [[ $(header Content-Type) == *javascript* ]] || fail "main.dart.js responde $code ($(header Content-Type))"
[[ $(header Cache-Control) == *no-cache* ]] || fail 'main.dart.js se puede guardar en cache sin revalidar'
code=$(get /canvaskit/chromium/canvaskit.wasm -I)
[ "$code" = 200 ] && [ "$(header Content-Type)" = application/wasm ] ||
  fail "canvaskit.wasm responde $code ($(header Content-Type))"

code=$(curl -sS -m 15 -o /dev/null -w '%{http_code} %{redirect_url}' "http://$host/x" || echo 000)
[ "$code" = "301 https://$host/x" ] || fail "http:// no redirige a https:// ($code)"

if [ "$problems" = 0 ]; then
  echo "Sitio publico: $url sirve $commit"
  echo "**Sitio publico operativo:** $url sirve \`$commit\`" >>"$summary"
else
  echo "**Sitio publico con problemas** ($problems). La release esta activa en el servidor; revisar DNS, certificado y Nginx" >>"$summary"
  exit 1
fi
