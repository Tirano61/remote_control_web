#!/usr/bin/env python3
"""Que tests habria ejecutado select-tests.py en cada pull request ya fusionada.

    python3 infra/web/lab/replay-selection.py [--ref origin/main] [--last N]
                                              [--report INFORME.json]

Para cada merge de la historia de primer padre de REF, compara el merge con su primer
padre (lo mismo que ve una pull request: sus cambios sobre la base) y aplica
select-tests.py de este checkout a aquel arbol. Solo lee git.

Con --report (un informe de `flutter test --file-reporter json:...` de la suite
entera, por ejemplo el del laboratorio), estima tambien que parte del tiempo de la
suite supone cada seleccion: la duracion de cada fichero, de que empieza a cargarse a
su ultimo test. Un fichero que ya no existe cuenta como la mediana. Es una estimacion:
usa las duraciones de hoy para arboles de entonces.
"""

import argparse
import importlib.util
import json
import os
import statistics
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


def load_selector():
    spec = importlib.util.spec_from_file_location("select_tests", os.path.join(ROOT, "infra/web/ci/select-tests.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def durations(report):
    """{test/...: segundos} de un informe JSON de flutter test."""
    paths, start, last, suite_of = {}, {}, {}, {}
    with open(report, encoding="utf-8") as handle:
        for line in handle:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            kind = event.get("type")
            if kind == "suite":
                paths[event["suite"]["id"]] = event["suite"]["path"].replace("\\", "/")
            elif kind == "testStart":
                # El primero de cada suite es "loading ...": la carga cuenta.
                suite = suite_of[event["test"]["id"]] = event["test"]["suiteID"]
                start[suite] = min(start.get(suite, event["time"]), event["time"])
            elif kind == "testDone" and event["testID"] in suite_of:
                # testDone no trae la suite: se cruza con su testStart.
                suite = suite_of[event["testID"]]
                last[suite] = max(last.get(suite, 0), event["time"])
    absolute = list(paths.values())
    if not absolute:
        sys.exit(f"replay-selection: {report} no tiene suites")
    prefix = os.path.commonpath(absolute).replace("\\", "/")
    root = prefix[:prefix.rindex("/test")] if "/test" in prefix else prefix
    result = {}
    for suite, path in paths.items():
        if suite in start and suite in last:
            result[os.path.relpath(path, root).replace("\\", "/")] = (last[suite] - start[suite]) / 1000
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--ref", default="origin/main")
    parser.add_argument("--last", type=int, default=0, help="solo los N merges mas recientes")
    parser.add_argument("--report", help="informe JSON de la suite entera, para estimar tiempos")
    options = parser.parse_args()

    selector = load_selector()
    merges = subprocess.run(["git", "rev-list", "--first-parent", "--merges", options.ref], cwd=ROOT,
                            capture_output=True, text=True, check=True).stdout.split()
    if options.last:
        merges = merges[:options.last]
    seconds = durations(options.report) if options.report else {}
    median = statistics.median(seconds.values()) if seconds else 1.0

    rows, fractions = [], []
    for merge in reversed(merges):
        subject = subprocess.run(["git", "log", "-1", "--format=%s", merge], cwd=ROOT, capture_output=True,
                                 text=True, check=True).stdout.strip()
        title = subject.replace("Merge pull request ", "").split(" from ")[0]
        branch = subject.split(" from ")[-1].split("/", 1)[-1] if " from " in subject else subject
        tests, why = selector.select(f"{merge}^1", merge)
        everything = selector.Graph(merge).tests
        if tests is None:
            label, fraction = f"todos ({len(everything)}): {why[0].split(':')[0]}", 1.0
        else:
            total = sum(seconds.get(t, median) for t in everything)
            fraction = sum(seconds.get(t, median) for t in tests) / total if total else 0.0
            label = f"{len(tests)} de {len(everything)}"
        fractions.append(fraction)
        rows.append((title, branch[:44], label, fraction))

    width = max(len(r[2]) for r in rows)
    for title, branch, label, fraction in rows:
        estimate = f"{fraction * 100:5.1f} %" if seconds else ""
        print(f"{title:>4} {branch:<44} {label:<{width}} {estimate}")
    full = sum(1 for f in fractions if f == 1.0)
    print(f"\n{len(rows)} pull requests: {full} con la suite entera, {len(rows) - full} con una parte")
    if seconds:
        partial = [f for f in fractions if f < 1.0]
        print(f"tiempo de tests, respecto de la suite entera: media {statistics.mean(fractions) * 100:.0f} %, "
              f"mediana {statistics.median(fractions) * 100:.0f} %"
              + (f"; solo las parciales: media {statistics.mean(partial) * 100:.0f} %, "
                 f"mediana {statistics.median(partial) * 100:.0f} %" if partial else ""))


if __name__ == "__main__":
    main()
