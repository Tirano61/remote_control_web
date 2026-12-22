# Deployment of remote_control_web

Setup, operation and troubleshooting:
[docs/GITHUB_ACTIONS_DEPLOYMENT.md](../../docs/GITHUB_ACTIONS_DEPLOYMENT.md). This page
is only about the files here and how to test them.

```text
setup-vps.sh                 prepares the server once; run by hand, as root
bin/rc-web-deploy            the only command the CI key can run
nginx/*.conf.example         the site, HTTP (certificates) and HTTPS; nobody installs them
ci/install-flutter.sh        the pinned Flutter SDK, SHA-256 checked (also its cached .tar)
ci/check-format.sh           dart format on the .dart files a change touches
ci/select-tests.py           the test files a pull request can change, or `all`
ci/run-tests.sh              the whole suite, or that selection in a pull request
ci/build-web.sh              flutter build web with config/production.json only
ci/check-bundle.sh           what a production bundle must and must not contain
ci/build-artifact.sh         web.tar.gz + SHA-256, from build/web
ci/deploy-over-ssh.sh        uploads and activates it
ci/verify-public.sh          checks the public site from outside, over HTTPS
lab/lab.sh                   all of the above in a disposable machine
lab/craft.py                 artifacts the server must refuse (lab only)
lab/browser-check.js         the console in Chrome, served by the lab's Nginx
lab/check-workflow.py        the workflow and setup-flutter, read and checked without GitHub
lab/check-select-tests.py    select-tests.py and run-tests.sh in a toy repository
lab/check-test-graph.py      select-tests.py's imports against Flutter's compiler, per test
lab/replay-selection.py      what select-tests.py would have run in every merged pull request
lab/ci-lab.sh                the CI job and its failure scenarios, without a server
```

The workflow itself is `.github/workflows/deploy.yml`, and the Flutter installation of
its job is the local action `.github/actions/setup-flutter`.

## Lab

`lab/lab.sh` builds the console with the CI scripts (Flutter on Linux, as an
unprivileged user), prepares a server like the VPS — the backend next to it, installed
with **its own** `setup-vps.sh`, Docker, Nginx — deploys over SSH and causes every
failure. It does not test GitHub Actions, only what the workflow runs.

**It deletes and creates users, files and Nginx sites.** It only runs as root on a
machine with `/etc/rc-web-deploy-lab`. Never create that file on the VPS.

From Windows, in a WSL distro that is deleted afterwards:

```powershell
# Image: https://cloud-images.ubuntu.com/wsl/releases/24.04/current/ (check SHA256SUMS)
wsl --import rc-web-deploy-lab <empty directory> <ubuntu-noble-wsl-amd64-wsl.rootfs.tar.gz> --version 2
wsl -d rc-web-deploy-lab -u root --exec sleep infinity     # leave it: WSL stops idle distros
```

In the distro, as root:

```bash
apt-get update && apt-get install -y openssh-server nginx curl git python3 xz-utils \
  ca-certificates docker.io sudo shellcheck
touch /etc/rc-web-deploy-lab
LAB_REPO=/mnt/d/.../remote_control_web LAB_BRANCH=<branch> \
LAB_BACKEND_REPO=/mnt/d/.../remote_control_backend \
LAB_FLUTTER_CACHE=<directory with flutter_linux_<version>-stable.tar.xz> \
LAB_NODE_TARBALL=<node-v24.*-linux-x64.tar.xz> \
  bash /mnt/d/.../remote_control_web/infra/web/lab/lab.sh
```

* Only commits count: the lab clones `LAB_BRANCH`.
* The backend repository is only read (`infra/backend`).
* The Flutter archive and the Node tarball are downloaded beforehand and checked against
  the SHA-256 their publishers give (`releases_linux.json`, `SHASUMS256.txt`).
* Ports 80 and 443 of the distro: WSL publishes them on the `localhost` of Windows while
  the lab runs.

While the lab is still up (it leaves the last release active), from Windows, with Chrome:

```powershell
node infra/web/lab/browser-check.js --out <directory> `
  --invalid \\wsl.localhost\rc-web-deploy-lab\srv\rc-web-lab\nourl-web
```

It loads the console twice — with the candidate CSP as Nginx sends it (report only), and
enforced by rewriting the header in the browser — and checks that Flutter starts and
reloads a route, that no service worker is registered, the hosts it contacts, a WebRTC
loop (video and data channel) under those headers, and that a production build without
`BACKEND_BASE_URL` shows its error screen. Screenshots go to `--out`.

`wsl --unregister rc-web-deploy-lab` deletes it, with everything inside.

## CI lab

`lab/ci-lab.sh` runs what the job *Comprobar y compilar* runs, timed on the CPUs of one
runner: as a push to `main` (the whole suite) and as four pull requests (a rule of one
feature, a core file, documentation only, a change that breaks a test). It also checks
the selection against the compiler (`check-test-graph.py`) and against `flutter test`
itself (a syntax error in a file may only break selected tests), and keeps the scenarios
that do not need GitHub: the SDK cache missing or altered, a merge that is not what was
validated, a broken build, a missing or altered artifact, two commits in a row on
`main`, changes to the workflow. It needs no root, no server and no network but pub.dev,
and only writes in `LAB_WORK` (`~/rc-web-ci-lab`) and `LAB_OUT`.

```bash
# As an unprivileged user, in a disposable Ubuntu 24.04 (python3-yaml, shellcheck, git)
LAB_REPO=/mnt/d/.../remote_control_web LAB_BRANCH=<branch> \
LAB_FLUTTER_CACHE=<directory with flutter_linux_<version>-stable.tar.xz> \
LAB_CPUS=0,1 LAB_OUT=<directory> bash infra/web/lab/ci-lab.sh
```

`LAB_CPUS=0,1` are two threads of one core: a runner of 2 vCPU. Without Flutter:
`lab/check-workflow.py` needs PyYAML and `shellcheck`; `lab/check-select-tests.py` and
`lab/replay-selection.py` only Python and git. `lab/check-test-graph.py` needs Flutter
and `flutter pub get`, on Linux or Windows.
