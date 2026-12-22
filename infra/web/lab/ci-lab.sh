#!/bin/bash
#
# Laboratorio del CI de la consola web: lo que ejecuta el job "Comprobar y compilar"
# en un push a main y en pull requests, y los escenarios que se pueden reproducir fuera
# de GitHub, con los mismos scripts.
#
#   LAB_REPO=<repositorio web> LAB_BRANCH=<rama> \
#   LAB_FLUTTER_CACHE=<directorio con flutter_linux_<version>-stable.tar.xz> \
#   [LAB_CPUS=0,1] [LAB_OUT=<directorio>] bash infra/web/lab/ci-lab.sh
#
# En un Linux desechable, como usuario sin privilegios (no necesita root). Solo
# escribe en LAB_WORK (por defecto ~/rc-web-ci-lab, que borra al empezar) y en
# LAB_OUT, solo usa la red para pub.dev y no conecta con ningun servidor. Solo cuentan
# los commits: clona LAB_BRANCH.
#
# LAB_CPUS: las CPU del runner, para cronometrar (dos hilos de un nucleo son un runner
# de 2 vCPU). La inyeccion de fallos y la comparacion con el compilador usan todas: no
# miden tiempo. LAB_OUT recibe los logs, los tiempos de cada paso y un informe JSON de
# la suite entera, de una pasada aparte (para replay-selection.py --report).
#
# NO prueba GitHub Actions: ni runners, ni caches, ni la concurrencia, ni el
# environment. Eso lo resume docs/GITHUB_ACTIONS_DEPLOYMENT.md.

set -uo pipefail
export LC_ALL=C

REPO=${LAB_REPO:?} BRANCH=${LAB_BRANCH:?} FLUTTER_CACHE=${LAB_FLUTTER_CACHE:?}
W=${LAB_WORK:-$HOME/rc-web-ci-lab}
CPUS=${LAB_CPUS:-}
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
# runner comando...: en las CPU del runner (si se dieron).
runner() { if [ -n "$CPUS" ]; then taskset -c "$CPUS" "$@"; else "$@"; fi; }
now() { date +%s%N; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }'; }
clone() { # directorio
  rm -rf "$1" && git clone -q --branch "$BRANCH" "$REPO" "$1" &&
    git -C "$1" config user.name lab && git -C "$1" config user.email lab@example.net &&
    (cd "$1" && flutter pub get --enforce-lockfile >/dev/null 2>&1)
}
commit_change() { # directorio mensaje: confirma lo que haya cambiado
  git -C "$1" add -A && git -C "$1" commit -qm "$2"
}
# cold DIRECTORIO: como un runner nuevo. Sin build/ (la cache de compilacion de
# `flutter test` esta en build/test_cache), sin .dart_tool y sin la cache del
# analizador (~/.dartServer). La de pub se conserva, como con actions/cache.
cold() {
  git -C "$1" clean -qfdx && rm -rf "$HOME/.dartServer" &&
    (cd "$1" && flutter pub get --enforce-lockfile >/dev/null 2>&1)
}

# check_job NOMBRE DIRECTORIO SCOPE BASE EVENTO: los pasos del job "Comprobar y
# compilar", en su orden, en las CPU del runner. Se para en el primer fallo, como
# GitHub. Escribe $W/out/NOMBRE.steps: paso, segundos y codigo de salida.
check_job() {
  local name=$1 dir=$2 scope=$3 base=$4 event=$5
  local steps=$W/out/$name.steps log=$W/out/$name.log
  : >"$steps"
  : >"$log"
  (
    cd "$dir" || exit 1
    step() {
      local label=$1 start rc
      shift
      start=$(now)
      runner "$@" >>"$log" 2>&1
      rc=$?
      printf '%s\t%s\t%s\n' "$label" "$(since "$start")" "$rc" >>"$steps"
      return "$rc"
    }
    step 'Formato' infra/web/ci/check-format.sh "$base" &&
      step 'Analisis' flutter analyze &&
      step 'Tests' env TEST_SCOPE="$scope" BASE="$base" GITHUB_EVENT_NAME="$event" infra/web/ci/run-tests.sh &&
      step 'Configuracion de produccion' flutter test --dart-define-from-file=config/production.json \
        test/core/this_build_configuration_test.dart &&
      step 'Compilar' infra/web/ci/build-web.sh &&
      step 'Comprobar y empaquetar' infra/web/ci/build-artifact.sh "$W/artifact-$name"
  )
}
show_steps() { # NOMBRE
  awk -F'\t' '{ printf "        %-30s %6.1f s%s\n", $1, $2, ($3 == 0 ? "" : "  (codigo " $3 ")"); t += $2 }
    END { printf "        %-30s %6.1f s\n", "total de los pasos", t }' "$W/out/$1.steps"
}
passed_job() { [ "$(awk -F'\t' '$3 != 0' "$W/out/$1.steps" | wc -l)" = 0 ] && [ "$(wc -l <"$W/out/$1.steps")" = 6 ]; }
step_rc() { awk -F'\t' -v s="$2" '$1 == s { print $3 }' "$W/out/$1.steps"; }
ran_step() { [ -n "$(step_rc "$1" "$2")" ]; }
tests_in() { # informe JSON: tests correctos y ficheros
  python3 - "$1" <<'PY'
import json, sys
passed, suites = 0, set()
for line in open(sys.argv[1]):
    try: e = json.loads(line)
    except ValueError: continue
    if e.get("type") == "suite": suites.add(e["suite"]["path"])
    if e.get("type") == "testDone" and not e.get("hidden") and e.get("result") == "success" and not e.get("skipped"):
        passed += 1
print(passed, len(suites))
PY
}

section 'Preparacion'
git config --global --add safe.directory '*'
rm -rf "$W" && mkdir -p "$W/out" "$W/cache"
git clone -q --branch "$BRANCH" "$REPO" "$W/src" || exit 1
cd "$W/src" || exit 1
FLUTTER_VERSION=$(sed -n 's/^  FLUTTER_VERSION: //p' .github/workflows/deploy.yml)
FLUTTER_SHA256=$(sed -n 's/^  FLUTTER_SHA256: //p' .github/workflows/deploy.yml)
FLUTTER_TAR_SHA256=$(sed -n 's/^  FLUTTER_TAR_SHA256: //p' .github/workflows/deploy.yml)
ARCHIVE=flutter_linux_$FLUTTER_VERSION-stable.tar.xz TARBALL=flutter_linux_$FLUTTER_VERSION-stable.tar
cp "$FLUTTER_CACHE/$ARCHIVE" "$W/cache/" || exit 1
echo "rama $BRANCH ($(git rev-parse --short HEAD)), Flutter $FLUTTER_VERSION, CPU del runner: ${CPUS:-sin fijar}"
check_workflow() { python3 infra/web/lab/check-workflow.py >"$W/out/check-workflow.log" 2>&1; }
check 'el workflow, leido y ejecutado lo que se puede (check-workflow.py)' check_workflow
check_selector() { python3 infra/web/lab/check-select-tests.py >"$W/out/check-select-tests.log" 2>&1; }
check 'select-tests.py y run-tests.sh en un repositorio de juguete (check-select-tests.py)' check_selector

# --- F y G: la cache del SDK ----------------------------------------------------

section 'F y G. Cache del SDK (install-flutter.sh)'
install_sdk() { # destino cache
  FLUTTER_TAR_SHA256=$FLUTTER_TAR_SHA256 https_proxy=http://127.0.0.1:9 \
    runner infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$FLUTTER_SHA256" "$1" "$2"
}
start=$(now)
check 'F. cache sin .tar: lo crea desde el .tar.xz comprobado' install_sdk "$W/flutter" "$W/cache"
echo "        $(since "$start") s"
check '   la cache guarda solo el .tar' sh -c "test -f '$W/cache/$TARBALL' && test ! -e '$W/cache/$ARCHIVE'"
start=$(now)
check 'cache con el .tar: lo comprueba y lo extrae sin xz' install_sdk "$W/flutter" "$W/cache"
INSTALL_SECONDS=$(since "$start")
echo "        $INSTALL_SECONDS s"
mkdir -p "$W/cache-bad" && cp "$W/cache/$TARBALL" "$W/cache-bad/"
printf 'X' | dd of="$W/cache-bad/$TARBALL" bs=1 seek=4096 conv=notrunc status=none
refuse 'G. un .tar alterado no se usa (y sin red no hay SDK)' install_sdk "$W/flutter-bad" "$W/cache-bad"
refuse '   y se borra de la cache' test -e "$W/cache-bad/$TARBALL"
refuse '   y no queda nada extraido' test -e "$W/flutter-bad/bin/flutter"
says 'un FLUTTER_TAR_SHA256 equivocado no instala' 'no el de FLUTTER_TAR_SHA256' env \
  FLUTTER_TAR_SHA256="$(printf 'a%.0s' {1..64})" https_proxy=http://127.0.0.1:9 \
  infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$FLUTTER_SHA256" "$W/flutter-bad" "$FLUTTER_CACHE"
rm -rf "$W/cache-bad" "$W/flutter-bad"
export PATH=$W/flutter/bin:$PATH CI=true

# --- A: un push a main ------------------------------------------------------------

section 'A. Un push a main: el job entero, con la suite completa'
clone "$W/main" || exit 1
git -C "$W/main" clean -qfdx && rm -rf "$HOME/.dartServer"
start=$(now)
(cd "$W/main" && runner flutter pub get --enforce-lockfile >/dev/null 2>&1)
PUB_SECONDS=$(since "$start")
echo "        instalar Flutter desde la cache: $INSTALL_SECONDS s; flutter pub get: $PUB_SECONDS s"
BASE_COMMIT=$(git -C "$W/main" merge-base HEAD origin/main 2>/dev/null || git -C "$W/main" rev-parse HEAD^)
check_job main "$W/main" all "$BASE_COMMIT" push
show_steps main
check 'A. el job pasa entero' passed_job main
check '   el artefacto y su SHA-256' test -s "$W/artifact-main/web.tar.gz"
check '   el log dice suite completa' grep -q '^Suite completa' "$W/out/main.log"
# Aparte: el informe JSON hace la suite un 15 % mas lenta, y el CI no lo pide.
(cd "$W/main" && rm -rf build && runner infra/web/ci/run-tests.sh --file-reporter "json:$W/out/main.json" >/dev/null 2>&1)
read -r passed suites < <(tests_in "$W/out/main.json")
all=$(git -C "$W/main" ls-files 'test/*_test.dart' | wc -l)
check "   la suite entera, otra vez con informe JSON: $suites ficheros de $all, $passed tests correctos" \
  [ "$suites" = "$all" ]

# --- C: los imports, contra el compilador ------------------------------------------

section 'C. Los imports de select-tests.py, contra el compilador de Flutter'
graph() { (cd "$W/main" && python3 infra/web/lab/check-test-graph.py --flutter "$W/flutter" >"$W/out/check-test-graph.log" 2>&1); }
check 'C. cada fichero que el compilador mete en un test esta en su cierre (check-test-graph.py)' graph
tail -4 "$W/out/check-test-graph.log" | sed 's/^/        /'

# --- B: pull requests --------------------------------------------------------------

section 'B. Pull requests: los tests que sus cambios pueden hacer cambiar'
clone "$W/pr" || exit 1
PR_BASE=$(git -C "$W/pr" rev-parse HEAD)
pull_request() { # nombre descripcion comando-que-cambia...
  local name=$1 what=$2
  shift 2
  git -C "$W/pr" reset -q --hard "$PR_BASE"
  (cd "$W/pr" && "$@") && commit_change "$W/pr" "lab: $what"
  cold "$W/pr"
  check_job "$name" "$W/pr" changed "$PR_BASE" pull_request
}
selected_count() { tr '\r' '\n' <"$W/out/$1.log" | sed -n 's/^\([0-9]*\) ficheros de test, -j.*/\1/p' | head -1; }
append_comment() { printf '\n// ci-lab: cambio de prueba\n' >>"$1"; }

pull_request pr-rule 'una regla de una funcionalidad' \
  append_comment lib/features/user_administration/domain/validation/password_rules.dart
show_steps pr-rule
check "B1. una regla de ADMINISTRACION: pasa, con $(selected_count pr-rule) ficheros de test de $all" \
  passed_job pr-rule
pull_request pr-core 'un fichero del nucleo' append_comment lib/core/error/failure.dart
show_steps pr-core
check "B2. el nucleo (failure.dart): pasa, con $(selected_count pr-core) ficheros de test" passed_job pr-core
pull_request pr-docs 'solo documentacion' sh -c 'echo cambio >>docs/WEBRTC.md'
show_steps pr-docs
docs_only() { [ "$(selected_count pr-docs)" = 5 ] && passed_job pr-docs; }
check "B3. solo docs/: pasa, con los $(selected_count pr-docs) que leen ficheros" docs_only
pull_request pr-broken 'una etiqueta que rompe un test' \
  sed -i "s/'hace instantes'/'ahora mismo'/" lib/core/presentation/format/elapsed_label.dart
check 'B4. un cambio que rompe un test elegido: el job falla en Tests' [ "$(step_rc pr-broken Tests)" = 1 ]
check '   por ese test' grep -q 'elapsed_label_test' "$W/out/pr-broken.log"
refuse '   y no llega a compilar ni a empaquetar' ran_step pr-broken Compilar
git -C "$W/pr" reset -q --hard "$PR_BASE"
echo '# lab' >>"$W/pr/pubspec.yaml" && commit_change "$W/pr" 'lab: pubspec'
pubspec_full() { [ "$(cd "$W/pr" && python3 -I infra/web/ci/select-tests.py --base "$PR_BASE" 2>/dev/null)" = all ]; }
check 'B5. un cambio en pubspec.yaml: la suite entera' pubspec_full
git -C "$W/pr" reset -q --hard "$PR_BASE"

# --- E: un fallo de compilacion solo afecta a los tests elegidos --------------------

section 'E. Un error de compilacion en un fichero: falla dentro de lo elegido'
# Ficheros de test que no cargan por un error en FICHERO (su error lo nombra); los que
# no cargan por otra cosa (el compilador de `flutter test` a veces se cae despues de
# muchos errores seguidos) van a $W/out/other-failures.
cat >"$W/out/failing.py" <<'PY'
import json, os, sys
report, root, target = sys.argv[1:4]
paths, suite_of, errors, failed = {}, {}, {}, set()
for line in open(report):
    try: e = json.loads(line)
    except ValueError: continue
    kind = e.get("type")
    if kind == "suite": paths[e["suite"]["id"]] = e["suite"]["path"]
    elif kind == "testStart": suite_of[e["test"]["id"]] = (e["test"]["suiteID"], e["test"]["name"])
    elif kind == "error" and e.get("testID") in suite_of: errors.setdefault(e["testID"], []).append(e["error"])
    elif kind == "testDone" and e.get("result") != "success":
        suite, name = suite_of[e["testID"]]
        if name.startswith("loading "):
            failed.add((os.path.relpath(paths[suite], root), "\n".join(errors.get(e["testID"], []))))
mine = sorted(path for path, error in failed if os.path.basename(target) in error)
other = sorted(f"{path}: {error.splitlines()[0] if error else '?'}" for path, error in failed if path not in mine)
print("\n".join(mine))
with open(os.path.join(os.path.dirname(report), "other-failures"), "w") as handle:
    handle.write("".join(f"{line}\n" for line in other))
PY
# fault FICHERO: un error de sintaxis al final y la suite entera, con todas las CPU
# (hasta 16 procesos: cada uno ocupa unos 400 MB).
# Los ficheros de test que no cargan (los que compilan ese fichero) tienen que estar
# entre los que select-tests.py elige para ese cambio.
fault() {
  local target=$1 selected failing outside reach
  printf '\nint ci_lab_syntax_error(\n' >>"$W/main/$target"
  commit_change "$W/main" "lab: error en $target"
  selected=$(cd "$W/main" && python3 -I infra/web/ci/select-tests.py --base HEAD^ 2>/dev/null)
  reach=$(cd "$W/main" && python3 -I - "$target" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("st", "infra/web/ci/select-tests.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
graph = module.Graph("HEAD")
print(sum(1 for test in graph.tests if sys.argv[1] in graph.closure(test)))
PY
)
  (cd "$W/main" && flutter test --no-pub -j "$FAULT_JOBS" --reporter json >"$W/out/fault.json" 2>/dev/null)
  failing=$(python3 "$W/out/failing.py" "$W/out/fault.json" "$W/main" "$target")
  outside=$(comm -23 <(sort <<<"$failing") <(sort <<<"$selected"))
  git -C "$W/main" reset -q --hard HEAD^
  check "E. $target: los $(grep -c . <<<"$failing") que no cargan ($reach lo importan) estan entre los $(grep -c . <<<"$selected") elegidos" \
    test -n "$failing" -a -z "$outside"
  [ -z "$outside" ] || echo "        fuera de la seleccion: $outside"
  [ ! -s "$W/out/other-failures" ] || sed 's/^/        no carga por otra causa: /' "$W/out/other-failures"
}
FAULT_JOBS=$(nproc)
[ "$FAULT_JOBS" -le 16 ] || FAULT_JOBS=16
fault lib/app/console/device_board/device_board_state.dart
fault lib/core/browser/local_storage_changes_stub.dart
fault lib/core/error/failure.dart
fault lib/features/user_administration/domain/validation/password_rules.dart
fault test/support/history_test_doubles.dart
fault tool/help/guide_markdown.dart

# --- D: lo que llega a main no es lo que se valido --------------------------------

section 'D. Un merge cuyo contenido difiere del validado'
cd "$W/pr" || exit 1
git checkout -qb lab-pr "$PR_BASE"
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
new_test_selected() { python3 -I infra/web/ci/select-tests.py --base "$PR_BASE" 2>/dev/null | grep -qx test/lab_pr_test.dart; }
check '   y entre sus tests esta el nuevo' new_test_selected
git checkout -q -b lab-main "$PR_BASE"
git grep -lw elapsedLabel -- lib test | xargs sed -i 's/\belapsedLabel\b/relativeAgeLabel/g'
git commit -qam 'lab: main renombra elapsedLabel mientras tanto'
check 'main sola pasa el analisis' flutter analyze --no-pub
check 'el merge no tiene conflictos de texto' git merge -q --no-edit lab-pr
refuse '   pero no compila: el push a main lo vuelve a comprobar todo y falla' flutter analyze --no-pub
check '   el arbol de main no es el que se valido' [ "$(git rev-parse 'HEAD^{tree}')" != "$(git rev-parse 'lab-pr^{tree}')" ]
cd "$W/src" || exit 1

# --- H: la compilacion falla --------------------------------------------------------

section 'H. La compilacion falla'
sed -i 's#https://api-soporte#http://api-soporte#' "$W/main/config/production.json"
says 'build-web.sh no compila con otra configuracion: el job falla y no hay artefacto' 'config/production.json' \
  sh -c "cd '$W/main' && infra/web/ci/build-web.sh"
git -C "$W/main" checkout -q config/production.json

# --- I: el artefacto falta o no es el comprobado -------------------------------------

section 'I. Artefacto ausente o invalido (sin conectar con nadie)'
sha=$(cut -d' ' -f1 "$W/artifact-main/web.tar.gz.sha256")
deploy_with() { # artefacto sha256
  VPS_HOST=127.0.0.1 VPS_SSH_KNOWN_HOSTS='127.0.0.1 ssh-ed25519 AAAA' VPS_SSH_PRIVATE_KEY=no-es-una-clave \
    GITHUB_STEP_SUMMARY=/dev/null infra/web/ci/deploy-over-ssh.sh "$1" "$(git rev-parse HEAD)" "$2"
}
says 'un artefacto que no existe no se envia' 'no es el que paso las comprobaciones' deploy_with "$W/nada.tar.gz" "$sha"
cp "$W/artifact-main/web.tar.gz" "$W/out/changed.tar.gz"
printf 'X' | dd of="$W/out/changed.tar.gz" bs=1 seek=100 conv=notrunc status=none
says 'un artefacto alterado no se envia' 'no es el que paso las comprobaciones' deploy_with "$W/out/changed.tar.gz" "$sha"
says 'el bueno con el SHA-256 de otra ejecucion no se envia' 'no es el que paso las comprobaciones' \
  deploy_with "$W/artifact-main/web.tar.gz" "$(printf 'b%.0s' {1..64})"
says '   el bueno pasa esa comprobacion (y se para en la clave falsa)' 'no es una clave privada' \
  deploy_with "$W/artifact-main/web.tar.gz" "$sha"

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

section 'O. Cambios en el workflow que check-workflow.py detecta'
cp .github/workflows/deploy.yml "$W/out/deploy.yml.bak"
mutation() { # descripcion texto-esperado expresion-sed
  cp "$W/out/deploy.yml.bak" .github/workflows/deploy.yml
  sed -i "$3" .github/workflows/deploy.yml
  says "$1" "$2" python3 infra/web/lab/check-workflow.py
}
mutation 'desplegar aunque check falle (always())' 'FAIL deploy sin funcion de estado' \
  "s/      github.ref == 'refs\/heads\/main' && (/      always() \&\& github.ref == 'refs\/heads\/main' \&\& (/"
mutation 'un push a main con los tests elegidos' 'FAIL push: TEST_SCOPE=all' \
  "s/TEST_SCOPE: .*/TEST_SCOPE: changed/"
mutation 'saltarse los tests con una condicion' 'FAIL check: solo la subida del artefacto tiene condicion' \
  "s/^      - name: Tests$/      - name: Tests\n        if: github.event_name == 'push'/"
mutation 'volver a varios runners en paralelo' 'FAIL check sin matriz' \
  "s/^    timeout-minutes: 30$/    timeout-minutes: 30\n    strategy:\n      matrix:\n        shard: [1, 2]/"
cp "$W/out/deploy.yml.bak" .github/workflows/deploy.yml

if [ -n "${LAB_OUT:-}" ]; then
  mkdir -p "$LAB_OUT" && cp "$W"/out/*.steps "$W"/out/*.log "$W/out/main.json" "$LAB_OUT/" 2>/dev/null
fi
printf '\n%s comprobaciones, %s fallidas\n' "$count" "$failures"
[ "$failures" = 0 ]
