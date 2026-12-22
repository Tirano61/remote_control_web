#!/usr/bin/env python3
"""Comprueba el workflow Web y la accion setup-flutter sin GitHub.

    python3 infra/web/lab/check-workflow.py

Necesita PyYAML y shellcheck (Ubuntu: apt install python3-yaml shellcheck). Lee los
ficheros y ejecuta lo que se puede ejecutar fuera de GitHub: los `run:` con
shellcheck, que tests y que artefacto da cada evento, y la condicion de "deploy" con
cada combinacion de evento, rama, input y variable. No sustituye a una ejecucion en
GitHub.
"""

import itertools
import os
import re
import subprocess
import sys
import tempfile

import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "deploy.yml")
ACTION = os.path.join(ROOT, ".github", "actions", "setup-flutter", "action.yml")
PINNED = re.compile(r"^actions/[a-z-]+(/[a-z-]+)?@[0-9a-f]{40}$")

failures = 0


def check(what, ok, detail=""):
    global failures
    failures += 0 if ok else 1
    print(f"{'ok  ' if ok else 'FAIL'} {what}{f'  ({detail})' if detail and not ok else ''}")


# --- Expresiones de GitHub: lo poco que usa la condicion de deploy ---------------

TOKEN = re.compile(r"\s*(?:(\|\||&&|==|!=|!|\(|\))|'([^']*)'|([A-Za-z_][A-Za-z0-9_.-]*))")


def evaluate(expression, context):
    """Verdadero o falso, como el `if:` de un job o un paso."""
    return truthy(value_of(expression, context))


def truthy(v):
    return v not in (None, "", False, 0)


def value_of(expression, context):
    """El valor de una expresion: && y || devuelven un operando, como en GitHub.
    Comparacion sin mayusculas; null, '' y false son falsos."""
    tokens, position = [], 0
    expression = expression.strip()
    if expression.startswith("${{") and expression.endswith("}}"):
        expression = expression[3:-2].strip()
    while position < len(expression):
        match = TOKEN.match(expression, position)
        if not match:
            raise ValueError(f"no se entiende: {expression[position:]}")
        operator, literal, name = match.groups()
        tokens.append(("op", operator) if operator else ("lit", literal) if literal is not None else ("id", name))
        position = match.end()

    def value(token):
        kind, text = token
        if kind == "lit":
            return text
        if text in ("true", "false"):
            return text == "true"
        return context.get(text)

    def equal(a, b):
        if isinstance(a, str) and isinstance(b, str):
            return a.lower() == b.lower()
        return a == b

    index = 0

    def parse_or():
        nonlocal index
        left = parse_and()
        while index < len(tokens) and tokens[index] == ("op", "||"):
            index += 1
            right = parse_and()
            left = left if truthy(left) else right
        return left

    def parse_and():
        nonlocal index
        left = parse_not()
        while index < len(tokens) and tokens[index] == ("op", "&&"):
            index += 1
            right = parse_not()
            left = right if truthy(left) else left
        return left

    def parse_not():
        nonlocal index
        if tokens[index] == ("op", "!"):
            index += 1
            return not truthy(parse_not())
        return parse_compare()

    def parse_compare():
        nonlocal index
        left = parse_atom()
        if index < len(tokens) and tokens[index] in (("op", "=="), ("op", "!=")):
            negate = tokens[index] == ("op", "!=")
            index += 1
            result = equal(left, parse_atom())
            return not result if negate else result
        return left

    def parse_atom():
        nonlocal index
        token = tokens[index]
        index += 1
        if token == ("op", "("):
            result = parse_or()
            if tokens[index] != ("op", ")"):
                raise ValueError("falta )")
            index += 1
            return result
        return value(token)

    result = parse_or()
    if index != len(tokens):
        raise ValueError("sobra algo al final")
    return result


# --- Utilidades -------------------------------------------------------------------

def runs(steps):
    return [step for step in steps if "run" in step]


def shellcheck(label, script):
    body = re.sub(r"\$\{\{[^}]*\}\}", "PLACEHOLDER", script)
    with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False) as handle:
        # Lo que hace GitHub con `shell: bash`: bash -e -o pipefail.
        handle.write("#!/bin/bash\nset -eo pipefail\n" + body)
        path = handle.name
    try:
        result = subprocess.run(["shellcheck", "-s", "bash", path], capture_output=True, text=True)
    finally:
        os.unlink(path)
    check(f"shellcheck: {label}", result.returncode == 0, result.stdout.strip()[:400])


def main():
    with open(WORKFLOW, encoding="utf-8") as handle:
        text = handle.read()
    workflow = yaml.safe_load(text)
    with open(ACTION, encoding="utf-8") as handle:
        action_text = handle.read()
    action = yaml.safe_load(action_text)
    jobs = workflow["jobs"]
    # PyYAML (YAML 1.1) lee la clave `on` como True.
    triggers = workflow.get("on", workflow.get(True))

    print("== Disparadores y permisos")
    # Sin filtros de rutas: un check obligatorio que no se ejecuta se queda esperando.
    check("pull_request y push solo a main, sin filtros: una rama con pull request no se comprueba dos veces",
          triggers["pull_request"] == {"branches": ["main"]} and triggers["push"] == {"branches": ["main"]})
    check("solo esos tres disparadores", set(triggers) == {"pull_request", "push", "workflow_dispatch"})
    dispatch = triggers["workflow_dispatch"]["inputs"]["deploy"]
    check("workflow_dispatch con 'deploy' booleano, apagado por defecto",
          dispatch["type"] == "boolean" and dispatch["default"] is False)
    check("permisos del workflow: ninguno", workflow["permissions"] == {})
    check("cada job declara sus permisos", all("permissions" in job for job in jobs.values()))
    check("solo contents: read, en los jobs que leen el codigo",
          all(job["permissions"] in ({}, {"contents": "read"}) for job in jobs.values()))
    check("solo deploy usa el environment production",
          [name for name, job in jobs.items() if "environment" in job] == ["deploy"]
          and jobs["deploy"]["environment"] == "production")
    secret_steps = [(name, step.get("name")) for name, job in jobs.items()
                    for step in job["steps"] if "secrets." in yaml.safe_dump(step)]
    check("el secreto aparece en un solo paso, de deploy",
          secret_steps == [("deploy", "Desplegar en el servidor")], str(secret_steps))
    check("ningun secreto en la accion setup-flutter", "secrets." not in action_text)
    check("ningun secreto escrito en un run:, solo en env",
          not any("secrets." in step["run"] for job in jobs.values() for step in runs(job["steps"])))
    check("concurrencia por rama; en main no se corta la ejecucion en marcha",
          workflow["concurrency"] == {"group": "web-${{ github.ref }}",
                                      "cancel-in-progress": "${{ github.event_name == 'pull_request' }}"})

    print("== Acciones")
    uses = [step["uses"] for job in jobs.values() for step in job["steps"] if "uses" in step]
    uses += [step["uses"] for step in action["runs"]["steps"] if "uses" in step]
    local = [u for u in uses if u.startswith("./")]
    remote = [u for u in uses if not u.startswith("./")]
    check("acciones de GitHub fijadas por commit", all(PINNED.match(u) for u in remote),
          str([u for u in remote if not PINNED.match(u)]))
    check("la accion local existe", all(os.path.isfile(os.path.join(ROOT, u, "action.yml")) for u in local))
    check("acciones distintas usadas", len(set(remote)) == 4, str(sorted(set(remote))))

    print("== Jobs")
    check_job, deploy = jobs["check"], jobs["deploy"]
    check("jobs: check y deploy, nada mas", list(jobs) == ["check", "deploy"], str(list(jobs)))
    check("check conserva el nombre 'Comprobar y compilar'", check_job["name"] == "Comprobar y compilar")
    check("check no depende de nada ni tiene condicion", "needs" not in check_job and "if" not in check_job)
    check("check sin matriz: un solo runner", "strategy" not in check_job)
    check("deploy solo necesita check", deploy["needs"] == "check")
    status_functions = re.findall(r"\b(always|failure|cancelled|success)\s*\(", deploy["if"])
    check("deploy sin funcion de estado: solo si check termino bien", not status_functions, str(status_functions))
    check("deploy recibe el SHA-256 del artefacto de check",
          check_job["outputs"]["sha256"] == "${{ steps.artifact.outputs.sha256 }}"
          and "${{ needs.check.outputs.sha256 }}" in yaml.safe_dump(deploy))
    check("ningun continue-on-error", "continue-on-error" not in text and "continue-on-error" not in action_text)
    check("cada job tiene timeout", all("timeout-minutes" in job for job in jobs.values()))
    names = [step.get("name", step.get("uses", "").split("@")[0]) for step in check_job["steps"]]
    order = ["actions/checkout", "./.github/actions/setup-flutter", "Formato de los .dart cambiados", "Analisis",
             "Tests", "Configuracion de produccion", "Compilar para produccion", "Comprobar y empaquetar",
             "actions/upload-artifact"]
    check("check: los pasos, en este orden", names == order, str(names))
    check("check: el test de produccion usa config/production.json",
          "--dart-define-from-file=config/production.json" in yaml.safe_dump(check_job))
    conditional = [step.get("name", step.get("uses")) for step in check_job["steps"] if "if" in step]
    upload = [s for s in check_job["steps"] if s.get("uses", "").startswith("actions/upload-artifact")][0]
    download = [s for s in deploy["steps"] if s.get("uses", "").startswith("actions/download-artifact")][0]
    check("check: solo la subida del artefacto tiene condicion", conditional == [upload["uses"]], str(conditional))
    check("deploy descarga el artefacto de este mismo commit",
          upload["with"]["name"] == download["with"]["name"] == "web-${{ github.sha }}")
    check("ningun reintento ni error tapado en los pasos de comprobacion",
          not any(re.search(r"\|\|\s*(true|:)\b|retry", step["run"]) for step in runs(check_job["steps"])))

    print("== Tests y artefacto, por evento")
    test_step = [s for s in check_job["steps"] if s.get("name") == "Tests"][0]
    check("el paso de tests es run-tests.sh", test_step["run"].strip() == "infra/web/ci/run-tests.sh")
    check("BASE de los tests: la base de la pull request",
          test_step["env"]["BASE"] == "${{ github.event.pull_request.base.sha }}")
    expected_scope = {"pull_request": "changed", "push": "all", "workflow_dispatch": "all"}
    for event, scope in expected_scope.items():
        got = value_of(test_step["env"]["TEST_SCOPE"], {"github.event_name": event})
        check(f"{event}: TEST_SCOPE={scope}", got == scope, repr(got))
        stored = evaluate(upload["if"], {"github.event_name": event})
        check(f"{event}: {'guarda' if event != 'pull_request' else 'no guarda'} el artefacto",
              stored == (event != "pull_request"))
    for script in ("run-tests.sh", "select-tests.py"):
        check(f"existe infra/web/ci/{script}", os.path.isfile(os.path.join(ROOT, "infra/web/ci", script)))
    check("ningun reparto en shards", "shard" not in text and not os.path.exists(
        os.path.join(ROOT, "infra/web/ci/test-shard.sh")))

    print("== Flutter y caches")
    env = workflow["env"]
    check("version de Flutter fijada", re.fullmatch(r"\d+\.\d+\.\d+", env["FLUTTER_VERSION"]) is not None)
    check("SHA-256 del .tar.xz y del .tar", all(re.fullmatch(r"[0-9a-f]{64}", env[k])
                                                 for k in ("FLUTTER_SHA256", "FLUTTER_TAR_SHA256")))
    setup = [s for s in jobs["check"]["steps"] if s.get("uses") == "./.github/actions/setup-flutter"]
    check("check: setup-flutter con version y los dos SHA-256", len(setup) == 1 and setup[0]["with"] == {
        "version": "${{ env.FLUTTER_VERSION }}", "sha256": "${{ env.FLUTTER_SHA256 }}",
        "tar-sha256": "${{ env.FLUTTER_TAR_SHA256 }}"})
    check("deploy no instala Flutter", not any(s.get("uses") == "./.github/actions/setup-flutter"
                                               for s in jobs["deploy"]["steps"]))
    caches = [s for s in action["runs"]["steps"] if s.get("uses", "").startswith("actions/cache@")]
    check("clave del SDK: version y SHA-256 del .tar",
          caches[0]["with"]["key"] == "flutter-sdk-tar-linux-${{ inputs.version }}-${{ inputs.tar-sha256 }}")
    check("clave de pub: version y pubspec.lock",
          caches[1]["with"]["key"] == "pub-${{ runner.os }}-${{ inputs.version }}-${{ hashFiles('pubspec.lock') }}")
    install = [s for s in action["runs"]["steps"] if s.get("name") == "Instalar Flutter"][0]
    check("install-flutter.sh recibe FLUTTER_TAR_SHA256",
          install["env"]["FLUTTER_TAR_SHA256"] == "${{ inputs.tar-sha256 }}" and "install-flutter.sh" in install["run"])
    check("pub get --enforce-lockfile", any("flutter pub get --enforce-lockfile" in s.get("run", "")
                                            for s in action["runs"]["steps"]))
    for pattern in ("FLUTTER_VERSION", "FLUTTER_SHA256"):
        got = subprocess.run(["sed", "-n", f"s/^  {pattern}: //p", WORKFLOW], capture_output=True, text=True).stdout.strip()
        check(f"lab.sh sigue leyendo {pattern} con su sed", got == env[pattern])

    print("== Shell")
    for name, job in jobs.items():
        for step in runs(job["steps"]):
            shellcheck(f"{name} / {step.get('name', 'run')}", step["run"])
    for step in runs(action["runs"]["steps"]):
        shellcheck(f"setup-flutter / {step['name']}", step["run"])

    print("== deploy, con cada combinacion de evento, rama, input y variable")
    condition = jobs["deploy"]["if"]
    wrong, total = [], 0
    for event, ref, deploy, auto in itertools.product(
            ("push", "pull_request", "workflow_dispatch"),
            ("refs/heads/main", "refs/heads/feature/x", "refs/pull/7/merge"),
            (True, False, None), (None, "true", "TRUE", "false", "1", "")):
        if event == "push" and ref == "refs/pull/7/merge":
            continue
        if event == "pull_request" and ref != "refs/pull/7/merge":
            continue
        total += 1
        context = {"github.ref": ref, "github.event_name": event, "inputs.deploy": deploy,
                   "vars.WEB_AUTO_DEPLOY": auto}
        expected = ref == "refs/heads/main" and (
            (event == "workflow_dispatch" and deploy is True)
            or (event == "push" and (auto or "").lower() == "true"))
        if evaluate(condition, context) != expected:
            wrong.append(context)
    check(f"deploy solo desde main: Run workflow con deploy, o push con WEB_AUTO_DEPLOY ({total} casos)",
          not wrong, str(wrong[:3]))

    print(f"\n{'Todo correcto' if not failures else f'{failures} comprobacion(es) fallida(s)'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
