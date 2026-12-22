#!/usr/bin/env python3
"""Elige los tests de una pull request: los que sus cambios pueden hacer cambiar.

    python3 infra/web/ci/select-tests.py --base BASE [--head HEAD]

Imprime en stdout un fichero de test por linea (ninguno, si ningun test puede cambiar),
o la sola palabra `all` cuando hay que ejecutar la suite entera. En stderr dice por
que. Lee el arbol de HEAD (por defecto, el commit actual) desde git, no del disco.

Por que basta con los imports: un fichero de test es un programa formado por el
propio fichero y lo que importa, directa o indirectamente (import, export, part,
tambien las ramas de un import condicional). Si ninguno de esos ficheros cambia, el
programa es el mismo que en BASE, que paso la suite entera en main. Lo que un test
puede usar sin importarlo lo cubren estas reglas, todas hacia ejecutar mas:

  * Cambia un .dart: los tests que lo alcanzan, y el propio test si lo es.
  * Tests que leen ficheros (los que alcanzan dart:io, dart:isolate, dart:ffi o
    dart:mirrors) o usan un paquete sin revisar (ALLOWED_PACKAGES): se ejecutan
    siempre que hay cambios. Hoy, los que leen config/, web/, docs/ o lib/ como texto.
  * Un import que no se resuelve, o un .dart cuyas directivas no se entienden: los
    tests que lo alcanzan, siempre (el analisis y la compilacion diran que falla).
  * Cambia algo que solo se puede leer como fichero (READ_ONLY): lo cubre la regla
    anterior.
  * Cualquier otro cambio (pubspec, assets, analysis_options, el workflow, los
    scripts del CI, ficheros de test que no son .dart, flutter_test_config.dart, una
    ruta desconocida): la suite entera.
  * Sin BASE, o BASE que no esta en el historial: la suite entera.

infra/web/lab/check-test-graph.py compara estos imports con los que compila de
verdad el compilador de Flutter para cada test.

Solo la biblioteca estandar: el runner ya tiene python3.
"""

import argparse
import os
import posixpath
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

# Paquetes revisados: no leen ficheros del repositorio por su cuenta en un test (las
# imagenes de golden y los assets se leen de test/ y assets/, que fuerzan la suite
# entera). Un paquete que no esta aqui hace que los tests que lo alcanzan se
# ejecuten siempre, hasta revisarlo y anadirlo.
ALLOWED_PACKAGES = frozenset({
    "dio", "equatable", "fake_async", "flutter", "flutter_bloc", "flutter_test",
    "flutter_webrtc", "shared_preferences", "socket_io_client", "web",
})
# Bibliotecas con las que un test puede leer ficheros (o cargar codigo) del disco.
FILE_ACCESS_LIBRARIES = frozenset({"io", "isolate", "ffi", "mirrors"})

# Lo que ningun test usa salvo leyendolo como fichero: no compila en ningun test, ni
# es un asset, ni configura `flutter test`. Los tests que leen ficheros se ejecutan
# igualmente. config/ solo entra en un test con --dart-define-from-file, el de
# produccion del job, que se ejecuta siempre.
READ_ONLY_PREFIXES = (
    "docs/", "tool/", "web/", "config/", ".vscode/",
    "infra/web/lab/", "infra/web/nginx/", "infra/web/bin/",
)
READ_ONLY_FILES = frozenset({
    "README.md", "CLAUDE.md", ".mcp.json", "infra/web/README.md", "infra/web/setup-vps.sh",
})

WORD = re.compile(r"[A-Za-z_$][A-Za-z0-9_$]*")
# Una directiva al principio de una linea, despues de donde acabaron las directivas:
# o el analizador se paro antes de tiempo o hay un caso que no entiende.
LATE_DIRECTIVE = re.compile(r"^[ \t]*(?:import|export|part)[ \t]+(?:r?['\"])", re.M)
SCHEME = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")


class Unparsed(Exception):
    pass


# --- Directivas de un fichero Dart ------------------------------------------------

def skip_trivia(text, i):
    """Espacios y comentarios (los de bloque se anidan en Dart)."""
    n = len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n\f\v\ufeff":
            i += 1
        elif text.startswith("//", i):
            end = text.find("\n", i)
            i = n if end < 0 else end + 1
        elif text.startswith("/*", i):
            depth, i = 1, i + 2
            while depth:
                if i >= n:
                    raise Unparsed("comentario sin cerrar")
                if text.startswith("/*", i):
                    depth, i = depth + 1, i + 2
                elif text.startswith("*/", i):
                    depth, i = depth - 1, i + 2
                else:
                    i += 1
        else:
            break
    return i


def is_string_start(text, i):
    return text[i] in "'\"" or (text[i] in "rR" and i + 1 < len(text) and text[i + 1] in "'\"")


def read_string(text, i):
    """Un literal de cadena: (valor, fin, tiene interpolacion)."""
    raw = text[i] in "rR"
    if raw:
        i += 1
    quote = text[i] * 3 if text.startswith(text[i] * 3, i) else text[i]
    i += len(quote)
    value, interpolated, n = [], False, len(text)
    while True:
        if i >= n:
            raise Unparsed("cadena sin cerrar")
        if text.startswith(quote, i):
            return "".join(value), i + len(quote), interpolated
        c = text[i]
        if len(quote) == 1 and c == "\n":
            raise Unparsed("cadena sin cerrar")
        if c == "\\" and not raw:
            value.append(text[i + 1] if i + 1 < n else "")
            i += 2
            continue
        if c == "$" and not raw:
            interpolated = True
        value.append(c)
        i += 1


def skip_balanced(text, i, opening, closing):
    """Desde un `opening` hasta su `closing`, con cadenas y comentarios dentro."""
    depth, n = 0, len(text)
    while True:
        i = skip_trivia(text, i)
        if i >= n:
            raise Unparsed(f"falta {closing}")
        if is_string_start(text, i):
            i = read_string(text, i)[1]
            continue
        c = text[i]
        if c == opening:
            depth += 1
        elif c == closing:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1


def skip_statement(text, i):
    """Hasta el `;` que cierra la sentencia."""
    n = len(text)
    while True:
        i = skip_trivia(text, i)
        if i >= n:
            raise Unparsed("falta ;")
        if is_string_start(text, i):
            i = read_string(text, i)[1]
        elif text[i] == ";":
            return i + 1
        else:
            i += 1


def skip_annotation(text, i):
    """@nombre, @a.b.c, con argumentos de tipo y llamada opcionales."""
    i = skip_trivia(text, i + 1)
    match = WORD.match(text, i)
    if not match:
        raise Unparsed("anotacion sin nombre")
    i = match.end()
    while True:
        j = skip_trivia(text, i)
        if j < len(text) and text[j] == ".":
            match = WORD.match(text, skip_trivia(text, j + 1))
            if not match:
                raise Unparsed("anotacion mal formada")
            i = match.end()
        else:
            break
    j = skip_trivia(text, i)
    if j < len(text) and text[j] == "<":
        i = skip_balanced(text, j, "<", ">")
        j = skip_trivia(text, i)
    if j < len(text) and text[j] == "(":
        i = skip_balanced(text, j, "(", ")")
    return i


def read_directive(text, i):
    """Las URIs de un import/export/part hasta su `;`: la principal y las de las
    configuraciones `if (...) 'uri'`. Las cadenas entre parentesis son condiciones."""
    uris, depth, previous_was_string, n = [], 0, False, len(text)
    while True:
        i = skip_trivia(text, i)
        if i >= n:
            raise Unparsed("directiva sin ;")
        c = text[i]
        if is_string_start(text, i):
            value, i, interpolated = read_string(text, i)
            if depth == 0:
                if interpolated:
                    raise Unparsed("URI con interpolacion")
                if previous_was_string:
                    uris[-1] += value
                else:
                    uris.append(value)
            previous_was_string = True
            continue
        previous_was_string = False
        if c == ";" and depth == 0:
            return uris, i + 1
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        i += 1


def directives(text):
    """[(palabra, [uris])] de las directivas del principio del fichero. Lanza
    Unparsed si algo no encaja."""
    i = 0
    if text.startswith("\ufeff"):
        i = 1
    if text.startswith("#!", i):
        end = text.find("\n", i)
        i = len(text) if end < 0 else end + 1
    found = []
    while True:
        i = skip_trivia(text, i)
        if i >= len(text):
            break
        if text[i] == "@":
            i = skip_annotation(text, i)
            continue
        match = WORD.match(text, i)
        if not match:
            break
        word = match.group(0)
        if word == "library":
            i = skip_statement(text, match.end())
            continue
        if word not in ("import", "export", "part"):
            break
        after = skip_trivia(text, match.end())
        following = WORD.match(text, after)
        if word == "part" and following and following.group(0) == "of":
            i = skip_statement(text, after)
            continue
        uris, i = read_directive(text, match.end())
        if not uris:
            raise Unparsed(f"{word} sin URI")
        found.append((word, uris))
    if LATE_DIRECTIVE.search(text, i):
        raise Unparsed("hay una directiva despues de donde acaban las directivas")
    return found


# --- El arbol de HEAD, desde git --------------------------------------------------

def git(*args, data=None):
    result = subprocess.run(["git", *args], cwd=ROOT, input=data, capture_output=True)
    if result.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {result.stderr.decode(errors='replace').strip()}")
    return result.stdout


def is_commit(revision):
    return subprocess.run(["git", "cat-file", "-e", f"{revision}^{{commit}}"], cwd=ROOT,
                          capture_output=True).returncode == 0


def tree_files(head):
    return [p for p in git("ls-tree", "-r", "-z", "--name-only", head).decode().split("\0") if p]


def read_files(head, paths):
    """Contenido de cada ruta en HEAD, con un solo `git cat-file --batch`."""
    request = "".join(f"{head}:{path}\n" for path in paths).encode()
    output, contents, position = git("cat-file", "--batch", data=request), {}, 0
    for path in paths:
        header_end = output.index(b"\n", position)
        header = output[position:header_end].split()
        if len(header) != 3:
            raise RuntimeError(f"git cat-file no tiene {head}:{path}")
        size = int(header[2])
        contents[path] = output[header_end + 1:header_end + 1 + size].decode("utf-8", errors="replace")
        position = header_end + 1 + size + 1
    return contents


def changed_paths(base, head):
    """Rutas que cambian de BASE a HEAD: anadidas, cambiadas o borradas (un
    renombrado cuenta como borrar una y anadir otra)."""
    output = git("diff", "--name-only", "--no-renames", "-z", base, head).decode()
    return sorted(p for p in output.split("\0") if p)


# --- El grafo ---------------------------------------------------------------------

class Graph:
    """Para cada .dart de HEAD: los .dart que trae (edges) y lo que hace que los tests
    que lo alcanzan se ejecuten siempre (reasons)."""

    def __init__(self, head="HEAD"):
        files = tree_files(head)
        self.dart = sorted(p for p in files if p.endswith(".dart"))
        self.tests = [p for p in self.dart if p.startswith("test/") and p.endswith("_test.dart")]
        pubspec = read_files(head, ["pubspec.yaml"])["pubspec.yaml"]
        name = re.search(r"^name:\s*([A-Za-z0-9_]+)\s*$", pubspec, re.M)
        if not name:
            raise RuntimeError("pubspec.yaml no tiene name")
        self.package = name.group(1)
        known = set(self.dart)
        self.edges, self.reasons = {}, {}
        for path, text in read_files(head, self.dart).items():
            edges, reasons = set(), []
            try:
                parsed = directives(text)
            except Unparsed as problem:
                parsed, reasons = [], [f"no se entienden sus directivas ({problem})"]
            for _, uris in parsed:
                for uri in uris:
                    kind, value = self.resolve(path, uri)
                    if kind == "file":
                        if value in known:
                            edges.add(value)
                        else:
                            reasons.append(f"importa {uri}, que no existe")
                    elif kind == "dart":
                        if value in FILE_ACCESS_LIBRARIES:
                            reasons.append(f"usa dart:{value}")
                    elif kind == "package":
                        if value not in ALLOWED_PACKAGES:
                            reasons.append(f"usa package:{value}, sin revisar")
                    else:
                        reasons.append(f"importa {uri}, que no se sabe resolver")
            self.edges[path], self.reasons[path] = sorted(edges), reasons

    def resolve(self, importer, uri):
        if uri.startswith("dart:"):
            return "dart", uri[5:]
        if uri.startswith("package:"):
            package, _, rest = uri[8:].partition("/")
            if not package or not rest:
                return "bad", uri
            if package == self.package:
                return "file", posixpath.normpath("lib/" + rest)
            return "package", package
        if SCHEME.match(uri) or uri.startswith("/"):
            return "bad", uri
        target = posixpath.normpath(posixpath.join(posixpath.dirname(importer), uri))
        if target == ".." or target.startswith("../"):
            return "bad", uri
        return "file", target

    def closure(self, start):
        seen, pending = {start}, [start]
        while pending:
            for target in self.edges.get(pending.pop(), ()):
                if target not in seen:
                    seen.add(target)
                    pending.append(target)
        return seen


# --- La seleccion -----------------------------------------------------------------

def classify(path):
    """'dart', 'read' (solo como fichero) o 'full', y por que si es 'full'."""
    if path.endswith(".dart"):
        if posixpath.basename(path) == "flutter_test_config.dart":
            return "full", "configura todos los tests de su carpeta"
        return "dart", None
    if path in READ_ONLY_FILES or path.startswith(READ_ONLY_PREFIXES):
        return "read", None
    return "full", "no se sabe que tests dependen de el"


def select(base, head="HEAD"):
    """(None, [motivos]) para la suite entera, o ([tests], [explicacion])."""
    if not base:
        return None, ["no hay commit base"]
    if re.fullmatch(r"0+", base) or not is_commit(base):
        return None, [f"el commit base {base} no esta en el historial"]
    paths = changed_paths(base, head)
    if not paths:
        return [], ["ningun fichero cambia"]
    full = []
    for path in paths:
        kind, reason = classify(path)
        if kind == "full":
            full.append(f"{path}: {reason}")
    if full:
        return None, full

    graph = Graph(head)
    changed_dart = {p for p in paths if classify(p)[0] == "dart"}
    chosen, notes = [], []
    for test in graph.tests:
        reached = graph.closure(test)
        why = None
        if test in changed_dart:
            why = "cambia"
        else:
            hit = sorted(reached & changed_dart)
            if hit:
                why = f"alcanza {hit[0]}" + (f" y {len(hit) - 1} mas" if len(hit) > 1 else "")
            else:
                always = [f"{p} {r}" for p in sorted(reached) for r in graph.reasons[p]]
                if always:
                    why = f"siempre: {always[0]}"
        if why:
            chosen.append(test)
            notes.append(f"  {test}: {why}")
    reading = sum(1 for p in paths if classify(p)[0] == "read")
    explanation = [
        f"{len(paths)} fichero(s) cambiados: {len(changed_dart)} .dart, "
        f"{reading} que solo se leen como fichero",
        f"{len(chosen)} de {len(graph.tests)} ficheros de test:",
        *notes,
    ]
    unreviewed = sorted({r for reasons in graph.reasons.values() for r in reasons if "sin revisar" in r})
    if unreviewed:
        explanation.append("Paquetes sin revisar (ALLOWED_PACKAGES): " + ", ".join(unreviewed))
    return chosen, explanation


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", default="", help="el commit con el que se compara")
    parser.add_argument("--head", default="HEAD", help="el commit que se prueba (HEAD)")
    options = parser.parse_args()
    if not is_commit(options.head):
        sys.exit(f"select-tests: {options.head} no es un commit")
    tests, explanation = select(options.base, options.head)
    if tests is None:
        print("Suite completa:", file=sys.stderr)
        for line in explanation:
            print(f"  {line}", file=sys.stderr)
        print("all")
        return
    for line in explanation:
        print(line, file=sys.stderr)
    if tests:
        print("\n".join(tests))


if __name__ == "__main__":
    main()
