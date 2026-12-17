#!/bin/bash
#
# Comprueba una consola compilada antes de empaquetarla.
#
#   infra/web/ci/check-bundle.sh DIRECTORIO BACKEND
#
# BACKEND es el origen de produccion, por ejemplo https://api-soporte.example.net.
# CHECK_BUNDLE_CANARIES (opcional): valores, uno por linea, que no pueden aparecer en
# ningun fichero. El laboratorio planta secretos falsos y los busca aqui.
#
# El servidor repite por su cuenta lo esencial al recibirlo (rc-web-deploy).

set -euo pipefail
export LC_ALL=C

dir=${1:?falta el directorio}
backend=${2:?falta el backend}
problems=0
fail() { echo "check-bundle: $*" >&2; problems=$((problems + 1)); }

[ -d "$dir" ] || { echo "check-bundle: no existe $dir" >&2; exit 1; }

# --- Lo que Flutter necesita para arrancar -----------------------------------
for file in index.html flutter_bootstrap.js flutter.js main.dart.js version.json manifest.json \
  favicon.png release.txt assets/AssetManifest.bin assets/FontManifest.json \
  canvaskit/canvaskit.js canvaskit/canvaskit.wasm canvaskit/chromium/canvaskit.js \
  canvaskit/chromium/canvaskit.wasm; do
  [ -s "$dir/$file" ] || fail "falta $file"
done

grep -qF '<base href="/">' "$dir/index.html" || fail 'index.html no tiene <base href="/">'
grep -qF 'src="flutter_bootstrap.js"' "$dir/index.html" || fail 'index.html no carga flutter_bootstrap.js'
grep -qF '"useLocalCanvasKit":true' "$dir/flutter_bootstrap.js" ||
  fail 'CanvasKit no se sirve desde el propio sitio (falta --no-web-resources-cdn)'
grep -qF '"compileTarget":"dart2js"' "$dir/flutter_bootstrap.js" || fail 'no es una compilacion dart2js'
# web/flutter_bootstrap.js: el cargador sin el service worker obsoleto (ni su version
# aleatoria). El codigo del cargador menciona serviceWorkerSettings: se mira la llamada.
grep -qxE '_flutter\.loader\.load\(\);'$'\r''?' "$dir/flutter_bootstrap.js" ||
  fail 'flutter_bootstrap.js no es el de la plantilla web/flutter_bootstrap.js (service worker)'

# Cada fuente que declara FontManifest.json existe.
python3 -I - "$dir" <<'PY' || fail 'FontManifest.json nombra fuentes que no estan'
import json, os, sys
root = sys.argv[1]
with open(os.path.join(root, "assets", "FontManifest.json"), encoding="utf-8") as handle:
    manifest = json.load(handle)
missing = [font["asset"] for family in manifest for font in family["fonts"]
           if not os.path.isfile(os.path.join(root, "assets", font["asset"]))]
for asset in missing:
    print(f"check-bundle: falta la fuente {asset}", file=sys.stderr)
sys.exit(1 if missing else 0)
PY

# --- Configuracion de produccion ---------------------------------------------
grep -qx "backend $backend" "$dir/release.txt" || fail "release.txt no apunta a $backend"
grep -qF "\"$backend\"" "$dir/main.dart.js" || fail "main.dart.js no usa $backend"
# Ninguna URL de desarrollo en el codigo de la aplicacion. El resto (CanvasKit,
# licencias) no es configuracion.
# (Sueltos, "localhost" y "127." si estan: son los que la configuracion rechaza.)
found=$(grep -noE '(https?|wss?)://(localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]|10\.[0-9.]+|192\.168\.[0-9.]+|172\.(1[6-9]|2[0-9]|3[01])\.[0-9.]+)|devtunnels\.ms|ngrok' \
  "$dir/main.dart.js" "$dir/flutter_bootstrap.js" "$dir/index.html" "$dir/manifest.json" "$dir/version.json" || :)
if [ -n "$found" ]; then
  fail 'contiene URLs de desarrollo:'
  sed -n '1,5s/^/check-bundle:   /p' <<<"$found" | cut -c1-120 >&2
fi

# --- Nada que no deba publicarse ---------------------------------------------
bad=$(find "$dir" -mindepth 1 \( ! -type f ! -type d \) -printf '%P\n')
[ -z "$bad" ] || fail "no son ficheros ni directorios: $bad"
bad=$(find "$dir" -type f -printf '%P\n' |
  grep -E '\.(map|dart|pem|key|p12|pfx|symbols)$|(^|/)\.env|(^|/)\.last_build_id$' || :)
[ -z "$bad" ] || fail "ficheros que no se publican: $(tr '\n' ' ' <<<"$bad")"
bad=$(find "$dir" -mindepth 1 -printf '%P\n' |
  grep -vxE '([A-Za-z0-9_@+-][A-Za-z0-9._@+-]*/)*[A-Za-z0-9_@+-][A-Za-z0-9._@+-]*' || :)
[ -z "$bad" ] || fail "nombres que el servidor rechazara: $(head -n 3 <<<"$bad" | tr '\n' ' ')"

# Formas de secretos: claves privadas, JWT, cadenas de conexion, nombres de variables
# del backend. Si aparece uno, algo se compilo dentro.
found=$(grep -rlaE -e '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----' \
  -e 'eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.' -e 'postgres(ql)?://' \
  -e 'JWT_SECRET|DEVICE_JWT_SECRET|TURN_AUTH_SECRET|DATABASE_URL|neon\.tech' "$dir" || :)
[ -z "$found" ] || fail "contiene algo con forma de secreto en: $(tr '\n' ' ' <<<"$found")"
if [ -n "${CHECK_BUNDLE_CANARIES:-}" ]; then
  while IFS= read -r canary; do
    [ -z "$canary" ] && continue
    ! grep -rqaF -- "$canary" "$dir" || fail 'contiene un valor que no puede publicarse'
  done <<<"$CHECK_BUNDLE_CANARIES"
fi

[ "$problems" = 0 ] || { echo "check-bundle: $problems problema(s)" >&2; exit 1; }
echo "Bundle correcto: $(find "$dir" -type f | wc -l) ficheros, $(du -sh "$dir" | cut -f1), backend $backend"
