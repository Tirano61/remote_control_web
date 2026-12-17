#!/bin/bash
#
# Compila la consola para produccion: config/production.json y nada mas.
#
#   infra/web/ci/build-web.sh
#
# Deja el resultado en build/web. No acepta otros defines: todo lo que se compila
# queda publico en main.dart.js, y las credenciales (JWT, TURN) llegan del backend en
# tiempo de ejecucion.

set -euo pipefail
cd "$(dirname "$0")/../../.."

readonly CONFIG=config/production.json

# Solo los defines publicos que la aplicacion conoce, con valores de produccion. La
# aplicacion lo vuelve a comprobar al arrancar; aqui se para antes de compilar.
python3 -I - "$CONFIG" <<'PY'
import json, re, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    config = json.load(handle)
if not isinstance(config, dict):
    sys.exit(f"{path}: tiene que ser un objeto JSON")
allowed = {"APP_ENVIRONMENT", "BACKEND_BASE_URL"}
extra = sorted(set(config) - allowed)
if extra:
    sys.exit(f"{path}: defines no permitidos: {', '.join(extra)}")
if config.get("APP_ENVIRONMENT") != "production":
    sys.exit(f"{path}: APP_ENVIRONMENT tiene que ser production")
url = config.get("BACKEND_BASE_URL")
if not isinstance(url, str) or not re.fullmatch(r"https://[a-z0-9.-]+\.[a-z]{2,}", url):
    sys.exit(f"{path}: BACKEND_BASE_URL tiene que ser un origen https:// publico, sin ruta")
print(f"Backend de produccion: {url}")
PY

rm -rf build/web
# --no-web-resources-cdn  CanvasKit se sirve desde el propio sitio, no desde gstatic.
# --csp                   dart2js no genera codigo dinamico (sin eval).
flutter build web --release \
  --dart-define-from-file="$CONFIG" \
  --base-href=/ \
  --no-web-resources-cdn \
  --csp \
  --no-source-maps \
  --no-wasm-dry-run
