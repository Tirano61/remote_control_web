# Continuous deployment of the web console

How a commit of `main` becomes the technician console at
`https://soporte.balanzashook.com.ar`, how to set it up the first time, and what to do
when something fails.

**Nothing is deployed yet, and the public console does not exist yet.** The DNS records
are pending, the VPS was not touched, and the workflow has never run on GitHub. The
scripts were run in a disposable Ubuntu 24.04: [what was validated](#what-was-validated).

* First time: [Setup](#setup), in order.
* It failed: [Troubleshooting](#troubleshooting).
* Going back to the previous version: [Rollback](#rollback).

---

## Architecture

```text
pull request to main, push to main, Run workflow
   │
   ▼
GitHub Actions: job "verify"                      (no secret, no access to the VPS)
   Flutter 3.41.6 (SHA-256 pinned) → pub get --enforce-lockfile → format of the
   changed .dart → analyze → tests → production config test → build web
   → bundle checks → web.tar.gz + SHA-256 → GitHub artifact (7 days)
   │
   ▼  only from main: Run workflow + "deploy", or every push with WEB_AUTO_DEPLOY=true
GitHub Actions: job "deploy"                      (environment `production`)
   │  SSH as `rc-web-deploy`, with a key that can run one command
   ▼
VPS   /usr/local/sbin/rc-web-deploy
        upload     SHA-256, safe archive listing, every file against its manifest,
                   commit, production backend → releases/<commit>   (not active)
        activate   current → releases/<commit> (atomic), Nginx serves it?
                   no → current → previous release → the job fails
   │
   ▼
GitHub Actions: "Sitio publico"                   (only with WEB_PUBLIC_URL)
   https://soporte.balanzashook.com.ar/release.txt is that commit; headers; SPA

Browser ──443──► Nginx ──► /opt/teamviewer-propio/web/current/   (static files)
   │
   └──443──► Nginx ──► 127.0.0.1:3000 backend (REST + Socket.IO)   api-soporte...
```

The VPS never compiles: it has no Flutter, Dart or Node for the console, no service for
it and no repository after the setup. Nginx serves the files; a deployment only changes
a symbolic link.

### Files

```text
.github/workflows/deploy.yml       the workflow
config/production.json             the production build configuration (public)
infra/web/
  setup-vps.sh                     prepares the server; run by hand, as root
  bin/rc-web-deploy                the only command the CI key can run
  nginx/                           HTTP (certificates) and HTTPS; nobody installs them
  ci/install-flutter.sh            the pinned Flutter SDK, SHA-256 checked
  ci/check-format.sh               dart format on the .dart files a change touches
  ci/build-web.sh                  flutter build web, production
  ci/check-bundle.sh               what the bundle must and must not contain
  ci/build-artifact.sh             web.tar.gz + SHA-256
  ci/deploy-over-ssh.sh            sends and activates it
  ci/verify-public.sh              checks the public site from outside
  lab/                             tests all of the above in a disposable machine
```

---

## Flutter Web configuration

The console reads three compile-time defines, in one place
(`lib/core/config/build_configuration.dart`):

| Define | Development (default) | Production |
|---|---|---|
| `APP_ENVIRONMENT` | absent or `development` | `production`. Any other value is an error, not a development build |
| `BACKEND_BASE_URL` | absent → `http://localhost:3000`; anything else accepted (LAN, Dev Tunnel) | **required**, no default. `https://`, only an origin (no path, query or credentials), not the technician's own machine |
| `WEBRTC_STUN_URL` | optional development aid | refused: the backend gives the ICE servers |

`config/production.json` is the whole production configuration, and it is public: it ends
up in `main.dart.js`.

```json
{
  "APP_ENVIRONMENT": "production",
  "BACKEND_BASE_URL": "https://api-soporte.balanzashook.com.ar"
}
```

* REST goes to `https://api-soporte.balanzashook.com.ar`; Socket.IO to
  `https://api-soporte.balanzashook.com.ar/technicians`, which `socket_io_client` opens
  as `wss://`. There is no second URL.
* TURN credentials and the ICE servers still come from the backend, per negotiation and
  after login (`GET /remote-sessions/:id/ice-config`). Nothing secret is compiled in;
  `build-web.sh` refuses any define other than those two, and a test does too.
* A production build that does not meet the rules does not fall back to anything: it
  shows *"Esta versión del panel está mal compilada"* with the reasons, and builds no
  HTTP client, socket or token storage. CI stops long before that.
* Development is unchanged: `flutter run -d chrome --web-port=5173` still talks to
  `http://localhost:3000`.

The build itself (`infra/web/ci/build-web.sh`):

```bash
flutter build web --release --dart-define-from-file=config/production.json \
  --base-href=/ --no-web-resources-cdn --csp --no-source-maps --no-wasm-dry-run
```

* `--no-web-resources-cdn`: CanvasKit is served by the site itself, not by
  `www.gstatic.com`. The console no longer depends on that host to start.
* `--csp`: dart2js generates no `eval`-like code, so a Content-Security-Policy without
  `unsafe-eval` can be enforced.
* `web/flutter_bootstrap.js`: Flutter's loader without the deprecated service worker
  ([Browser cache](#browser-cache)).
* On Windows, in Git Bash, prefix it with `MSYS_NO_PATHCONV=1`: otherwise `--base-href=/`
  arrives as `C:/Program Files/Git/` and the build stops.
* Flutter still downloads its fallback fonts from `fonts.gstatic.com` at run time. That
  is how development works too, and it was not changed.

**The backend has to accept this origin.** `CORS_ORIGINS` and `SOCKET_IO_CORS_ORIGINS`
of the backend must contain `https://soporte.balanzashook.com.ar`. That is a variable of
the backend, in `/etc/teamviewer-propio/backend.env`; this repository does not change
it. Without it the console loads and every request is refused by the browser.

---

## Requirements

| | |
|---|---|
| VPS | The one of the backend: Ubuntu 24.04 with Nginx. Nothing else is installed |
| DNS | `soporte.balanzashook.com.ar` → `157.245.243.9` (pending). Also `api-soporte.` for the backend |
| Port 22 | Reachable from GitHub-hosted runners, as for the backend |
| Ports 80 and 443 | Open: certificates and the site |
| Backend | `CORS_ORIGINS` and `SOCKET_IO_CORS_ORIGINS` with `https://soporte.balanzashook.com.ar` |

---

## Setup

Steps 1 and 2 change the VPS and step 3 changes GitHub. All are done by an
administrator. Steps 5 and 6 need the DNS records.

### 1. The key

On the administrator's computer, in a PowerShell window that stays open until step 3.
This key is only for this repository: **not the key of the backend deployment** (the
server refuses it), and not one that opens `root`.

```powershell
$k = "$env:TEMP\rc-web-deploy"; New-Item -ItemType Directory $k | Out-Null
ssh-keygen -t ed25519 -N '""' -C github-actions-web -f "$k\id"
Get-Content "$k\id.pub"
```

### 2. The server

On the VPS, as root. Review the script first: it is short, and it says what it creates.

```bash
git clone --depth 1 git@github.com:Balanzas-Hook/remote_control_web.git /root/rc-web-setup
echo 'PASTE HERE THE LINE OF id.pub' > /root/github-actions-web.pub
less /root/rc-web-setup/infra/web/setup-vps.sh
/root/rc-web-setup/infra/web/setup-vps.sh /root/github-actions-web.pub
```

If the VPS has no key that can read this repository, copy `infra/web` there instead
(`scp -r infra/web root@157.245.243.9:/root/rc-web-setup/`, from a clone on the
computer).

It creates the user `rc-web-deploy`, `/opt/teamviewer-propio/web` and the command
`rc-web-deploy`. It installs nothing, creates no service, gives no sudo, and does not
touch Nginx, the backend, coturn, SSH, the firewall or DNS. Read its warnings (`AVISO`):
one appears if `sshd` would not let `rc-web-deploy` in (`AllowUsers`), and one while Nginx
does not serve the site yet (expected until step 5).

```bash
rc-web-deploy status            # Activa: ninguna
```

### 3. GitHub

**The identity of the server.** It is the same server as the backend: if its
`VPS_SSH_KNOWN_HOSTS` was verified, the same line serves here. Otherwise, on the VPS,
from a session you already trust (the DigitalOcean console, for example):

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

and on the computer:

```powershell
ssh-keyscan -t ed25519 157.245.243.9 | Out-File -Encoding ascii "$k\known_hosts"
ssh-keygen -lf "$k\known_hosts"
```

**The two `SHA256:...` must be identical.** If they are not, stop.

In the repository `remote_control_web`: **Settings → Environments → New environment →
`production`**, with *Deployment branches* limited to `main`. That limit matters more
here than in the backend: this workflow also runs for pull requests, and the environment
is what keeps the key away from them. Then:

| Name | Where | Value |
|---|---|---|
| `VPS_SSH_PRIVATE_KEY` | Secret of the environment | `Get-Content "$k\id" -Raw \| Set-Clipboard`, and paste |
| `VPS_HOST` | Variable of the environment | `157.245.243.9` |
| `VPS_SSH_KNOWN_HOSTS` | Variable of the environment | The line of `$k\known_hosts` that starts with the address, not with `#` |
| `WEB_PUBLIC_URL` | Variable of the environment | **Not yet**: step 6 |
| `WEB_AUTO_DEPLOY` | Variable of the **repository** | **Not yet**: step 7. It is read before the environment, so it cannot be in it |

There is no other secret, and no build variable: the production URL is in
`config/production.json`, reviewed with the code. Finally, delete the key from the
computer: `Remove-Item -Recurse $k`.

*GitHub Free* does not offer environments in private repositories. Then put the same
names in the repository and delete the line `environment: production` from the workflow;
the difference is that any branch with a workflow could read the secret.

### 4. The first deployment

**Actions → Web → Run workflow**, branch `main`. The button exists once the workflow is
in `main`.

1. Without ticking *deploy*: it only verifies and builds. It must be green.
2. Ticking *deploy*.

Before DNS and Nginx exist, the job ends with *Release activa en el servidor* and *Sitio
publico: no comprobado*. That is the expected result: the release is installed and
checked on the disk, and nobody can see it yet. On the VPS:

```bash
rc-web-deploy status
#   Activa:     <commit>
#   Integridad: correcta
#   Nginx:      no comprobado (...)
cat /opt/teamviewer-propio/web/current/release.txt
```

### 5. Nginx and HTTPS

When `soporte.balanzashook.com.ar` resolves to the VPS (`Resolve-DnsName
soporte.balanzashook.com.ar` from the computer, `dig +short soporte.balanzashook.com.ar`
from the VPS). On the VPS, as root:

```bash
# Port 80: certificates and the redirection. Alone first: without a certificate the
# HTTPS file does not load.
install -d /var/www/letsencrypt
cp /root/rc-web-setup/infra/web/nginx/remote-control-web-http.conf.example \
   /etc/nginx/sites-available/remote-control-web-http.conf
ln -s /etc/nginx/sites-available/remote-control-web-http.conf /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx

# The certificate. certbot renews it by itself through the same port-80 file.
apt-get install -y certbot
certbot certonly --webroot -w /var/www/letsencrypt -d soporte.balanzashook.com.ar
certbot renew --dry-run

# HTTPS
cp /root/rc-web-setup/infra/web/nginx/remote-control-web-https.conf.example \
   /etc/nginx/sites-available/remote-control-web-https.conf
ln -s /etc/nginx/sites-available/remote-control-web-https.conf /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
echo 'systemctl reload nginx' > /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh
chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh

rc-web-deploy status            # Nginx: sirve la release activa
curl -s https://soporte.balanzashook.com.ar/release.txt
```

Neither file touches the backend's site: different `server_name`, no `default_server`.
If coturn uses TLS on this server, it has to be on 5349: 443 belongs to Nginx.

### 6. The public check

Create the environment variable `WEB_PUBLIC_URL` = `https://soporte.balanzashook.com.ar`
and run the workflow again with *deploy*. The last step now checks, from GitHub and over
the Internet: that `/release.txt` is the deployed commit, the headers, that reloading a
route gives the console, that a missing `.js` is a 404, the type of `canvaskit.wasm`,
and the redirection from `http://`. Only then is the console *operational*.

Then, by hand: open the console, log in, and run one real assistance with a tablet, with
DevTools open, looking for `[Report Only]` messages: see
[Content-Security-Policy](#content-security-policy).

### 7. Automatic deployments

Only after a manual deployment worked and a real assistance was done through the public
site: create the **repository** variable `WEB_AUTO_DEPLOY` with the value `true` (GitHub
compares without case: `TRUE` counts too). From then on every merge to `main` is
deployed. Delete it, or set anything else, to turn it off.

---

## The workflow

| Started by | Verifies and builds | Deploys |
|---|---|---|
| Pull request to `main` | yes; a new commit cancels the previous run | never |
| Push to `main` | yes | only with `WEB_AUTO_DEPLOY` = `true` |
| *Run workflow* on `main` | yes | only with *deploy* ticked |
| *Run workflow* on another branch | yes | never |

* `GITHUB_TOKEN` can only read the code. The actions are the official ones, pinned by
  commit: `checkout` v7.0.1, `cache` v6.1.0, `upload-artifact` v7.0.2,
  `download-artifact` v8.0.2 (the same commits as the backend where they overlap).
* Flutter is the official archive of 3.41.6, the version of `.metadata`, checked against
  the SHA-256 Google publishes, and never upgraded. It and `~/.pub-cache` are cached;
  the archive is checked again after every restore.
* **Format.** `main` already has files `dart format` would change, so the rule is the one
  the project follows: the `.dart` files a change touches must be formatted. The base
  is the base of the pull request, the previous commit of a push, or `HEAD^`.
* On `main`, one run at a time, and the one in progress is never cancelled; the server
  has its own lock too. Before connecting, `deploy` checks that its commit is still the
  last one of `main`: re-running an old run fails there instead of deploying old code.
* The private key only reaches the step that uses it, and only in the `deploy` job.

### The artifact

`web.tar.gz` contains `build/web` without what the browser never asks for (the 7 MB of
CanvasKit debugging symbols, `.last_build_id`), plus:

* `release.txt`, public: commit, backend, app version, Flutter version and engine.
* `.sha256sums`, not served: the SHA-256 of every file.

11 MB compressed, 32 files and 29 MB installed. Its SHA-256 goes from the job that built it to
the server, which checks it again. The same commit built with the same Flutter gives the
same file, byte by byte.

Before packaging, `check-bundle.sh` refuses a bundle without `index.html`,
`flutter_bootstrap.js`, `main.dart.js`, CanvasKit, the fonts its manifest names or the
production backend; with a development URL (`http://localhost`, `127.`, private
addresses, Dev Tunnels); with source maps, Dart sources, keys or `.env` files; or with
anything shaped like a private key, a JWT, a connection string or a backend secret name.

---

## The server

```text
/opt/teamviewer-propio/web/           rc-web-deploy:www-data 0750 (Nginx enters, nobody else)
    current -> releases/<commit>      the only thing a deployment changes
    releases/<commit>/                files 0444, directories 0555: nobody writes
    shared/deployments.log            date, commit, result
    shared/verified/                  releases that were served: where a rollback may go
/var/lib/rc-web-deploy/.ssh/          root: the key and its single command
/usr/local/sbin/rc-web-deploy         root
```

### The user

| | `rc-web-deploy` |
|---|---|
| Access | The SSH key of this repository. No password, no shell of its own |
| Can run | `rc-web-deploy upload`, `activate` and `status`, nothing else |
| As root | Nothing: no sudo rule |
| Groups | Its own only: not `docker`, not `www-data`, not `sudo` |
| Writes | `/opt/teamviewer-propio/web` |

It cannot read `/etc/teamviewer-propio/backend.env` or the JWT secrets, enter the
backend's releases, restart NestJS, use Docker (coturn), read coturn's certificate, or
change Nginx. The backend's `deploy` user cannot enter the console's directory either.
The key opens no shell, terminal, tunnel or file transfer (`restrict`), and
`rc-web-deploy` cannot change its own `authorized_keys`.

**What this does not prevent.** Whoever has the key can publish any console at that
address; the technicians would log in to it. It is inherent to deploying automatically:
the key is worth as much as the console, and whoever can change `main` or the secrets of
the repository can reach it.

### What the server checks

On `upload`, before anything is installed:

* The SHA-256 of what arrived, which also catches a cut transfer; at most 100 MB.
* The listing, before extracting: only files and directories (no symbolic or hard
  links, devices, FIFOs), names without `..`, spaces or a leading dot (except the
  manifest), no repeated entries, no setuid, at most 5000 entries and 300 MB unpacked.
* After extracting into a temporary directory: the required files, every file against
  `.sha256sums` and no file outside it, the commit in `release.txt`, the production
  backend in `release.txt` and in `main.dart.js`, no development URL, no forbidden file.

The backend URL is fixed in `rc-web-deploy`: a release built against another backend is
refused, even if the workflow was changed to build it. Changing it means changing
`config/production.json` and running `setup-vps.sh` again.

On `activate`, the same again against the installed copy (it may have changed on the
disk), plus the permissions; then the link, and then Nginx:

| Nginx answers `https://soporte.balanzashook.com.ar/release.txt` on 127.0.0.1 with | The deployment |
|---|---|
| this commit | is good |
| another commit (5 attempts) | failed: the previous release goes back |
| nothing usable (no site yet, no certificate, 404) | is good, and says *Nginx: no comprobado* |

---

## Releases

* Identified by the commit. An installed release never changes: uploading the same
  commit again with other content is refused.
* `upload` and `activate` take the same lock: a second deployment at the same time is
  refused (*hay otro despliegue en marcha*), and the workflow never starts one.
* **Atomic activation.** The new link is created aside and replaces `current` with a
  `rename`: Nginx serves the old release or the new one, never a mixture or nothing.
* After a good deployment, the active release and the last five that were served are
  kept; the rest are deleted, failed ones included. The active one is never deleted.
* Every result goes to `shared/deployments.log` and to the journal
  (`journalctl -t rc-web-deploy`).

---

## Rollback

**Automatic**, when Nginx does not serve the new release after the switch: `current`
goes back to the previous one, which is checked again. The job ends in red either way:

| The job says | The site |
|---|---|
| *No desplegado* | never changed |
| *la version anterior esta activa de nuevo* | serves the previous version |
| *la version anterior tampoco supera la comprobacion* | `current` is the previous one, but Nginx does not serve it: Nginx is wrong, not the release |
| *No habia una version anterior* | the first deployment failed; nothing is published |
| *Resultado desconocido* | the connection was cut. The server finishes on its own, rollback included |

**By hand**, when the release is served but does something wrong. On the VPS, as root:

```bash
rc-web-deploy status              # installed releases; ok = was served
rc-web-deploy rollback            # the one served before the active one
rc-web-deploy rollback <commit>   # a specific one, if it was ever served
```

Each `rollback` goes one step further back. They are not available over SSH: the CI key
can deploy, not choose old versions. Then revert the change in `main`, or the next
deployment brings it back.

A rollback only changes the link: seconds, no rebuild. The browsers follow it like any
deployment (next section).

---

## Browser cache

Nothing Flutter Web produces has a content hash in its name: `main.dart.js`,
`canvaskit.wasm` and the assets keep their names between versions. A long cache would keep
old code after a deployment or, worse, after a rollback. So:

* **Every file is `Cache-Control: no-cache`**: the browser keeps it, and asks before
  using it. With the `ETag`, an unchanged file is a `304` without body.
* `rc-web-deploy` keeps the date (and so the `ETag`) of the files that did not change
  between releases, and gives the others a date later than any previous release. In the
  lab, after a deployment that only changed `main.dart.js`: `canvaskit.wasm` and
  `index.html` kept their `ETag` (a `304`), and `main.dart.js` got a new one and was
  downloaded again. After a rollback, the same in the other direction.
* **No service worker.** Flutter 3.41 still generates `flutter_service_worker.js`, but
  only one that unregisters itself, and its default loader registers it only on a site
  that already had one. `web/flutter_bootstrap.js` is that loader without the service
  worker at all: this site never had one, so nothing changes for the browser, no offline
  copy can survive a deployment or a rollback, and the build loses the random
  `serviceWorkerVersion` that made two builds of a commit differ. `check-bundle.sh`
  refuses a bundle without the template. The generated file is still published, and
  served `no-cache`, in case a browser ever registered it.
* **A console already open** keeps running the version it loaded, in memory, until it is
  reloaded. A deployment does not interrupt it: it loads nothing else from the site
  afterwards (no deferred parts), and its session, socket and WebRTC are with the
  backend. The next reload gets the new version.
* **A page loading at the very moment of the switch** may get `index.html` of one release
  and `main.dart.js` of the other. If it fails to start, reloading fixes it. Deploy
  outside support hours, as for the backend.
* Do not put a CDN or a cache in front without keeping `no-cache`, and do not enable
  `open_file_cache` in Nginx for this site.

---

## Nginx

`infra/web/nginx/`, installed by hand in [step 5](#5-nginx-and-https):

| | |
|---|---|
| Root | `/opt/teamviewer-propio/web/current` |
| Routes | A path with an extension is that file or `404`, never `index.html`. Any other path (a route of the app, reloaded) is `index.html`. Hidden files (`.sha256sums`) are `404` |
| Methods | Only reading: `POST` and the rest are `405`, bodies at most 1 KB |
| Types | `mime.types` of Ubuntu: `application/wasm`, `application/javascript`, fonts as `application/octet-stream`; `NOTICES` as text |
| Compression | gzip for JavaScript, WebAssembly, JSON, text and fonts: `main.dart.js` and `canvaskit.wasm` travel at less than half |
| TLS | 1.2 and 1.3, HTTP/2, certificate of Let's Encrypt |

### Security headers

| Header | Why |
|---|---|
| `Strict-Transport-Security: max-age=31536000` | HTTPS only, for this host (not its subdomains) |
| `X-Frame-Options: DENY` | A console that controls devices cannot be framed by another page (clickjacking) |
| `X-Content-Type-Options: nosniff` | Scripts and WebAssembly only with their type |
| `Referrer-Policy: no-referrer` | No URL of the console leaves it. The backend checks `Origin`, which is still sent |
| `Cross-Origin-Opener-Policy: same-origin` | No other window keeps a reference to the console |
| `Permissions-Policy: camera=(), microphone=(), display-capture=(), …` | The console only receives video and data; WebRTC does not depend on these |

`Cross-Origin-Embedder-Policy` is not set: it would block the fonts of
`fonts.gstatic.com`.

### Content-Security-Policy

The configuration sends a candidate policy as **`Content-Security-Policy-Report-Only`**:
the browser reports violations in the DevTools console and blocks nothing.

```text
default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline';
img-src 'self' data: blob:; font-src 'self' data: https://fonts.gstatic.com;
connect-src 'self' https://api-soporte.balanzashook.com.ar wss://api-soporte.balanzashook.com.ar https://fonts.gstatic.com;
media-src 'self' blob:; worker-src 'self' blob:; manifest-src 'self'; object-src 'none';
base-uri 'self'; form-action 'none'; frame-ancestors 'none'
```

In the lab it was also **enforced** in Chrome: the console started, CanvasKit loaded, and
a WebRTC loop (video track and data channel) worked, without one violation. What the lab
could not try is a real login, Socket.IO and an assistance with a tablet through the real
backend and TURN. So: after the first real assistance through
`https://soporte.balanzashook.com.ar` with DevTools open and no `[Report Only]` message,
change `Content-Security-Policy-Report-Only` to `Content-Security-Policy` in the HTTPS
file, `nginx -t && systemctl reload nginx`, and repeat the assistance.

---

## Updating

* **The console**: merge to `main`.
* **`rc-web-deploy`, the user or the CI key**: deployments do not change them. `git pull`
  in `/root/rc-web-setup` and run `setup-vps.sh` again: it keeps the releases.
* **Rotating the key**: a new pair, `setup-vps.sh` with the new `.pub` (it replaces the
  previous one), and the secret in GitHub. To cut access right away:
  `rm /var/lib/rc-web-deploy/.ssh/authorized_keys`.
* **Flutter**: `FLUTTER_VERSION` and `FLUTTER_SHA256` in the workflow, from
  `releases_linux.json`, together with the developers' version (`.metadata`).
* **The production backend URL**: `config/production.json`, `BACKEND` in
  `infra/web/bin/rc-web-deploy` (then `setup-vps.sh`), the `connect-src` of the CSP, and
  the CORS variables of the backend.
* **The actions**: their commit and the comment with the version, from the official
  repository.

## Troubleshooting

| Symptom | Where to look |
|---|---|
| `Falta configurar en GitHub: ...` | The name, and whether it is in the environment or the repository |
| `VPS_SSH_PRIVATE_KEY no es una clave privada valida` | The whole file has to be pasted, with its first and last lines |
| `Host key verification failed` | The server is not the expected one. Verify the fingerprint again (step 3). Never turn the check off |
| `Permission denied (publickey)` | `journalctl -u ssh`. Run `setup-vps.sh` again with the right `.pub`; `AllowUsers` must include `rc-web-deploy` |
| `Connection timed out` | Port 22 at the DigitalOcean firewall |
| `main ya esta en ...` | A newer commit exists: run the workflow again, not the old run |
| `Hay .dart cambiados sin formatear` | `dart format <files>` on the files it lists, and commit |
| `config/production.json: ...` | Only `APP_ENVIRONMENT=production` and an `https://` origin are accepted |
| `check-bundle: ...` | The bundle lacks something, or contains a development URL or something secret |
| `release.txt no apunta a https://api-soporte...` | The release was built for another backend: see *Updating* |
| `hay otro despliegue en marcha` | Wait. The lock disappears with the process that holds it |
| `ya esta instalada con otro contenido` | That commit was built again with another Flutter. If it is not the active one, delete its directory as root |
| `Nginx NO sirve la release activa: sirve <commit>` | Nginx serves something other than `current`: its `root`, or `open_file_cache` |
| `Nginx: no comprobado (...)` | Not a failure: the site is not configured yet, or the certificate is missing. The reason is in brackets |
| *Sitio publico con problemas* | DNS, certificate or Nginx; the release is active on the server. `verify-public.sh` names each problem |
| The console says *mal compilada* | A build outside the workflow. Rebuild with `infra/web/ci/build-web.sh` |
| The console loads but every request fails | `CORS_ORIGINS` / `SOCKET_IO_CORS_ORIGINS` of the backend, and the DNS of `api-soporte.` |
| An old version after deploying | `rc-web-deploy status`, then `curl -sI .../main.dart.js` must say `no-cache`. A CDN or proxy in front? |

## Pending: DNS

| | Needed for |
|---|---|
| `soporte.balanzashook.com.ar` A → `157.245.243.9` | [step 5](#5-nginx-and-https) onwards: certificate, Nginx, the public check |
| `api-soporte.balanzashook.com.ar` A → `157.245.243.9` | the console talking to the backend at all (it is compiled in), and the backend's own certificate and Nginx |
| `turn-soporte.balanzashook.com.ar` A → `157.245.243.9` | TURN for assistances across networks (backend and coturn) |

Until the first two exist and step 6 is green, the console is **installed, not
operational**.

---

## What was validated

2026-12-17, Prompt 38. Nothing was run on the VPS, on GitHub or against Neon, and no DNS,
certificate or tablet was involved.

**On the development computer** (Windows 11, Flutter 3.41.6): `flutter analyze` without
issues; `flutter test`, 2767 passed and 1 skipped (the production-mode test, which runs
apart with `config/production.json` and passed); the production build twice, with the
same files.

**In a disposable Ubuntu 24.04** (WSL: systemd 255, OpenSSH 9.6, Nginx 1.24, Docker 29,
Node 24.24 for the backend's installer): `infra/web/lab/lab.sh`, 227 checks, 0 failures,
with the same scripts the workflow and the VPS use, and the backend installed next to the
console with **its own** `setup-vps.sh`:

| | |
|---|---|
| CI on Linux | Flutter 3.41.6 from Google's archive with the workflow's SHA-256 (another SHA-256 is not installed); `pub get --enforce-lockfile`; format of the changed `.dart` (an unformatted one fails the step); `analyze`; 2767 tests; the production configuration test |
| Production build | the production backend in `main.dart.js`, no local URL, CanvasKit from the site. Refused before compiling: `development`, `http://`, `localhost`, an extra define |
| Development | without defines the build still uses `http://localhost:3000`, and that bundle is refused as a production artifact; a production build without URL too |
| Artifact | 11 MB, 32 files; the same commit twice gives the same bytes; no symbols, maps or sources. Refused: without `main.dart.js` or `flutter_bootstrap.js`, with a planted secret, with a source map, with uncommitted changes |
| SHA-256 | changed bytes, a cut transfer, another commit's artifact, more than 100 MB: refused by the server, nothing installed; a different artifact is not even sent |
| Hostile archives | path traversal, absolute path, symbolic and hard link, FIFO, device, setuid, hidden `.env`, a space, a repeated entry, 6000 entries, 400 MB of zeros, a missing `index.html`, another backend, a development URL, a source map, a file changed or added after the manifest: all refused, nothing written anywhere |
| Installer | refuses a private key and the backend's key; repeating it changes nothing; refuses a user with extra groups; no sudo, no service; the backend, coturn, SSH and the firewall unchanged |
| SSH | another host key, an unauthorized key, the backend's key, the server down: no connection. The key gives no shell, other command, chained or second-line command, path outside `releases/`, admin mode, `scp`, `sftp` or tunnel; `root` does not accept it |
| Deployments | the first one failing (nothing published), the first, the second, the same again. During v1 → v2, about 200 requests (197 and 208 in two runs): all `200`, all v1 or v2, and the link never missing |
| Failures | Nginx not serving the new release (back to the previous, 10); nor the previous (11); the connection cut during the activation (the server finished and went back alone); an installed release changed on the disk (refused, nothing changed); two at once (the second refused) |
| Rollback | as root: one step, another step, to a commit; refused to a release never served, to the active one, by another user and over SSH. The `ETag`s follow |
| Retention | five kept, the oldest and the failed ones deleted, the active one kept even when it is the oldest of six |
| Permissions | files 0444, directories 0555; `www-data` reads and cannot write; `nobody`, `rc-backend`, `deploy` and `runner` cannot enter |
| Isolation | `rc-web-deploy` cannot read `backend.env`, enter or write the backend's releases, use sudo, restart the backend, use Docker, read coturn's key or change Nginx; the backend cannot enter the console's directory; the same Nginx process all along |
| Nginx | the port-80 file alone, then HTTPS; ACME challenge and redirection; SPA routes; `404` for missing files and metadata; `405` for `POST`; `no-cache` on every file; types; gzip; `304`; every header, also on a `404` |
| Public check | `verify-public.sh` green against the lab's Nginx (real names through `/etc/hosts`, a lab CA, no `-k`); it fails with another commit, and says *not checked* without `WEB_PUBLIC_URL` |
| Credentials | planted secrets (`backend.env`, coturn's key, the CI's environment) and the private key: in no output, journal, history, artifact or published file |

**In Chrome 159** (`infra/web/lab/browser-check.js`, the lab's Nginx and release), 20
checks, 0 failures, with the CSP as served (report only) and enforced: the login screen
appears, a reloaded route gives the console, no service worker, CanvasKit from the site,
only `fonts.gstatic.com` besides it, a WebRTC loop (10 video frames and a data channel
message) under those headers, no JavaScript exception and **no CSP violation**; a control
inline script was blocked when enforced and only reported otherwise. A production build
without `BACKEND_BASE_URL` shows its error screen and requests no backend.

**The workflow file** was only checked locally: its YAML, triggers and permissions, the
six actions pinned by commit, the secret in one step, `shellcheck` on every `run:`, and
the condition of `deploy` with 28 combinations (it deploys only from `main`: *Run
workflow* with *deploy*, or a push with `WEB_AUTO_DEPLOY` true in any case).

**Not validated**: GitHub Actions itself (runners, caches, environment, secrets,
artifacts, concurrency); the network between GitHub and the VPS; the VPS; DNS; Let's
Encrypt; the backend's CORS for the new origin; a login, Socket.IO and an assistance
through the public site; the CSP with the real backend and TURN. The
[first deployment](#4-the-first-deployment) and [step 6](#6-the-public-check) are that test.
