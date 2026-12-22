#!/bin/bash
#
# Ejecuta los tests del job "Comprobar y compilar".
#
#   infra/web/ci/run-tests.sh [ARGUMENTOS]                                   # la suite entera
#   TEST_SCOPE=changed BASE=<commit> infra/web/ci/run-tests.sh [ARGUMENTOS]  # los que pueden cambiar
#
# ARGUMENTOS van a `flutter test`, antes de los ficheros (el laboratorio pide asi un
# informe: --file-reporter json:<fichero>).
#
# TEST_SCOPE=all (por defecto): `flutter test` sin ficheros, la suite entera. Es lo que
# hacen un push a main y Run workflow.
#
# TEST_SCOPE=changed: solo en una pull request. select-tests.py elige los ficheros de
# test que los cambios desde BASE pueden hacer cambiar. Ejecuta la suite entera si el
# dice `all`, si falla o si no se puede saber (sin BASE, BASE fuera del historial).
# Fuera de una pull request (GITHUB_EVENT_NAME es otro), TEST_SCOPE=changed no vale:
# la suite entera.
#
# Concurrencia: TEST_CONCURRENCY, o tantos procesos como CPU (nproc). Sin -j,
# `flutter test` usaria la mitad: uno solo en un runner de 2 vCPU.
#
# Sin reintentos: un test que falla hace fallar el paso, y el job.

set -euo pipefail
cd "$(dirname "$0")/../../.."

die() { echo "run-tests: $*" >&2; exit 1; }
summary() { if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$*" >>"$GITHUB_STEP_SUMMARY"; fi; }

scope=${TEST_SCOPE:-all}
jobs=${TEST_CONCURRENCY:-$(nproc)}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "TEST_CONCURRENCY no valido: $jobs"
case $scope in all | changed) ;; *) die "TEST_SCOPE tiene que ser all o changed: $scope" ;; esac

if [ "$scope" = changed ] && [ -n "${GITHUB_EVENT_NAME:-}" ] && [ "$GITHUB_EVENT_NAME" != pull_request ]; then
  echo "TEST_SCOPE=changed solo vale en una pull request, no en $GITHUB_EVENT_NAME: suite completa"
  scope=all
fi

files=()
if [ "$scope" = changed ]; then
  if listing=$(python3 -I infra/web/ci/select-tests.py --base "${BASE:-}"); then
    if [ "$listing" = all ]; then
      scope=all
    elif [ -n "$listing" ]; then
      mapfile -t files <<<"$listing"
    fi
  else
    echo '::warning::select-tests.py fallo: se ejecuta la suite completa'
    scope=all
  fi
fi

if [ "$scope" = all ]; then
  echo "Suite completa, -j $jobs"
  summary '**Tests**: la suite completa.'
  exec flutter test --no-pub -j "$jobs" "$@"
fi

if [ ${#files[@]} = 0 ]; then
  echo 'Ningun test puede cambiar con estos cambios: no se ejecuta ninguno'
  summary '**Tests**: ninguno puede cambiar con estos cambios.'
  exit 0
fi

echo "${#files[@]} ficheros de test, -j $jobs"
summary "**Tests**: ${#files[@]} ficheros, los que estos cambios pueden hacer cambiar (select-tests.py)."
exec flutter test --no-pub -j "$jobs" "$@" "${files[@]}"
