#!/usr/bin/env python3
"""Comprueba select-tests.py y run-tests.sh en un repositorio de juguete, sin Flutter.

    python3 infra/web/lab/check-select-tests.py

Crea un paquete Dart minimo en un directorio temporal, con git, y comprueba que tests
elige select-tests.py para cada clase de cambio, que entiende las directivas
retorcidas y que, ante la duda, pide la suite entera. Despues, en Linux, ejecuta
run-tests.sh con un `flutter` falso que solo anota sus argumentos. No escribe en el
repositorio.
"""

import os
import shutil
import stat
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
SCRIPTS = ("infra/web/ci/select-tests.py", "infra/web/ci/run-tests.sh")
IO = "test/io_test.dart"

failures = 0


def check(what, ok, detail=""):
    global failures
    failures += 0 if ok else 1
    print(f"{'ok  ' if ok else 'FAIL'} {what}{f'  ({detail})' if detail and not ok else ''}")


BASE_FILES = {
    "pubspec.yaml": "name: toy\n",
    "pubspec.lock": "# lock\n",
    "analysis_options.yaml": "# lints\n",
    "lib/a.dart": "import 'b.dart';\n\nint a() => b();\n",
    "lib/b.dart": "int b() => 1;\n",
    "lib/c.dart": "library;\n\npart 'c_part.dart';\n",
    "lib/c_part.dart": "part of 'c.dart';\n\nint c() => 3;\n",
    "lib/cond.dart": "export 'cond_stub.dart'\n    if (dart.library.js_interop) 'cond_web.dart';\n",
    "lib/cond_stub.dart": "int cond() => 0;\n",
    "lib/cond_web.dart": "int cond() => 1;\n",
    "lib/unused.dart": "int unused() => 0;\n",
    "test/a_test.dart": "import 'package:toy/a.dart';\n\nvoid main() => a();\n",
    "test/c_test.dart": "import 'package:toy/c.dart';\n\nvoid main() => c();\n",
    "test/cond_test.dart": "import 'package:toy/cond.dart';\n\nvoid main() => cond();\n",
    "test/helpers/fake.dart": "import 'package:toy/b.dart';\n\nint fake() => b();\n",
    "test/helper_test.dart": "import 'helpers/fake.dart';\n\nvoid main() => fake();\n",
    IO: "import 'dart:io';\n\nvoid main() => File('docs/x.md').readAsStringSync();\n",
    "test/tool_test.dart": "import '../tool/gen.dart';\n\nvoid main() => gen();\n",
    "tool/gen.dart": "int gen() => 0;\n",
    "tool/README.md": "tool\n",
    "docs/x.md": "doc\n",
    "web/index.html": "<html></html>\n",
    "config/production.json": "{}\n",
    "assets/logo.png": "png\n",
    ".github/workflows/deploy.yml": "name: Web\n",
    "infra/web/ci/build-web.sh": "#!/bin/bash\n",
    "infra/web/lab/lab.sh": "#!/bin/bash\n",
    "infra/web/nginx/site.conf": "server {}\n",
    "README.md": "toy\n",
}


class Repo:
    def __init__(self):
        self.path = tempfile.mkdtemp(prefix="check-select-tests-")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "lab@example.net")
        self.git("config", "user.name", "lab")
        for path, text in BASE_FILES.items():
            self.write(path, text)
        for script in SCRIPTS:
            target = os.path.join(self.path, script)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy(os.path.join(ROOT, script), target)
        self.base = self.original = self.commit("base")

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.path, check=True, capture_output=True,
                              text=True).stdout.strip()

    def write(self, path, text):
        target = os.path.join(self.path, path)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", message)
        return self.git("rev-parse", "HEAD")

    def reset(self):
        self.git("reset", "-q", "--hard", self.base)
        self.git("clean", "-qfdx")

    def select(self, base=None):
        result = subprocess.run([sys.executable, "-I", "infra/web/ci/select-tests.py", "--base",
                                 self.base if base is None else base],
                                cwd=self.path, capture_output=True, text=True)
        lines = [line for line in result.stdout.splitlines() if line]
        return result.returncode, lines, result.stderr

    def change(self, edits=None, removals=()):
        self.reset()
        for path, text in (edits or {}).items():
            self.write(path, text)
        for path in removals:
            os.unlink(os.path.join(self.path, path))
        self.commit("change")
        return self.select()


def expect(repo, what, edits, expected, removals=(), stderr_has=None):
    code, lines, err = repo.change(edits, removals)
    ok = code == 0 and sorted(lines) == sorted(expected) and (stderr_has is None or stderr_has in err)
    check(what, ok, f"exit {code}, {lines}, {err.strip()[-300:]}")


def expect_full(repo, what, edits, removals=()):
    code, lines, err = repo.change(edits, removals)
    check(what, code == 0 and lines == ["all"], f"exit {code}, {lines}, {err.strip()[-200:]}")


def selection_checks(repo):
    print("== Cambios en .dart: los tests que los alcanzan, y siempre el que lee ficheros")
    expect(repo, "lib/b.dart: los que la importan, tambien por un helper de test",
           {"lib/b.dart": "int b() => 2;\n"}, ["test/a_test.dart", "test/helper_test.dart", IO])
    expect(repo, "un part: los tests de su libreria", {"lib/c_part.dart": "part of 'c.dart';\n\nint c() => 4;\n"},
           ["test/c_test.dart", IO])
    expect(repo, "la rama web de un export condicional cuenta", {"lib/cond_web.dart": "int cond() => 2;\n"},
           ["test/cond_test.dart", IO])
    expect(repo, "un test cambiado", {"test/a_test.dart": "import 'package:toy/a.dart';\n\nvoid main() { a(); }\n"},
           ["test/a_test.dart", IO])
    expect(repo, "un helper de test", {"test/helpers/fake.dart": "import 'package:toy/b.dart';\n\nint fake() => 0;\n"},
           ["test/helper_test.dart", IO])
    expect(repo, "un .dart de tool/ que importa un test", {"tool/gen.dart": "int gen() => 1;\n"},
           ["test/tool_test.dart", IO])
    expect(repo, "un test nuevo", {"test/new_test.dart": "void main() {}\n"}, ["test/new_test.dart", IO])
    expect(repo, "un .dart que ningun test alcanza: solo el que lee ficheros",
           {"lib/unused.dart": "int unused() => 1;\n"}, [IO])
    expect(repo, "borrar un .dart que se sigue importando: lo alcanzan, siempre", {},
           ["test/a_test.dart", "test/helper_test.dart", IO], removals=["lib/b.dart"])
    expect(repo, "un paquete sin revisar: sus tests siempre, y lo dice",
           {"lib/b.dart": "import 'package:yaml/yaml.dart';\n\nint b() => 1;\n", "docs/x.md": "otro\n"},
           ["test/a_test.dart", "test/helper_test.dart", IO], stderr_has="package:yaml")

    print("== Lo que solo se lee como fichero: el test que lee ficheros")
    for path in ("docs/x.md", "web/index.html", "config/production.json", "tool/README.md",
                 "infra/web/lab/lab.sh", "infra/web/nginx/site.conf", "README.md"):
        expect(repo, path, {path: "cambiado\n"}, [IO])

    print("== La suite entera")
    for path in ("pubspec.yaml", "pubspec.lock", "analysis_options.yaml", "assets/logo.png",
                 ".github/workflows/deploy.yml", "infra/web/ci/build-web.sh", "test/fixtures/data.json",
                 "test/flutter_test_config.dart", "lib/data.json", "Makefile", ".metadata"):
        expect_full(repo, path, {path: "cambiado\n"})
    expect_full(repo, "un cambio de .dart junto a uno de pubspec",
                {"lib/b.dart": "int b() => 2;\n", "pubspec.yaml": "name: toy\n# x\n"})
    expect_full(repo, "borrar un asset", {}, removals=["assets/logo.png"])
    repo.reset()
    for base, what in (("", "sin commit base"), ("0" * 40, "base nula (primer push)"),
                       ("1" * 40, "base que no esta en el historial")):
        code, lines, _ = repo.select(base)
        check(what, code == 0 and lines == ["all"], f"exit {code}, {lines}")
    code, lines, err = repo.select(repo.base)
    check("sin cambios: ningun test, sin pedir la suite", code == 0 and lines == [] and "ningun fichero" in err,
          f"{lines} {err}")


TRICKY = {
    "lib/tricky.dart": """\
// Cabecera con import 'falso.dart'; en un comentario.
/* Un bloque /* anidado */ con
import 'tambien_falso.dart';
*/
@pragma('vm:entry-point')
library tricky;

import 'cond_stub.dart'
    if (dart.library.io == 'true') 'cond_web.dart'
    as cond show cond;
import r'a.dart' deferred as lazy;
export 'b' '.dart' hide b;
part 'tricky_part.dart';

const text = 'import "no.dart";';
""",
    "lib/tricky_part.dart": "part of 'tricky.dart';\n",
    "test/tricky_test.dart": "@TestOn('vm')\nlibrary;\n\nimport 'package:toy/tricky.dart';\n\nvoid main() {}\n",
}


def with_base(repo, files):
    """Una base nueva: la original mas estos ficheros."""
    repo.base = repo.original
    repo.reset()
    for path, text in files.items():
        repo.write(path, text)
    repo.base = repo.commit("base con ficheros de prueba")


def parser_checks(repo):
    print("== Directivas retorcidas (ya en la base; el cambio es otro)")
    docs = {"docs/x.md": "otro\n"}
    with_base(repo, TRICKY)
    expect(repo, "comentarios, anotaciones, condiciones con cadenas, raw, adyacentes: tricky_test no es 'siempre'",
           docs, [IO])
    expect(repo, "y sigue cada URI: b.dart por el export de cadenas adyacentes", {"lib/b.dart": "int b() => 9;\n"},
           ["test/a_test.dart", "test/helper_test.dart", "test/tricky_test.dart", IO])
    expect(repo, "la rama de un import condicional con condicion ==", {"lib/cond_web.dart": "int cond() => 9;\n"},
           ["test/cond_test.dart", "test/tricky_test.dart", IO])
    expect(repo, "y el part", {"lib/tricky_part.dart": "part of 'tricky.dart';\n// x\n"},
           ["test/tricky_test.dart", IO])
    with_base(repo, {**TRICKY, "lib/tricky.dart": TRICKY["lib/tricky.dart"] + "const s = '''\nimport 'z.dart';\n''';\n"})
    expect(repo, "una linea con forma de directiva despues de las directivas: siempre (por si acaso)", docs,
           ["test/tricky_test.dart", IO], stderr_has="no se entienden")
    with_base(repo, {"lib/a.dart": "import 'b.dart\n\nint a() => 1;\n"})
    expect(repo, "una cadena sin cerrar en las directivas: siempre", docs, ["test/a_test.dart", IO])
    with_base(repo, {"lib/a.dart": "import '${'b'}.dart';\n\nint a() => 1;\n"})
    expect(repo, "una URI con interpolacion: siempre", docs, ["test/a_test.dart", IO])
    with_base(repo, {"lib/a.dart": "import '../../outside.dart';\n\nint a() => 1;\n"})
    expect(repo, "una ruta que sale del repositorio: siempre", docs, ["test/a_test.dart", IO])
    with_base(repo, {"lib/a.dart": "import 'package:other/x.dart';\n\nint a() => 1;\n"})
    expect(repo, "un paquete sin revisar: siempre", docs, ["test/a_test.dart", IO], stderr_has="package:other")
    with_base(repo, {"lib/a.dart": "import 'file:///etc/x.dart';\n\nint a() => 1;\n"})
    expect(repo, "otro esquema de URI: siempre", docs, ["test/a_test.dart", IO])
    repo.base = repo.original


def run_tests_checks(repo):
    print("== run-tests.sh, con un flutter falso")
    # Fuera del repositorio: reset() hace git clean.
    outside = tempfile.mkdtemp(prefix="check-select-tests-bin-")
    fake = os.path.join(outside, "bin")
    os.makedirs(fake)
    log = os.path.join(outside, "flutter-args")
    with open(os.path.join(fake, "flutter"), "w", encoding="utf-8", newline="\n") as handle:
        handle.write(f'#!/bin/sh\necho "$*" >>"{log}"\nexit ${{FAKE_FLUTTER_EXIT:-0}}\n')
    os.chmod(os.path.join(fake, "flutter"), 0o755)

    def run(env):
        if os.path.exists(log):
            os.unlink(log)
        summary = os.path.join(outside, "summary")
        if os.path.exists(summary):
            os.unlink(summary)
        full_env = {"PATH": f"{fake}:{os.environ['PATH']}", "HOME": os.environ.get("HOME", "/tmp"),
                    "GITHUB_STEP_SUMMARY": summary, "TEST_CONCURRENCY": "2", **env}
        result = subprocess.run(["bash", "infra/web/ci/run-tests.sh"], cwd=repo.path, env=full_env,
                                capture_output=True, text=True)
        calls = open(log, encoding="utf-8").read().splitlines() if os.path.exists(log) else []
        written = open(summary, encoding="utf-8").read() if os.path.exists(summary) else ""
        return result.returncode, calls, result.stdout + result.stderr, written

    # Un cambio en lib/b.dart, commit encima de base.
    repo.reset()
    repo.write("lib/b.dart", "int b() => 5;\n")
    repo.commit("change")
    files = "test/a_test.dart test/helper_test.dart test/io_test.dart"

    code, calls, _, summary = run({})
    check("sin TEST_SCOPE: la suite entera, sin ficheros", code == 0 and calls == ["test --no-pub -j 2"]
          and "suite completa" in summary, str(calls))
    code, calls, _, summary = run({"TEST_SCOPE": "changed", "BASE": repo.base, "GITHUB_EVENT_NAME": "pull_request"})
    check("pull request: los ficheros elegidos", code == 0 and calls == [f"test --no-pub -j 2 {files}"]
          and "3 ficheros" in summary, str(calls))
    for event in ("push", "workflow_dispatch", "schedule"):
        code, calls, _, _ = run({"TEST_SCOPE": "changed", "BASE": repo.base, "GITHUB_EVENT_NAME": event})
        check(f"{event} con TEST_SCOPE=changed: la suite entera", code == 0 and calls == ["test --no-pub -j 2"],
              str(calls))
    code, calls, _, _ = run({"TEST_SCOPE": "changed", "BASE": "", "GITHUB_EVENT_NAME": "pull_request"})
    check("pull request sin BASE: la suite entera", code == 0 and calls == ["test --no-pub -j 2"], str(calls))
    code, calls, _, _ = run({"TEST_SCOPE": "changed", "BASE": repo.git("rev-parse", "HEAD")})
    check("sin cambios: no llama a flutter y termina bien", code == 0 and calls == [], str(calls))
    code, calls, _, _ = run({"TEST_SCOPE": "changed", "BASE": repo.base, "FAKE_FLUTTER_EXIT": "1"})
    check("un test que falla hace fallar el paso", code == 1 and len(calls) == 1, f"exit {code}")
    code, calls, _, _ = run({"FAKE_FLUTTER_EXIT": "1"})
    check("tambien con la suite entera", code == 1, f"exit {code}")
    code, calls, _, _ = run({"TEST_SCOPE": "todo"})
    check("TEST_SCOPE desconocido: error, sin tests", code != 0 and calls == [], f"exit {code}")
    code, calls, _, _ = run({"TEST_CONCURRENCY": "0"})
    check("TEST_CONCURRENCY no valido: error", code != 0 and calls == [], f"exit {code}")

    selector = os.path.join(repo.path, SCRIPTS[0])
    original = open(selector, encoding="utf-8").read()
    with open(selector, "w", encoding="utf-8") as handle:
        handle.write("raise SystemExit(3)\n")
    code, calls, output, _ = run({"TEST_SCOPE": "changed", "BASE": repo.base, "GITHUB_EVENT_NAME": "pull_request"})
    check("si select-tests.py falla: aviso y la suite entera",
          code == 0 and calls == ["test --no-pub -j 2"] and "::warning::" in output, str(calls))
    with open(selector, "w", encoding="utf-8") as handle:
        handle.write("print('test/a_test.dart')\nprint('all')\n")
    code, calls, _, _ = run({"TEST_SCOPE": "changed", "BASE": repo.base})
    check("'all' solo pide la suite entera si es la unica linea",
          calls == ["test --no-pub -j 2 test/a_test.dart all"], str(calls))
    with open(selector, "w", encoding="utf-8") as handle:
        handle.write(original)
    shutil.rmtree(outside)


def main():
    repo = Repo()
    try:
        selection_checks(repo)
        parser_checks(repo)
        if os.name == "nt":
            print("== run-tests.sh: solo en Linux (necesita bash y python3)")
        else:
            run_tests_checks(repo)
    finally:
        def unlock(function, path, _):
            os.chmod(path, stat.S_IWRITE)
            function(path)
        shutil.rmtree(repo.path, onerror=unlock)
    print(f"\n{'Todo correcto' if not failures else f'{failures} comprobacion(es) fallida(s)'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
