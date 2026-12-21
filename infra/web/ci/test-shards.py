#!/usr/bin/env python3
"""Reparte los ficheros de test entre los shards del CI, por su duracion.

    python3 infra/web/ci/test-shards.py --total N              # el reparto, comprobado
    python3 infra/web/ci/test-shards.py --total N --index I    # los ficheros del shard I
    python3 infra/web/ci/test-shards.py --update-weights INFORME.json

Cada fichero `*_test.dart` de `test/`, los que `flutter test` ejecuta sin argumentos,
va a exactamente un shard. El reparto solo decide cuanto tarda cada shard, nunca que
tests se ejecutan: un fichero nuevo o una duracion vieja desequilibran, no dejan nada
fuera.

Las duraciones (segundos) estan en test-weights.tsv. Un fichero que no aparece ahi
cuenta como la mediana. Para medirlas de nuevo:

    flutter test -j 1 --file-reporter json:/tmp/informe.json
    python3 infra/web/ci/test-shards.py --update-weights /tmp/informe.json

Solo la biblioteca estandar: el runner ya tiene python3.
"""

import argparse
import json
import os
import statistics
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
WEIGHTS = os.path.join(ROOT, "infra", "web", "ci", "test-weights.tsv")

# Lo que cuesta cargar y compilar un fichero, ademas de sus tests (medido: unos 0,3 s
# por fichero en un runner de 2 vCPU, en el laboratorio).
LOAD_SECONDS = 0.4


def fail(message):
    sys.exit(f"test-shards: {message}")


def discover():
    """Lo mismo que _findTests de flutter_tools 3.41: todo `test/` sin seguir enlaces
    a directorios, y lo que termina en `_test.dart` y es un fichero."""
    base = os.path.join(ROOT, "test")
    if not os.path.isdir(base):
        fail("no existe test/")
    found = []
    for directory, _, files in os.walk(base, followlinks=False):
        for name in files:
            path = os.path.join(directory, name)
            if name.endswith("_test.dart") and os.path.isfile(path):
                found.append(os.path.relpath(path, ROOT).replace(os.sep, "/"))
    if not found:
        fail("test/ no tiene ningun *_test.dart")
    return sorted(found)


def tracked():
    """Los *_test.dart que git conoce: una segunda lista, hecha de otra forma."""
    result = subprocess.run(
        ["git", "ls-files", "-z", "--", "test/*_test.dart"],
        cwd=ROOT, capture_output=True,
    )
    if result.returncode != 0:
        fail(f"git ls-files fallo: {result.stderr.decode(errors='replace').strip()}")
    return sorted(path for path in result.stdout.decode().split("\0") if path)


def read_weights():
    weights = {}
    if not os.path.isfile(WEIGHTS):
        return weights
    with open(WEIGHTS, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            try:
                path, seconds = line.split("\t")
                weights[path] = float(seconds)
            except ValueError:
                fail(f"{os.path.relpath(WEIGHTS, ROOT)}:{number}: se esperaba RUTA<TAB>SEGUNDOS")
    return weights


def split(files, total):
    """Mayor primero al shard con menos carga (LPT). Determinista: a igual duracion,
    por ruta; a igual carga, el shard de menor indice."""
    known = read_weights()
    default = statistics.median(known.values()) if known else 1.0
    cost = {path: known.get(path, default) + LOAD_SECONDS for path in files}
    shards = [[] for _ in range(total)]
    loads = [0.0] * total
    for path in sorted(files, key=lambda p: (-cost[p], p)):
        target = min(range(total), key=lambda i: (loads[i], i))
        shards[target].append(path)
        loads[target] += cost[path]
    unknown = [path for path in files if path not in known]
    return [sorted(shard) for shard in shards], loads, unknown


def check(files, shards):
    """Cada fichero en un shard y solo en uno, ningun shard vacio."""
    seen = {}
    for index, shard in enumerate(shards):
        if not shard:
            fail(f"el shard {index} no tiene ningun fichero: sobran shards")
        for path in shard:
            if path in seen:
                fail(f"{path} esta en los shards {seen[path]} y {index}")
            seen[path] = index
    missing = sorted(set(files) - set(seen))
    extra = sorted(set(seen) - set(files))
    if missing or extra:
        fail(f"el reparto no cubre los tests: faltan {missing}, sobran {extra}")


def update_weights(report):
    """Duracion de cada fichero: del primer test que empieza al ultimo que termina,
    sin la carga (en un informe de `flutter test -j 1`)."""
    suites, tests, first, last = {}, {}, {}, {}
    with open(report, encoding="utf-8") as handle:
        for line in handle:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            kind = event.get("type")
            if kind == "suite":
                suites[event["suite"]["id"]] = event["suite"]["path"]
            elif kind == "testStart":
                test = event["test"]
                tests[test["id"]] = (test["suiteID"], test["name"].startswith("loading "))
                if not tests[test["id"]][1]:
                    first.setdefault(test["suiteID"], event["time"])
            elif kind == "testDone" and event["testID"] in tests:
                suite, loading = tests[event["testID"]]
                if not loading:
                    last[suite] = event["time"]
    lines = []
    for suite, path in suites.items():
        relative = os.path.relpath(os.path.abspath(path), ROOT).replace(os.sep, "/")
        if relative.startswith("../") or not relative.startswith("test/"):
            fail(f"{path} no es de este checkout: el informe se hace aqui mismo")
        seconds = (last.get(suite, 0) - first.get(suite, 0)) / 1000
        lines.append(f"{relative}\t{max(seconds, 0):.1f}")
    if not lines:
        fail(f"{report} no tiene ningun suite")
    with open(WEIGHTS, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("# Segundos de cada fichero de test, sin la carga: `test-shards.py --help`\n")
        handle.write("\n".join(sorted(lines)) + "\n")
    print(f"{len(lines)} ficheros en {os.path.relpath(WEIGHTS, ROOT)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--total", type=int)
    parser.add_argument("--index", type=int)
    parser.add_argument("--update-weights", metavar="INFORME")
    options = parser.parse_args()

    if options.update_weights:
        update_weights(options.update_weights)
        return
    if options.total is None or options.total < 1:
        fail("--total tiene que ser un entero mayor que 0")
    if options.index is not None and not 0 <= options.index < options.total:
        fail(f"--index tiene que estar entre 0 y {options.total - 1}")

    files = discover()
    if files != tracked():
        fail("los *_test.dart de test/ no son los que conoce git: "
             f"{sorted(set(files) ^ set(tracked()))}")
    shards, loads, unknown = split(files, options.total)
    check(files, shards)

    if options.index is not None:
        print("\n".join(shards[options.index]))
        return
    print(f"{len(files)} ficheros de test en {options.total} shard(s):")
    for index, shard in enumerate(shards):
        print(f"  shard {index}: {len(shard):3d} ficheros, {loads[index]:6.1f} s estimados")
    if unknown:
        print(f"  sin duracion medida (cuentan como la mediana): {len(unknown)}")


if __name__ == "__main__":
    main()
