#!/bin/bash
#
# Comprueba el formato de los .dart que cambian respecto de BASE.
#
#   infra/web/ci/check-format.sh [BASE]
#
# Es la regla del repositorio: se formatea lo que se toca. main ya tiene ficheros
# anteriores sin formatear, y reformatearlos todos ensuciaria cualquier diff.
#
# BASE: el commit base de la pull request, o el anterior de un push. Si falta, no
# existe en el historial o es el commit nulo, se usa el primer padre de HEAD (en un
# merge, toda la pull request fusionada).

set -euo pipefail
cd "$(dirname "$0")/../../.."

base=${1:-}
if [ -z "$base" ] || [[ $base =~ ^0+$ ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then
  [ -z "$base" ] || echo "El commit base $base no esta disponible: se compara con HEAD^"
  base=$(git rev-parse --verify --quiet 'HEAD^') || { echo 'Sin commit anterior: nada que comparar'; exit 0; }
fi

mapfile -t files < <(git diff --name-only --diff-filter=ACMR "$base" HEAD -- '*.dart')
if [ ${#files[@]} = 0 ]; then
  echo "Ningun .dart cambiado desde $base"
  exit 0
fi
printf 'Formato de %s fichero(s) cambiados desde %s\n' "${#files[@]}" "$base"
if ! dart format --output=none --set-exit-if-changed "${files[@]}"; then
  echo '::error::Hay .dart cambiados sin formatear: dart format <ficheros>'
  exit 1
fi
