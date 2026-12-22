#!/usr/bin/env python3
"""Compara los imports de select-tests.py con lo que compila Flutter para cada test.

    flutter pub get
    python3 infra/web/lab/check-test-graph.py [--flutter DIR] [--jobs N]

Para cada fichero de test, el compilador de Flutter (frontend_server, el mismo que usa
`flutter test`, con target flutter) escribe un depfile: todos los ficheros que entran
en ese programa. Cada fichero del repositorio que aparece ahi tiene que estar en el
cierre que calcula select-tests.py; si falta uno, la seleccion podria dejar fuera un
test que cambia, y la comprobacion falla.

Lo contrario no es un fallo: select-tests.py sigue las dos ramas de un import
condicional, y el compilador solo la de la plataforma (la web no entra en `flutter
test`). Se listan para verlas.

Necesita un arbol limpio en los .dart: select-tests.py lee git y el compilador, el
disco. No escribe en el repositorio (los .dill van a un directorio temporal).
"""

import argparse
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


def load_selector():
    spec = importlib.util.spec_from_file_location("select_tests", os.path.join(ROOT, "infra/web/ci/select-tests.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def flutter_root(given):
    if given:
        return os.path.abspath(given)
    found = shutil.which("flutter")
    if not found:
        sys.exit("check-test-graph: no encuentro flutter; usa --flutter")
    return os.path.dirname(os.path.dirname(os.path.realpath(found)))


def parse_depfile(text):
    """Las dependencias de un depfile de Ninja: espacios escapados con \\, y en
    Windows tambien las barras dobladas."""
    tokens, current, i = [], [], 0
    while i < len(text):
        c = text[i]
        if c == "\\" and i + 1 < len(text) and text[i + 1] in " \\":
            current.append(text[i + 1])
            i += 2
            continue
        if c in " \n\r\t":
            if current:
                tokens.append("".join(current))
                current = []
        else:
            current.append(c)
        i += 1
    if current:
        tokens.append("".join(current))
    if not tokens or not tokens[0].endswith(":"):
        raise ValueError("depfile sin salida")
    return tokens[1:]


def repo_relative(path):
    absolute = os.path.normcase(os.path.abspath(path))
    root = os.path.normcase(ROOT)
    if not absolute.startswith(root + os.sep):
        return None
    return os.path.relpath(absolute, root).replace(os.sep, "/")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--flutter", help="directorio del SDK de Flutter (por defecto, el del PATH)")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    options = parser.parse_args()

    dirty = subprocess.run(["git", "status", "--porcelain", "--", "*.dart", "pubspec.yaml"],
                           cwd=ROOT, capture_output=True, text=True).stdout.strip()
    if dirty:
        sys.exit(f"check-test-graph: hay .dart sin confirmar; select-tests.py lee git:\n{dirty}")
    config = os.path.join(ROOT, ".dart_tool", "package_config.json")
    if not os.path.isfile(config):
        sys.exit("check-test-graph: falta .dart_tool/package_config.json (flutter pub get)")

    flutter = flutter_root(options.flutter)
    sdk_bin = os.path.join(flutter, "bin", "cache", "dart-sdk", "bin")
    runtime = os.path.join(sdk_bin, "dartaotruntime.exe" if os.name == "nt" else "dartaotruntime")
    snapshot = os.path.join(sdk_bin, "snapshots", "frontend_server_aot.dart.snapshot")
    patched = os.path.join(flutter, "bin", "cache", "artifacts", "engine", "common", "flutter_patched_sdk")
    for needed in (runtime, snapshot, patched):
        if not os.path.exists(needed):
            sys.exit(f"check-test-graph: no existe {needed}")

    selector = load_selector()
    graph = selector.Graph("HEAD")
    work = tempfile.mkdtemp(prefix="check-test-graph-")

    def compile_test(index_and_test):
        index, test = index_and_test
        dill = os.path.join(work, f"{index}.dill")
        depfile = os.path.join(work, f"{index}.d")
        result = subprocess.run([
            runtime, snapshot, f"--sdk-root={patched}{os.sep}", "--target=flutter",
            "--no-print-incremental-dependencies", f"--packages={config}",
            f"--output-dill={dill}", f"--depfile={depfile}", os.path.join(ROOT, test),
        ], cwd=ROOT, capture_output=True, text=True)
        if result.returncode != 0 or not os.path.isfile(depfile):
            return test, None, (result.stdout + result.stderr).strip()[-600:]
        with open(depfile, encoding="utf-8") as handle:
            deps = parse_depfile(handle.read())
        os.unlink(dill)
        return test, {r for r in map(repo_relative, deps) if r}, None

    try:
        with ThreadPoolExecutor(max_workers=options.jobs) as pool:
            results = list(pool.map(compile_test, enumerate(graph.tests)))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    failures, extra_total, compared = 0, {}, 0
    for test, compiled, error in results:
        if compiled is None:
            failures += 1
            print(f"FAIL {test}: no compila\n{error}")
            continue
        compared += 1
        closure = graph.closure(test)
        missing = sorted(compiled - closure)
        if missing:
            failures += 1
            print(f"FAIL {test}: el compilador usa {missing} y select-tests.py no lo sabe")
        for path in sorted(closure - compiled):
            extra_total.setdefault(path, 0)
            extra_total[path] += 1
    print(f"{compared} de {len(graph.tests)} tests compilados; ficheros del repositorio por test, "
          f"segun el compilador: {min(len(c) for _, c, _ in results if c)}-"
          f"{max(len(c) for _, c, _ in results if c)}")
    if extra_total:
        print("Ficheros que select-tests.py cuenta de mas (ramas de imports condicionales):")
        for path, count in sorted(extra_total.items()):
            print(f"  {path}: en {count} test(s)")
    print("Todo correcto" if not failures else f"{failures} fallo(s)")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
