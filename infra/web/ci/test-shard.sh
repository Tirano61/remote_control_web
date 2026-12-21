#!/bin/bash
#
# Ejecuta los tests de un shard: los ficheros que test-shards.py le asigna.
#
#   infra/web/ci/test-shard.sh INDICE TOTAL
#
# En el workflow, INDICE y TOTAL son strategy.job-index y strategy.job-total, los de
# la propia matriz: no pueden dejar de coincidir con ella. Antes de ejecutar nada
# comprueba el reparto entero: cada *_test.dart de test/ en un shard y solo en uno.
#
# Concurrencia: TEST_CONCURRENCY, o tantos procesos como CPU (nproc). Sin -j,
# `flutter test` usaria la mitad: uno solo en un runner de 2 vCPU.
#
# Sin reintentos: un test que falla hace fallar el shard, y el shard, el workflow.

set -euo pipefail
cd "$(dirname "$0")/../../.."

die() { echo "test-shard: $*" >&2; exit 1; }

index=${1:?falta el indice} total=${2:?falta el total}
[[ $index =~ ^[0-9]+$ && $total =~ ^[0-9]+$ ]] || die "indice y total tienen que ser enteros: $index $total"
jobs=${TEST_CONCURRENCY:-$(nproc)}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "TEST_CONCURRENCY no valido: $jobs"

python3 -I infra/web/ci/test-shards.py --total "$total"
listing=$(python3 -I infra/web/ci/test-shards.py --total "$total" --index "$index")
mapfile -t files <<<"$listing"
if [ -z "$listing" ] || [ ${#files[@]} = 0 ]; then
  die "el shard $index no tiene ficheros"
fi

echo "Shard $((index + 1)) de $total: ${#files[@]} ficheros, -j $jobs"
# Plegados en el log de GitHub; fuera de el, una lista normal.
echo '::group::Ficheros de este shard'
printf '%s\n' "${files[@]}"
echo '::endgroup::'
exec flutter test --no-pub -j "$jobs" "${files[@]}"
