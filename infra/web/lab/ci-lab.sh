#!/bin/bash
#
# Laboratorio del CI de la consola web: lo que ejecutan los jobs del workflow Web y
# los escenarios que se pueden reproducir fuera de GitHub, con los mismos scripts.
#
#   LAB_REPO=<repositorio web> LAB_BRANCH=<rama> \
#   LAB_FLUTTER_CACHE=<directorio con flutter_linux_<version>-stable.tar.xz> \
#   [LAB_CPUS="0,1 2,3 4,5"] bash infra/web/lab/ci-lab.sh
#
# En un Linux desechable, como usuario sin privilegios (no necesita root). Solo
# escribe en LAB_WORK (por defecto ~/rc-web-ci-lab, que borra al empezar), solo usa
# la red para pub.dev y no conecta con ningun servidor. Solo cuentan los commits:
# clona LAB_BRANCH. LAB_CPUS fija las CPU de los jobs build, shard 1 y shard 2, como
# tres runners (por ejemplo, dos hilos de un nucleo cada uno: un runner de 2 vCPU).
#
# NO prueba GitHub Actions: ni runners, ni caches, ni la matriz, ni la concurrencia,
# ni el environment. Eso lo resume docs/GITHUB_ACTIONS_DEPLOYMENT.md.

set -uo pipefail
export LC_ALL=C

REPO=${LAB_REPO:?} BRANCH=${LAB_BRANCH:?} FLUTTER_CACHE=${LAB_FLUTTER_CACHE:?}
W=${LAB_WORK:-$HOME/rc-web-ci-lab}
read -r -a CPUS <<<"${LAB_CPUS:-}"
failures=0 count=0

[ "$(id -u)" != 0 ] || { echo 'ci-lab: como usuario sin privilegios' >&2; exit 1; }
case $W in "$HOME"/?*) ;; *) echo "ci-lab: LAB_WORK tiene que estar dentro de $HOME" >&2; exit 1 ;; esac

section() { printf '\n== %s\n' "$*"; }
check() { # descripcion comando...
  local name=$1; shift
  count=$((count + 1))
  if "$@" >/dev/null 2>&1; then echo "ok    $name"; else failures=$((failures + 1)); echo "FALLO $name"; fi
}
not() { ! "$@"; }
refuse() { local name=$1; shift; check "$name" not "$@"; }
says() { local name=$1 text=$2; shift 2; check "$name" refused_with "$text" "$@"; }
refused_with() { local text=$1 output; shift; output=$("$@" 2>&1) && return 1; grep -qF -- "$text" <<<"$output"; }
# job N comando...: en las CPU del job N (si se dieron), como un runner aparte.
job() { local n=$1; shift; if [ -n "${CPUS[$n]:-}" ]; then taskset -c "${CPUS[$n]}" "$@"; else "$@"; fi; }
seconds() { echo $(( $(date +%s) - $1 )); }
clone() { # directorio [commit]
  rm -rf "$1" && git clone -q --branch "$BRANCH" "$REPO" "$1" &&
    git -C "$1" config user.name lab && git -C "$1" config user.email lab@example.net
}

section 'Preparacion'
git config --global --add safe.directory '*'
rm -rf "$W" && mkdir -p "$W/out" "$W/cache"
clone "$W/src" || exit 1
cd "$W/src" || exit 1
FLUTTER_VERSION=$(sed -n 's/^  FLUTTER_VERSION: //p' .github/workflows/deploy.yml)
FLUTTER_SHA256=$(sed -n 's/^  FLUTTER_SHA256: //p' .github/workflows/deploy.yml)
FLUTTER_TAR_SHA256=$(sed -n 's/^  FLUTTER_TAR_SHA256: //p' .github/workflows/deploy.yml)
ARCHIVE=flutter_linux_$FLUTTER_VERSION-stable.tar.xz TARBALL=flutter_linux_$FLUTTER_VERSION-stable.tar
cp "$FLUTTER_CACHE/$ARCHIVE" "$W/cache/" || exit 1
echo "rama $BRANCH ($(git rev-parse --short HEAD)), Flutter $FLUTTER_VERSION, CPU por job: ${LAB_CPUS:-sin fijar}"
check_workflow() { python3 infra/web/lab/check-workflow.py >"$W/out/check-workflow.log" 2>&1; }
check 'el workflow, leido y ejecutado lo que se puede (check-workflow.py)' check_workflow

# --- F y G: la cache del SDK ----------------------------------------------------

section 'F y G. Cache del SDK (install-flutter.sh)'
install_sdk() { # destino cache
  FLUTTER_TAR_SHA256=$FLUTTER_TAR_SHA256 https_proxy=http://127.0.0.1:9 \
    infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$FLUTTER_SHA256" "$1" "$2"
}
start=$(date +%s)
check 'F. cache sin .tar: lo crea desde el .tar.xz comprobado' install_sdk "$W/flutter" "$W/cache"
echo "        $(seconds "$start") s"
check '   la cache guarda solo el .tar' sh -c "test -f '$W/cache/$TARBALL' && test ! -e '$W/cache/$ARCHIVE'"
start=$(date +%s)
check 'cache con el .tar: lo comprueba y lo extrae sin xz' install_sdk "$W/flutter" "$W/cache"
echo "        $(seconds "$start") s"
mkdir -p "$W/cache-bad" && cp "$W/cache/$TARBALL" "$W/cache-bad/"
printf 'X' | dd of="$W/cache-bad/$TARBALL" bs=1 seek=4096 conv=notrunc status=none
refuse 'G. un .tar alterado no se usa (y sin red no hay SDK)' install_sdk "$W/flutter-bad" "$W/cache-bad"
refuse '   y se borra de la cache' test -e "$W/cache-bad/$TARBALL"
refuse '   y no queda nada extraido' test -e "$W/flutter-bad/bin/flutter"
says 'un FLUTTER_TAR_SHA256 equivocado no instala' 'no el de FLUTTER_TAR_SHA256' env \
  FLUTTER_TAR_SHA256="$(printf 'a%.0s' {1..64})" https_proxy=http://127.0.0.1:9 \
  infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$FLUTTER_SHA256" "$W/flutter-bad" "$FLUTTER_CACHE"
export PATH=$W/flutter/bin:$PATH CI=true

# --- A: los tres jobs, en paralelo ------------------------------------------------

section 'A. Los jobs build y test de una pull request correcta'
for name in build shard1 shard2; do clone "$W/$name" && (cd "$W/$name" && flutter pub get --enforce-lockfile >/dev/null 2>&1); done
BASE_COMMIT=$(git -C "$W/build" merge-base HEAD origin/main 2>/dev/null || git -C "$W/build" rev-parse HEAD^)
build_job() {
  cd "$W/build" &&
    infra/web/ci/check-format.sh "$BASE_COMMIT" &&
    flutter analyze &&
    flutter test --dart-define-from-file=config/production.json test/core/this_build_configuration_test.dart &&
    infra/web/ci/build-web.sh &&
    infra/web/ci/build-artifact.sh "$W/artifact"
}
start=$(date +%s)
(s=$(date +%s); job 0 bash -c "$(declare -f build_job); W='$W' BASE_COMMIT='$BASE_COMMIT' build_job" >"$W/out/build.log" 2>&1
  echo "$? $(seconds "$s")" >"$W/out/build.rc") &
(s=$(date +%s); cd "$W/shard1" && job 1 infra/web/ci/test-shard.sh 0 2 >"$W/out/shard1.log" 2>&1
  echo "$? $(seconds "$s")" >"$W/out/shard1.rc") &
(s=$(date +%s); cd "$W/shard2" && job 2 infra/web/ci/test-shard.sh 1 2 >"$W/out/shard2.log" 2>&1
  echo "$? $(seconds "$s")" >"$W/out/shard2.rc") &
wait
for name in build shard1 shard2; do
  read -r rc secs <"$W/out/$name.rc"
  check "$name: correcto ($secs s)" [ "$rc" = 0 ]
done
echo "        los tres a la vez: $(seconds "$start") s"
files() { tr '\r' '\n' <"$1" | sed -n 's/^Shard [0-9]* de [0-9]*: \([0-9]*\) ficheros.*/\1/p'; }
tests() { tr '\r' '\n' <"$1" | grep -E '^[0-9]+:[0-9]+ \+[0-9]+' | tail -1 | sed 's/^[0-9:]* +\([0-9]*\).*/\1/'; }
all=$(python3 -I infra/web/ci/test-shards.py --total 1 --index 0 | wc -l)
check "los dos shards suman todos los ficheros de test ($(files "$W/out/shard1.log") + $(files "$W/out/shard2.log") = $all)" \
  [ $(( $(files "$W/out/shard1.log") + $(files "$W/out/shard2.log") )) = "$all" ]
echo "        tests: $(tests "$W/out/shard1.log") + $(tests "$W/out/shard2.log")"
check 'el artefacto y su SHA-256' test -s "$W/artifact/web.tar.gz"
verify_step=$(python3 -c "import yaml; w=yaml.safe_load(open('.github/workflows/deploy.yml')); print(w['jobs']['verify']['steps'][0]['run'])")
verify() { BUILD=$1 TESTS=$2 bash -eo pipefail -c "$verify_step"; }
check 'verify: correcto con todo correcto' verify success success

# --- B: un test que falla ---------------------------------------------------------

section 'B. Una pull request con un test que falla'
cat >"$W/shard1/test/lab_failing_test.dart" <<'DART'
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ci-lab: falla a proposito', () => expect(1 + 1, 3));
}
DART
git -C "$W/shard1" add test/lab_failing_test.dart && git -C "$W/shard1" commit -qm 'lab: un test que falla'
for index in 0 1; do
  python3 -I "$W/shard1/infra/web/ci/test-shards.py" --total 2 --index $index | grep -qx test/lab_failing_test.dart && failing=$index
done
check "el fichero nuevo, sin duracion medida, cae en un shard (el $((failing + 1)))" [ -n "${failing:-}" ]
(cd "$W/shard1" && job 1 infra/web/ci/test-shard.sh "$failing" 2 >"$W/out/failing.log" 2>&1); rc=$?
check '   ese shard falla' [ "$rc" != 0 ]
check '   por ese test' grep -q 'ci-lab: falla a proposito' "$W/out/failing.log"
refuse '   y verify no pasa' verify success failure
git -C "$W/shard1" reset -q --hard HEAD~1

# --- D: lo que llega a main no es lo que se valido --------------------------------

section 'D. Un merge cuyo contenido difiere del validado'
cd "$W/shard2" || exit 1
base=$(git rev-parse HEAD)
git checkout -qb lab-pr
cat >test/lab_pr_test.dart <<'DART'
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/presentation/format/elapsed_label.dart';

void main() {
  test('ci-lab: la pull request usa elapsedLabel', () {
    final now = DateTime(2026, 12, 21, 12);
    expect(elapsedLabel(now, now), 'hace instantes');
  });
}
DART
git add test/lab_pr_test.dart && git commit -qm 'lab: la pull request usa elapsedLabel'
check 'la pull request sola pasa el analisis' flutter analyze --no-pub
git checkout -q -b lab-main "$base"
git grep -lw elapsedLabel -- lib test | xargs sed -i 's/\belapsedLabel\b/relativeAgeLabel/g'
git commit -qam 'lab: main renombra elapsedLabel mientras tanto'
check 'main sola pasa el analisis' flutter analyze --no-pub
check 'el merge no tiene conflictos de texto' git merge -q --no-edit lab-pr
refuse '   pero no compila: el push a main lo vuelve a comprobar todo y falla' flutter analyze --no-pub
check '   el arbol de main no es el que se valido' [ "$(git rev-parse 'HEAD^{tree}')" != "$(git rev-parse 'lab-pr^{tree}')" ]
cd "$W/src" || exit 1

# --- H: la compilacion falla --------------------------------------------------------

section 'H. La compilacion falla'
sed -i 's#https://api-soporte#http://api-soporte#' "$W/build/config/production.json"
says 'build-web.sh no compila con otra configuracion' 'config/production.json' \
  sh -c "cd '$W/build' && infra/web/ci/build-web.sh"
git -C "$W/build" checkout -q config/production.json
refuse '   y verify no pasa' verify failure success

# --- I: el artefacto falta o no es el comprobado -------------------------------------

section 'I. Artefacto ausente o invalido (sin conectar con nadie)'
sha=$(cut -d' ' -f1 "$W/artifact/web.tar.gz.sha256")
deploy_with() { # artefacto sha256
  VPS_HOST=127.0.0.1 VPS_SSH_KNOWN_HOSTS='127.0.0.1 ssh-ed25519 AAAA' VPS_SSH_PRIVATE_KEY=no-es-una-clave \
    GITHUB_STEP_SUMMARY=/dev/null infra/web/ci/deploy-over-ssh.sh "$1" "$(git rev-parse HEAD)" "$2"
}
says 'un artefacto que no existe no se envia' 'no es el que paso las comprobaciones' deploy_with "$W/nada.tar.gz" "$sha"
cp "$W/artifact/web.tar.gz" "$W/out/changed.tar.gz"
printf 'X' | dd of="$W/out/changed.tar.gz" bs=1 seek=100 conv=notrunc status=none
says 'un artefacto alterado no se envia' 'no es el que paso las comprobaciones' deploy_with "$W/out/changed.tar.gz" "$sha"
says 'el bueno con el SHA-256 de otra ejecucion no se envia' 'no es el que paso las comprobaciones' \
  deploy_with "$W/artifact/web.tar.gz" "$(printf 'b%.0s' {1..64})"
says '   el bueno pasa esa comprobacion (y se para en la clave falsa)' 'no es una clave privada' \
  deploy_with "$W/artifact/web.tar.gz" "$sha"

# --- M: dos commits seguidos en main ---------------------------------------------------

section 'M. Dos actualizaciones seguidas de main'
head_step=$(python3 -c "import yaml; w=yaml.safe_load(open('.github/workflows/deploy.yml')); print(w['jobs']['deploy']['steps'][0]['run'])")
mkdir -p "$W/fake-gh"
# gh que responde con el ultimo commit de main que le digamos. $LAB_MAIN_HEAD va
# literal: lo expande el gh falso.
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "$LAB_MAIN_HEAD"\n' >"$W/fake-gh/gh" && chmod +x "$W/fake-gh/gh"
head_check() { PATH="$W/fake-gh:$PATH" LAB_MAIN_HEAD=$1 GITHUB_SHA=$2 GITHUB_REPOSITORY=lab/web bash -eo pipefail -c "$head_step"; }
check 'la ejecucion del ultimo commit puede desplegar' head_check aaaa aaaa
says 'la del commit anterior no despliega' 'main ya esta en bbbb' head_check bbbb aaaa

# --- O: cambios en el propio workflow ------------------------------------------------

section 'O. Cambios en el workflow o los scripts del CI'
cp .github/workflows/deploy.yml "$W/out/deploy.yml.bak"
sed -i 's/needs: \[build, test\]/needs: [build]/' .github/workflows/deploy.yml
says 'verify sin depender de los tests: check-workflow.py lo detecta' 'FAIL verify necesita build y test' \
  python3 infra/web/lab/check-workflow.py
cp "$W/out/deploy.yml.bak" .github/workflows/deploy.yml
says 'una matriz con mas shards que ficheros: un shard vacio no pasa' 'no tiene ningun fichero' \
  python3 -I infra/web/ci/test-shards.py --total $((all + 1))

printf '\n%s comprobaciones, %s fallidas\n' "$count" "$failures"
[ "$failures" = 0 ]
