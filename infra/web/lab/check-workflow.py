#!/usr/bin/env python3
"""Comprueba el workflow Web y la accion setup-flutter sin GitHub.

    python3 infra/web/lab/check-workflow.py

Necesita PyYAML y shellcheck (Ubuntu: apt install python3-yaml shellcheck). Lee los
ficheros y ejecuta lo que se puede ejecutar fuera de GitHub: los `run:` con
shellcheck, el paso de "verify" con cada combinacion de resultados, la condicion de
"deploy" con cada combinacion de evento, rama, input y variable, y el reparto de los
tests para el tamano de la matriz. No sustituye a una ejecucion en GitHub.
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
    """Comparacion sin mayusculas, como GitHub; null, '' y false son falsos."""
    tokens, position = [], 0
    expression = expression.strip()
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

    def truthy(v):
        return v not in (None, "", False, 0)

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
    return truthy(result)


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
    check("pull_request y push solo a main", triggers["pull_request"] == {"branches": ["main"]}
          and triggers["push"] == {"branches": ["main"]})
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
    check("jobs: build, test, verify, deploy", list(jobs) == ["build", "test", "verify", "deploy"])
    check("build y test no dependen de nada ni tienen condicion",
          all("needs" not in jobs[n] and "if" not in jobs[n] for n in ("build", "test")))
    check("verify necesita build y test", jobs["verify"]["needs"] == ["build", "test"])
    check("verify se ejecuta aunque fallen (salvo cancelacion)", jobs["verify"]["if"] == "${{ !cancelled() }}")
    check("verify conserva el nombre 'Comprobar y compilar'", jobs["verify"]["name"] == "Comprobar y compilar")
    check("deploy solo necesita verify", jobs["deploy"]["needs"] == "verify")
    check("deploy recibe el SHA-256 del artefacto via verify",
          jobs["verify"]["outputs"]["sha256"] == "${{ needs.build.outputs.sha256 }}"
          and "${{ needs.verify.outputs.sha256 }}" in yaml.safe_dump(jobs["deploy"]))
    check("ningun continue-on-error", "continue-on-error" not in text and "continue-on-error" not in action_text)
    check("cada job tiene timeout", all("timeout-minutes" in job for job in jobs.values()))
    names = [step.get("name", step.get("uses")) for step in jobs["build"]["steps"]]
    for needed in ("Formato de los .dart cambiados", "Analisis", "Configuracion de produccion",
                   "Compilar para produccion", "Comprobar y empaquetar"):
        check(f"build: paso '{needed}'", needed in names)
    check("build: el test de produccion usa config/production.json",
          "--dart-define-from-file=config/production.json" in yaml.safe_dump(jobs["build"]))
    upload = [s for s in jobs["build"]["steps"] if s.get("uses", "").startswith("actions/upload-artifact")][0]
    download = [s for s in jobs["deploy"]["steps"] if s.get("uses", "").startswith("actions/download-artifact")][0]
    check("deploy descarga el artefacto de este mismo commit",
          upload["with"]["name"] == download["with"]["name"] == "web-${{ github.sha }}")
    check("ningun reintento ni error tapado en los pasos de comprobacion",
          not any(re.search(r"\|\|\s*(true|:)\b|retry", step["run"])
                  for name in ("build", "test") for step in runs(jobs[name]["steps"])))

    print("== Matriz de tests")
    strategy = jobs["test"]["strategy"]
    shards = strategy["matrix"]["shard"]
    check("fail-fast apagado: cada shard termina", strategy["fail-fast"] is False)
    check("shards numerados 1..N", shards == list(range(1, len(shards) + 1)), str(shards))
    test_step = runs(jobs["test"]["steps"])[0]
    check("el shard usa indice y total de la propia matriz",
          test_step["env"] == {"INDEX": "${{ strategy.job-index }}", "TOTAL": "${{ strategy.job-total }}"}
          and "test-shard.sh" in test_step["run"])
    split = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "infra/web/ci/test-shards.py"),
                            "--total", str(len(shards))], capture_output=True, text=True)
    check(f"el reparto en {len(shards)} shards cubre cada test una vez", split.returncode == 0,
          split.stderr.strip())

    print("== Flutter y caches")
    env = workflow["env"]
    check("version de Flutter fijada", re.fullmatch(r"\d+\.\d+\.\d+", env["FLUTTER_VERSION"]) is not None)
    check("SHA-256 del .tar.xz y del .tar", all(re.fullmatch(r"[0-9a-f]{64}", env[k])
                                                 for k in ("FLUTTER_SHA256", "FLUTTER_TAR_SHA256")))
    for job in ("build", "test"):
        setup = [s for s in jobs[job]["steps"] if s.get("uses") == "./.github/actions/setup-flutter"]
        check(f"{job}: setup-flutter con version y los dos SHA-256", len(setup) == 1 and setup[0]["with"] == {
            "version": "${{ env.FLUTTER_VERSION }}", "sha256": "${{ env.FLUTTER_SHA256 }}",
            "tar-sha256": "${{ env.FLUTTER_TAR_SHA256 }}"})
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

    print("== verify, con cada combinacion de resultados")
    script = runs(jobs["verify"]["steps"])[0]["run"]
    results = ("success", "failure", "cancelled", "skipped")
    wrong = []
    for build, tests in itertools.product(results, results):
        code = subprocess.run(["bash", "-eo", "pipefail", "-c", script], capture_output=True,
                              env={"PATH": os.environ["PATH"], "BUILD": build, "TESTS": tests}).returncode
        if (code == 0) != (build == tests == "success"):
            wrong.append((build, tests, code))
    check("verify pasa solo con compilacion y tests correctos (16 combinaciones)", not wrong, str(wrong))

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
