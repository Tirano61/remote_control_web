#!/bin/bash
#
# Prueba el CI y el despliegue de la consola web en un Ubuntu 24.04 DESECHABLE con
# systemd: compila con los scripts del workflow, prepara el servidor como en el VPS
# (con el backend al lado, instalado con SU setup-vps.sh), despliega por SSH y provoca
# cada fallo. Como montarlo: infra/web/README.md.
#
#   touch /etc/rc-web-deploy-lab      # "esta maquina se puede destruir"
#   infra/web/lab/lab.sh              # como root, unos 15 minutos
#
# NO prueba GitHub Actions: prueba lo que el workflow ejecuta.
#
# Variables:
#   LAB_REPO           repositorio web (se clona; solo cuentan los commits)
#   LAB_BRANCH         rama a probar
#   LAB_BACKEND_REPO   repositorio del backend: solo se LEE su infra/backend
#   LAB_FLUTTER_CACHE  directorio con flutter_linux_<version>-stable.tar.xz
#   LAB_NODE_TARBALL   node-v24.*-linux-x64.tar.xz (lo exige el setup del backend)

set -uo pipefail
export LC_ALL=C

[ -f /etc/rc-web-deploy-lab ] && [ "$(id -u)" = 0 ] ||
  { echo 'lab: solo como root en una maquina con /etc/rc-web-deploy-lab' >&2; exit 1; }

REPO=${LAB_REPO:?} BRANCH=${LAB_BRANCH:?} BACKEND_REPO=${LAB_BACKEND_REPO:?}
FLUTTER_CACHE=${LAB_FLUTTER_CACHE:?} NODE_TARBALL=${LAB_NODE_TARBALL:?}
W=/srv/rc-web-lab
SRC=$W/src
INFRA=$W/infra
BASE=/opt/teamviewer-propio/web
SITE=soporte.balanzashook.com.ar
BACKEND_URL=https://api-soporte.balanzashook.com.ar
NGINX_SITE=/etc/nginx/sites-available/rc-web-https.conf
HERE=$(cd "$(dirname "$0")" && pwd)
failures=0 count=0

section() { printf '\n== %s\n' "$*"; }
check() { # descripcion comando...
  local name=$1; shift
  count=$((count + 1))
  if "$@" >/dev/null 2>&1; then echo "ok    $name"; else failures=$((failures + 1)); echo "FALLO $name"; fi
}
not() { ! "$@"; }
refuse() { local name=$1; shift; check "$name" not "$@"; }
says() { # descripcion texto comando...: falla, y por ese motivo
  local name=$1 text=$2; shift 2
  check "$name" refused_with "$text" "$@"
}
refused_with() { local text=$1 output; shift; output=$("$@" 2>&1) && return 1; grep -qF -- "$text" <<<"$output"; }
as_runner() { runuser -u runner -- env HOME=/home/runner PATH="$W/flutter/bin:$PATH" "$@"; }
as_web() { runuser -u rc-web-deploy -- "$@"; }

# --- Preparacion -------------------------------------------------------------

section 'Preparacion'
rm -rf "$W" /opt/teamviewer-propio /etc/teamviewer-propio /var/lib/rc-web-deploy /var/lib/rc-backend-deploy \
  /usr/local/sbin/rc-web-deploy /usr/local/sbin/rc-backend-deploy /etc/sudoers.d/remote-control-backend-deploy \
  /etc/systemd/system/remote-control-backend.service /etc/remote-control-coturn /var/www/letsencrypt
rm -f /etc/nginx/sites-enabled/rc-* /etc/nginx/sites-available/rc-*
userdel rc-web-deploy 2>/dev/null; userdel deploy 2>/dev/null; userdel rc-backend 2>/dev/null
id runner >/dev/null 2>&1 || useradd -m runner
install -d -o runner -g runner "$W" "$W/out"
cp -r "$HERE/.." "$INFRA"
chown -R runner "$INFRA"

# Node 24 para todos los usuarios, como lo exige el setup del backend.
[ "$(node --version 2>/dev/null | cut -d. -f1)" = v24 ] ||
  tar -xJf "$NODE_TARBALL" -C /usr/local --strip-components=1 --exclude='*/CHANGELOG.md' --exclude='*/README.md'

# Certificados de una CA del laboratorio, que el sistema acepta: curl comprueba como
# en produccion, sin -k.
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 \
  -subj '/CN=rc-web-lab CA' -keyout $W/ca.key -out $W/ca.crt 2>/dev/null
for name in $SITE api.example.net; do
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj "/CN=$name" \
    -addext "subjectAltName=DNS:$name" -keyout "$W/$name.key" -out "$W/$name.csr" 2>/dev/null
  openssl x509 -req -in "$W/$name.csr" -CA $W/ca.crt -CAkey $W/ca.key -CAcreateserial -days 2 \
    -copy_extensions copy -out "$W/$name.crt" 2>/dev/null
done
cp $W/ca.crt /usr/local/share/ca-certificates/rc-web-lab.crt && update-ca-certificates >/dev/null 2>&1
grep -q "$SITE" /etc/hosts || echo "127.0.0.1 $SITE api.example.net" >>/etc/hosts

# --- CI: los pasos del workflow, en Linux, como un usuario sin privilegios ------

section 'CI: instalar Flutter'
# El repositorio de Windows es de otro usuario: git lo exige explicito.
as_runner git config --global --add safe.directory "$REPO"
as_runner git config --global --add safe.directory "$REPO/.git"
as_runner git clone -q --branch "$BRANCH" "$REPO" $SRC && cd $SRC || exit 1
as_runner git config user.name lab; as_runner git config user.email lab@example.net
FLUTTER_VERSION=$(sed -n 's/^  FLUTTER_VERSION: //p' .github/workflows/deploy.yml)
FLUTTER_SHA256=$(sed -n 's/^  FLUTTER_SHA256: //p' .github/workflows/deploy.yml)
install -d -o runner $W/cache && cp "$FLUTTER_CACHE/flutter_linux_$FLUTTER_VERSION-stable.tar.xz" $W/cache/
chown runner $W/cache/*
says 'version no valida' 'version no valida' as_runner infra/web/ci/install-flutter.sh 3.41 "$FLUTTER_SHA256" $W/f
says 'SHA-256 con otro formato' '64 caracteres' as_runner infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" abc $W/f
# Con otro SHA-256 no usa el de la cache: lo borra e intenta descargarlo (aqui, sin
# red). En una cache aparte, con un enlace duro, para no perder el bueno.
install -d -o runner $W/cache-other && ln $W/cache/flutter_linux_$FLUTTER_VERSION-stable.tar.xz $W/cache-other/
refuse 'un SDK con otro SHA-256 no se instala' as_runner env https_proxy=http://127.0.0.1:9 \
  infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$(printf '0%.0s' {1..64})" $W/f $W/cache-other
refuse '  y no queda nada extraido' test -e $W/f/bin/flutter
check "Flutter $FLUTTER_VERSION con el SHA-256 del workflow" \
  as_runner infra/web/ci/install-flutter.sh "$FLUTTER_VERSION" "$FLUTTER_SHA256" $W/flutter $W/cache
as_runner flutter --version >$W/out/flutter-version.log 2>&1

section 'CI: comprobaciones'
check 'pub get --enforce-lockfile' as_runner flutter pub get --enforce-lockfile
BASE_COMMIT=$(as_runner git merge-base HEAD origin/main)
check 'formato de los .dart cambiados' as_runner infra/web/ci/check-format.sh "$BASE_COMMIT"
as_runner sh -c 'printf "void   lab( ){ }\n" >lib/lab_unformatted.dart && git add lib/lab_unformatted.dart && git commit -qm lab'
says 'un .dart sin formatear hace fallar el paso' 'sin formatear' as_runner infra/web/ci/check-format.sh "$BASE_COMMIT"
as_runner git reset -q --hard HEAD~1
check 'un push sin base conocida compara con HEAD^' as_runner infra/web/ci/check-format.sh 0000000000000000000000000000000000000000
check 'flutter analyze' as_runner sh -c 'flutter analyze >$0 2>&1' $W/out/analyze.log
check 'flutter test' as_runner sh -c 'flutter test >$0 2>&1' $W/out/test.log
tail -n 1 $W/out/test.log | sed 's/^/        /'
check 'configuracion de produccion (test con config/production.json)' \
  as_runner flutter test --dart-define-from-file=config/production.json test/core/this_build_configuration_test.dart

section '1, 2 y 3. Compilacion de produccion y configuracion'
for change in 's/"production"/"development"/' 's#https://api-soporte#http://api-soporte#' \
  's#https://api-soporte.balanzashook.com.ar#https://localhost:3000#' \
  's#^}#,"TURN_AUTH_SECRET":"CANARIO-turn"}#'; do
  as_runner sed -i "$change" config/production.json
  says "build-web rechaza: $change" 'config/production.json' as_runner infra/web/ci/build-web.sh
  as_runner git checkout -q config/production.json
done
check 'build-web.sh compila' as_runner sh -c 'infra/web/ci/build-web.sh >$0 2>&1' $W/out/build-web.log
check 'main.dart.js usa el backend de produccion' grep -qF "\"$BACKEND_URL\"" build/web/main.dart.js
refuse 'y ninguna URL local' grep -qE 'https?://(localhost|127\.)' build/web/main.dart.js
check 'CanvasKit desde el propio sitio' grep -qF '"useLocalCanvasKit":true' build/web/flutter_bootstrap.js
cp -a build/web $W/pristine-web

# Secretos falsos en el entorno de quien compila: no pueden acabar en el artefacto.
export CANARIES='CANARIO-jwt-usuario-0123456789abcdef
CANARIO-jwt-dispositivo-0123456789abcdef
CANARIO-turn-0123456789abcdef0123456789abcdef
CANARIO-postgres
CANARIO-ci-entorno'
build_artifact() { # salida
  as_runner env JWT_SECRET_KEY=CANARIO-ci-entorno CHECK_BUNDLE_CANARIES="$CANARIES" \
    infra/web/ci/build-artifact.sh "$1"
}
sha() { cat "$W/$1/sha"; }
digest() { cut -d' ' -f1 "$W/$1/web.tar.gz.sha256"; }

section '4. Artefacto'
check 'se crea' build_artifact $W/v1 && as_runner git rev-parse HEAD >$W/v1/sha
tar -tzf $W/v1/web.tar.gz | sort >$W/out/v1.list
check 'lleva release.txt y el manifiesto' bash -c "grep -qx './release.txt' $W/out/v1.list && grep -qx './.sha256sums' $W/out/v1.list"
refuse 'sin simbolos, .last_build_id, mapas ni fuentes' grep -qE '\.(symbols|map|dart)$|last_build_id' $W/out/v1.list
check 'release.txt declara commit y backend' bash -c \
  "tar -xzOf $W/v1/web.tar.gz ./release.txt | grep -qx 'commit $(sha v1)' && tar -xzOf $W/v1/web.tar.gz ./release.txt | grep -qx 'backend $BACKEND_URL'"
# Reproducible: compilar otra vez el mismo commit da el mismo fichero.
as_runner sh -c 'infra/web/ci/build-web.sh >/dev/null 2>&1'
build_artifact $W/again >/dev/null 2>&1
check 'el mismo commit da el mismo artefacto, byte a byte' cmp $W/v1/web.tar.gz $W/again/web.tar.gz
du -h $W/v1/web.tar.gz | sed 's/^/        tamano: /'

section '3. Desarrollo, como siempre'
as_runner sh -c 'rm -rf build/web && flutter build web --release --no-wasm-dry-run >/dev/null 2>&1'
check 'sin defines compila contra http://localhost:3000' grep -qF '"http://localhost:3000"' build/web/main.dart.js
says '  y ese bundle no se empaqueta para produccion' 'URLs de desarrollo' build_artifact $W/dev
# Production sin URL: el literal de desarrollo puede quedar en el codigo, pero la
# consola elige la pantalla de error y nunca lo usa (tests, y Chrome en
# browser-check.js). Lo que se comprueba aqui: que ese bundle no se publica.
as_runner sh -c 'rm -rf build/web && flutter build web --release --no-wasm-dry-run --dart-define=APP_ENVIRONMENT=production >/dev/null 2>&1'
says 'production sin BACKEND_BASE_URL no se empaqueta' "no usa $BACKEND_URL" build_artifact $W/nourl
cp -a build/web $W/nourl-web

section '7. Archivos obligatorios y contenido prohibido, en el CI'
restore() { rm -rf build/web && cp -a $W/pristine-web build/web && chown -R runner build/web; }
restore; rm build/web/main.dart.js
says 'sin main.dart.js no se empaqueta' 'falta build/web' build_artifact $W/broken
restore; rm build/web/flutter_bootstrap.js
says 'sin flutter_bootstrap.js tampoco' 'falta flutter_bootstrap.js' build_artifact $W/broken
restore; echo CANARIO-postgres >>build/web/assets/NOTICES
says 'un secreto plantado se detecta' 'no puede publicarse' build_artifact $W/broken
restore; touch build/web/main.dart.js.map
says 'un mapa de fuentes no se publica' 'no se publican' build_artifact $W/broken
restore; as_runner sh -c 'echo x >>README.md'
says 'con cambios sin commit no se empaqueta' 'sin commit' build_artifact $W/broken
as_runner git checkout -q README.md

# Mas releases: un commit nuevo y un cambio en main.dart.js (como cualquier cambio de
# codigo), empaquetados con el mismo script. CanvasKit y los assets no cambian.
variant() { # nombre
  as_runner git commit -q --allow-empty -m "lab $1" && restore &&
    printf '\n// lab %s\n' "$1" >>build/web/main.dart.js &&
    build_artifact "$W/$1" >"$W/out/build-$1.log" 2>&1 && as_runner git rev-parse HEAD >"$W/$1/sha"
}
for version in v2 v3 v4 v5 v6 v7 v8; do variant $version; done
restore

# --- Servidor ----------------------------------------------------------------

section '9. Servidor: el backend como en el VPS'
ssh-keygen -q -t ed25519 -N '' -C github-actions-web -f $W/ci
ssh-keygen -q -t ed25519 -N '' -C github-actions-backend -f $W/backend-ci
ssh-keygen -q -t ed25519 -N '' -C otra -f $W/other
cp -r "$BACKEND_REPO/infra/backend" $W/backend-infra
check 'setup-vps.sh del backend, sin cambios' bash -c "'$W/backend-infra/setup-vps.sh' $W/backend-ci.pub >$W/out/backend-setup.log 2>&1"
sed -i -e "s#^DATABASE_URL=.*#DATABASE_URL=postgres://u:CANARIO-postgres@127.0.0.1/x#" \
  -e 's/^JWT_SECRET_KEY=.*/JWT_SECRET_KEY=CANARIO-jwt-usuario-0123456789abcdef/' \
  -e 's/^DEVICE_JWT_SECRET=.*/DEVICE_JWT_SECRET=CANARIO-jwt-dispositivo-0123456789abcdef/' \
  -e 's/^TURN_AUTH_SECRET=.*/TURN_AUTH_SECRET=CANARIO-turn-0123456789abcdef0123456789abcdef/' \
  /etc/teamviewer-propio/backend.env
# coturn: su clave TLS, solo para root; y Docker, que lo ejecuta.
install -d -m 0700 /etc/remote-control-coturn/tls
echo 'CANARIO-coturn-clave' >/etc/remote-control-coturn/tls/privkey.pem && chmod 0600 /etc/remote-control-coturn/tls/privkey.pem
systemctl start docker

# Nginx: el ejemplo del backend y los dos de la consola, en el orden documentado.
sed -e "s#/etc/letsencrypt/live/api.example.net/fullchain.pem#$W/api.example.net.crt#" \
  -e "s#/etc/letsencrypt/live/api.example.net/privkey.pem#$W/api.example.net.key#" \
  "$W/backend-infra/nginx/remote-control-backend.conf.example" >/etc/nginx/sites-available/rc-backend.conf
ln -sf /etc/nginx/sites-available/rc-backend.conf /etc/nginx/sites-enabled/
install -d /var/www/letsencrypt/.well-known/acme-challenge
echo lab-token >/var/www/letsencrypt/.well-known/acme-challenge/lab-token
cp "$INFRA/nginx/remote-control-web-http.conf.example" /etc/nginx/sites-available/rc-web-http.conf
ln -sf /etc/nginx/sites-available/rc-web-http.conf /etc/nginx/sites-enabled/
check 'Nginx acepta el fichero de puerto 80 solo' nginx -t
systemctl restart nginx
check '  y sirve el reto de Let'\''s Encrypt' bash -c "curl -fsS http://$SITE/.well-known/acme-challenge/lab-token | grep -qx lab-token"
check '  y redirige lo demas a https' bash -c "[ \"\$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' http://$SITE/x)\" = '301 https://$SITE/x' ]"
sed -e "s#/etc/letsencrypt/live/$SITE/fullchain.pem#$W/$SITE.crt#" \
  -e "s#/etc/letsencrypt/live/$SITE/privkey.pem#$W/$SITE.key#" \
  "$INFRA/nginx/remote-control-web-https.conf.example" >$NGINX_SITE
ln -sf $NGINX_SITE /etc/nginx/sites-enabled/
check 'Nginx acepta el fichero HTTPS con el certificado' nginx -t
systemctl reload nginx
nginx_root() { # directorio: para provocar fallos, Nginx sirve algo que no es `current`
  sed -i "s#^    root  .*#    root  $1;#" $NGINX_SITE && nginx -t 2>/dev/null && systemctl reload nginx && sleep 1
}

section '16. Instalador de la consola'
firewall() { nft list ruleset 2>/dev/null | sed 's/counter packets [0-9]* bytes [0-9]*//' | sort | sha256sum; }
backend_state() {
  { find /opt/teamviewer-propio/backend /etc/teamviewer-propio /var/lib/rc-backend-deploy /etc/sudoers.d \
      /etc/systemd/system/remote-control-backend.service /etc/remote-control-coturn -printf '%p %U %G %m %s %T@\n'
    sha256sum /etc/teamviewer-propio/backend.env /usr/local/sbin/rc-backend-deploy /var/lib/rc-backend-deploy/.ssh/authorized_keys
  } 2>/dev/null | sort | sha256sum
}
mkdir -p /run/sshd
before_ssh=$(sshd -T | sha256sum) before_fw=$(firewall) before_backend=$(backend_state)
says 'rechaza la clave privada' 'es la clave PRIVADA' "$INFRA/setup-vps.sh" $W/ci
says 'rechaza la clave del backend' 'necesita una propia' "$INFRA/setup-vps.sh" $W/backend-ci.pub
check 'se ejecuta hasta el final' bash -c "'$INFRA/setup-vps.sh' $W/ci.pub >$W/out/setup.log 2>&1 && grep -q 'No se ha publicado nada' $W/out/setup.log"
setup_state() { stat -c '%n %U %G %a' /var/lib/rc-web-deploy{,/.ssh,/.ssh/authorized_keys} $BASE{,/releases,/shared} /usr/local/sbin/rc-web-deploy; }
setup_state >$W/out/setup-state.1
same_setup() { "$INFRA/setup-vps.sh" $W/ci.pub >/dev/null 2>&1 && setup_state | diff -q - $W/out/setup-state.1; }
check 'repetirlo deja lo mismo' same_setup
usermod -aG docker rc-web-deploy
says 'se niega si el usuario tiene otros grupos' 'otros grupos' "$INFRA/setup-vps.sh" $W/ci.pub
gpasswd -d rc-web-deploy docker >/dev/null
check 'sin shell propia ni contrasena' bash -c "[ \"\$(getent shadow rc-web-deploy | cut -d: -f2)\" = '*' ]"
check 'solo su grupo' test "$(id -nG rc-web-deploy)" = rc-web-deploy
check 'authorized_keys: de root, restrict y el comando' bash -c \
  "[ \"\$(stat -c '%U %a' /var/lib/rc-web-deploy/.ssh/authorized_keys)\" = 'root 644' ] && grep -q '^restrict,command=\"/usr/local/sbin/rc-web-deploy --ssh\" ssh-ed25519 ' /var/lib/rc-web-deploy/.ssh/authorized_keys"
check 'base: rc-web-deploy, grupo www-data, 0750' test "$(stat -c '%U %G %a' $BASE)" = 'rc-web-deploy www-data 750'
check 'ningun servicio nuevo' bash -c "! systemctl list-unit-files | grep -qi 'rc-web\|flutter'"
check 'sin reglas de sudo' bash -c "sudo -l -U rc-web-deploy | grep -q 'not allowed'"
untouched() {
  [ "$(sshd -T | sha256sum)" = "$before_ssh" ] && [ "$(firewall)" = "$before_fw" ] &&
    [ "$(backend_state)" = "$before_backend" ]
}
check 'no toco el backend, coturn, SSH ni el cortafuegos' untouched

KEY=$(cat $W/ci)
KNOWN="127.0.0.1 $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
echo "$KNOWN" >$W/known
SSH=(ssh -F /dev/null -i "$W/ci" -o BatchMode=yes -o "UserKnownHostsFile=$W/known" -o IdentitiesOnly=yes)
ci_ssh() { "${SSH[@]}" rc-web-deploy@127.0.0.1 "$@"; }
upload() { ci_ssh "upload $1 $2" <"$3"; }
deploy() { # nombre [VAR=valor...]: el mismo script que ejecuta el workflow
  local name=$1; shift
  as_runner env VPS_HOST=127.0.0.1 VPS_SSH_KNOWN_HOSTS="$KNOWN" VPS_SSH_PRIVATE_KEY="$KEY" \
    GITHUB_STEP_SUMMARY=$W/out/summary "$@" \
    "$INFRA/ci/deploy-over-ssh.sh" "$W/$name/web.tar.gz" "$(sha "$name")" "$(digest "$name")"
}
expect() { # descripcion estado nombre [VAR=valor...]
  local name=$1 wanted=$2 status log; shift 2
  count=$((count + 1)); log=$W/out/deploy-$count.log
  deploy "$@" >"$log" 2>&1; status=$?
  if [ $status = "$wanted" ]; then echo "ok    $name (salida $status)"; else
    failures=$((failures + 1)); echo "FALLO $name: salida $status, se esperaba $wanted"; sed 's/^/        /' "$log"; fi
  last=$log
}
active() { basename "$(readlink $BASE/current 2>/dev/null)" 2>/dev/null; }
is_active() { [ "$(active)" = "$(sha "$1")" ]; }
public_commit() { curl -fsS "https://$SITE/release.txt" | sed -n 's/^commit //p'; }
serves() { [ "$(public_commit)" = "$(sha "$1")" ]; }
nothing_half_done() { [ -z "$(find $BASE/releases -mindepth 1 -maxdepth 1 -name '.incoming*')" ]; }
nginx_pid=$(systemctl show nginx -P MainPID)

section '5 y 6. Secretos que faltan y artefactos corruptos'
expect 'sin la clave no se conecta' 1 v1 VPS_SSH_PRIVATE_KEY=
check '  y dice cual falta' grep -q 'Falta configurar en GitHub: VPS_SSH_PRIVATE_KEY' $last
expect 'sin ninguno' 1 v1 VPS_SSH_PRIVATE_KEY= VPS_HOST= VPS_SSH_KNOWN_HOSTS=
cp $W/v1/web.tar.gz $W/corrupt.tar.gz && printf 'x' | dd of=$W/corrupt.tar.gz bs=1 seek=5000 conv=notrunc 2>/dev/null
says 'el CI no envia un artefacto distinto del comprobado' 'no es el que paso las comprobaciones' \
  as_runner env VPS_HOST=127.0.0.1 VPS_SSH_KNOWN_HOSTS="$KNOWN" VPS_SSH_PRIVATE_KEY="$KEY" \
  "$INFRA/ci/deploy-over-ssh.sh" $W/corrupt.tar.gz "$(sha v1)" "$(digest v1)"
says 'el servidor rechaza bytes cambiados' 'no es el que se construyo' upload "$(sha v1)" "$(digest v1)" $W/corrupt.tar.gz
head -c 100000 $W/v1/web.tar.gz >$W/truncated.tar.gz
says 'y una transferencia cortada' 'no es el que se construyo' upload "$(sha v1)" "$(digest v1)" $W/truncated.tar.gz
says 'y el artefacto de otro commit' 'no es del commit' upload "$(sha v1)" "$(digest v2)" $W/v2/web.tar.gz
head -c $((101 * 1024 * 1024)) /dev/urandom >$W/huge.bin
says 'y uno de mas de 100 MiB' 'pasa de 100 MiB' upload "$(sha v1)" "$(sha256sum $W/huge.bin | cut -d' ' -f1)" $W/huge.bin
rm -f $W/huge.bin
check 'no se instalo nada ni queda nada a medias' bash -c "[ -z \"\$(ls -A $BASE/releases)\" ]"

section '7 y 10. Artefactos que no se aceptan'
install -d -o runner $W/good && tar -xzf $W/v1/web.tar.gz -C $W/good
crafted() { # caso texto
  python3 -I "$INFRA/lab/craft.py" $W/good "$W/crafted-$1.tar.gz" "$1" &&
    says "$1" "$2" upload "$(sha v1)" "$(sha256sum "$W/crafted-$1.tar.gz" | cut -d' ' -f1)" "$W/crafted-$1.tar.gz"
}
crafted missing-index 'falta index.html'
crafted wrong-backend "no apunta a $BACKEND_URL"
crafted dev-url 'URL de desarrollo'
crafted source-map 'fichero no permitido'
crafted altered-file 'no coincide con .sha256sums'
crafted unlisted-file 'distintos de los de .sha256sums'
crafted traversal 'ruta no permitida'
crafted absolute 'ruta no permitida'
crafted symlink 'tipo de entrada no permitido'
crafted hardlink 'tipo de entrada no permitido'
crafted fifo 'tipo de entrada no permitido'
crafted device 'tipo de entrada no permitido'
crafted setuid 'setuid'
crafted hidden 'ruta no permitida'
crafted space 'ruta no permitida'
crafted duplicate 'entrada repetida'
crafted many-files 'demasiadas entradas'
crafted bomb 'descomprimido'
refuse 'nada fuera de releases/' bash -c 'ls /tmp/rc-web-lab-evil* 2>/dev/null | grep -q .'
check 'nada instalado ni a medias' bash -c "[ -z \"\$(ls -A $BASE/releases)\" ]"

section '11. Fallos de SSH'
expect 'clave del servidor distinta: no se conecta' 1 v1 VPS_SSH_KNOWN_HOSTS="127.0.0.1 $(cut -d' ' -f1,2 $W/other.pub)"
check '  por verificacion estricta' grep -q 'Host key verification failed' $last
expect 'clave no autorizada' 1 v1 VPS_SSH_PRIVATE_KEY="$(cat $W/other)"
expect 'la clave del backend no entra aqui' 1 v1 VPS_SSH_PRIVATE_KEY="$(cat $W/backend-ci)"
systemctl stop ssh.socket ssh.service 2>/dev/null
expect 'servidor que no responde' 1 v1
systemctl start ssh.socket

section '12. Primer despliegue que falla'
install -d $W/impostor && printf 'commit %040d\n' 0 >$W/impostor/release.txt && chmod -R a+rX $W/impostor
nginx_root $W/impostor
expect 'Nginx sirve otra cosa: no hay adonde volver' 12 v1
check '  y no queda nada publicado' test ! -e $BASE/current
check '  el motivo esta en la salida' grep -q 'Nginx NO sirve la release activa' $last
nginx_root $BASE/current

section '8. Primer despliegue'
expect 'v1, con la clave pegada desde Windows' 0 v1 VPS_SSH_PRIVATE_KEY="$(sed 's/$/\r/' $W/ci)"
check 'release activa' is_active v1
check 'Nginx la sirve' serves v1
check '  y lo comprobo el propio despliegue' grep -q "Nginx sirve $(sha v1)" $last
check 'el resumen lo dice' grep -q 'Release activa en el servidor' $W/out/summary
check 'www-data la lee' runuser -u www-data -- cat $BASE/current/index.html
status_ok() { ci_ssh status | grep -q 'Integridad: correcta'; }
check 'status por SSH: integridad correcta' status_ok

section 'Sitio publico (verify-public.sh contra el Nginx del laboratorio)'
check 'sirve el commit, con cabeceras, SPA y redireccion' \
  as_runner env GITHUB_STEP_SUMMARY=$W/out/summary "$INFRA/ci/verify-public.sh" "https://$SITE" "$(sha v1)"
# Sin los reintentos: el commit equivocado no va a aparecer.
sed 's/seq 12/seq 1/; s/sleep 5/sleep 0/' "$INFRA/ci/verify-public.sh" >$W/verify-quick.sh
refuse 'con otro commit falla' as_runner bash $W/verify-quick.sh "https://$SITE" "$(sha v2)"
unchecked() { local out; out=$(as_runner "$INFRA/ci/verify-public.sh" '' "$(sha v1)") && grep -q 'NO comprobado' <<<"$out"; }
check 'sin WEB_PUBLIC_URL: no comprobado, y lo dice' unchecked

section '18. Navegacion SPA'
code() { curl -s -o /dev/null -w '%{http_code}' "https://$SITE$1"; }
body_is_index() { curl -fsS "https://$SITE$1" | grep -qF 'flutter_bootstrap.js'; }
check '/ es la consola' body_is_index /
check 'una ruta de la aplicacion recargada es la consola' body_is_index /dispositivos/132-491-092
check 'con barra final tambien' body_is_index /historial/
check 'un .js que no existe: 404, no HTML' test "$(code /no-existe.js)" = 404
check 'un asset que no existe: 404' test "$(code /assets/no-existe.png)" = 404
check '.sha256sums no se publica' test "$(code /.sha256sums)" = 404
check '.artifact-sha256 tampoco' test "$(code /.artifact-sha256)" = 404
check 'release.txt si, como texto' bash -c "curl -fsSI https://$SITE/release.txt | grep -qi '^content-type: text/plain'"
check 'POST: 405' test "$(curl -s -o /dev/null -w '%{http_code}' -X POST https://$SITE/)" = 405

section '19. Cache del navegador'
headers() { curl -fsSI "https://$SITE$1" | tr -d '\r'; }
etag() { headers "$1" | sed -n 's/^[Ee][Tt]ag: //p'; }
# Con HTTP/2, curl da los nombres en minusculas.
has_header() { headers "$1" | grep -qix -- "$2"; }
for path in / /index.html /flutter_bootstrap.js /flutter.js /flutter_service_worker.js /main.dart.js \
  /version.json /manifest.json /release.txt /canvaskit/chromium/canvaskit.wasm /assets/FontManifest.json; do
  check "$path: Cache-Control no-cache" has_header "$path" 'Cache-Control: no-cache'
done
check 'wasm como application/wasm' has_header /canvaskit/canvaskit.wasm 'Content-Type: application/wasm'
check 'js como application/javascript' has_header /main.dart.js 'Content-Type: application/javascript'
check 'gzip para main.dart.js' bash -c "curl -fsS -H 'Accept-Encoding: gzip' -D - -o /dev/null https://$SITE/main.dart.js | grep -qi '^content-encoding: gzip'"
check 'revalidar sin cambios: 304' test "$(curl -s -o /dev/null -w '%{http_code}' -H "If-None-Match: $(etag /main.dart.js)" https://$SITE/main.dart.js)" = 304
for header in 'Strict-Transport-Security: max-age=31536000' 'X-Frame-Options: DENY' 'X-Content-Type-Options: nosniff' \
  'Referrer-Policy: no-referrer' 'Cross-Origin-Opener-Policy: same-origin'; do
  check "cabecera $header" has_header / "$header"
done
csp_report_only() { headers / | grep -qi '^Content-Security-Policy-Report-Only: '; }
check 'CSP en modo informe' csp_report_only
check 'las cabeceras tambien en un 404' bash -c "curl -s -D - -o /dev/null https://$SITE/no.js | grep -qi '^x-frame-options: DENY'"
etag_main_v1=$(etag /main.dart.js) etag_wasm_v1=$(etag /canvaskit/chromium/canvaskit.wasm) etag_index_v1=$(etag /index.html)

section '9 y 10. Segundo despliegue, atomico'
# Mientras se despliega: peticiones sin pausa. Cada respuesta tiene que ser 200 y de
# v1 o de v2; el enlace tiene que existir siempre.
( while [ ! -e $W/stop ]; do curl -s -w ' %{http_code}\n' "https://$SITE/release.txt" | grep -E '^commit | [0-9]{3}$' | tr -d '\n'; echo; done ) >$W/out/during.log &
watcher=$!
( while [ ! -e $W/stop ]; do readlink $BASE/current >/dev/null || echo SIN-ENLACE; done ) >$W/out/link.log &
linker=$!
sleep 1
expect 'de v1 a v2' 0 v2
sleep 1; touch $W/stop; wait $watcher $linker; rm -f $W/stop
check 'release activa' is_active v2
check 'Nginx la sirve' serves v2
requests=$(grep -c . $W/out/during.log)
check "durante el cambio, $requests peticiones: todas 200 y de v1 o v2" bash -c \
  "[ $requests -gt 20 ] && ! grep -vxE 'commit ($(sha v1)|$(sha v2)) 200' $W/out/during.log | grep -q ."
check '  y vieron las dos' bash -c "grep -q $(sha v1) $W/out/during.log && grep -q $(sha v2) $W/out/during.log"
refuse 'el enlace nunca falto' grep -q SIN-ENLACE $W/out/link.log
check 'main.dart.js cambio: ETag nuevo' test "$(etag /main.dart.js)" != "$etag_main_v1"
check 'index.html no cambio: el mismo ETag (304)' test "$(etag /index.html)" = "$etag_index_v1"
check 'canvaskit.wasm no cambio: el mismo ETag (304)' test "$(etag /canvaskit/chromium/canvaskit.wasm)" = "$etag_wasm_v1"
check 'con el ETag de v1, main.dart.js se descarga entero' test \
  "$(curl -s -o /dev/null -w '%{http_code}' -H "If-None-Match: $etag_main_v1" https://$SITE/main.dart.js)" = 200
expect 'repetir el mismo despliegue' 0 v2
check '  ya estaba instalada' grep -q 'ya estaba instalada' $last

section '12. Fallos al activar'
# Nginx fijo en la release v2 (en vez de `current`): tras cambiar, sigue sirviendo v2.
nginx_root "$BASE/releases/$(sha v2)"
expect 'Nginx no sirve la nueva: vuelve a la anterior' 10 v3
check 'v2 activa de nuevo' is_active v2
check 'el resumen lo cuenta como fallo' grep -q 'la version anterior esta activa de nuevo' $W/out/summary
nginx_root $W/impostor
expect 'tampoco sirve la anterior' 11 v3
check '  v2 sigue en current' is_active v2
nginx_root "$BASE/releases/$(sha v2)"
upload "$(sha v4)" "$(digest v4)" $W/v4/web.tar.gz >/dev/null
"${SSH[@]}" rc-web-deploy@127.0.0.1 "activate $(sha v4)" >$W/out/cut.log 2>&1 & cut=$!
sleep 2; kill -9 $cut; wait $cut 2>/dev/null
check 'se corto la conexion durante la activacion' is_active v4
for _ in $(seq 30); do is_active v2 && break; sleep 1; done
check 'el servidor termina solo y vuelve a v2' is_active v2
sleep 1
check '  y deja constancia' bash -c "tail -n 1 $BASE/shared/deployments.log | grep -q '$(sha v2) restaurada'"
nginx_root $BASE/current
chmod u+w "$BASE/releases/$(sha v4)/main.dart.js" && echo '// cambiado en el disco' >>"$BASE/releases/$(sha v4)/main.dart.js"
says 'una release instalada que cambio en el disco no se activa' 'no supera las comprobaciones' \
  ci_ssh "activate $(sha v4)"
check '  y no se cambio nada' is_active v2
chmod -R u+w "$BASE/releases/$(sha v4)" && rm -rf "$BASE/releases/$(sha v4)"

section '13. Despliegues simultaneos'
( sleep 4; cat $W/v3/web.tar.gz ) | ci_ssh "upload $(sha v3) $(digest v3)" >$W/out/slow.log 2>&1 & slow=$!
sleep 1
expect 'el segundo se rechaza' 1 v4
check '  y dice por que' grep -q 'hay otro despliegue en marcha' $last
check 'el primero termina bien' wait $slow
check 'nada a medias' nothing_half_done

section '11. Rollback'
expect 'v3' 0 v3
expect 'v4' 0 v4
says 'por SSH no hay rollback' 'uso por SSH' ci_ssh rollback
etag_main_v4=$(etag /main.dart.js) etag_wasm_v4=$(etag /canvaskit/chromium/canvaskit.wasm)
check 'como root: a la anterior' /usr/local/sbin/rc-web-deploy rollback
check '  v3 activa' is_active v3
check '  y Nginx la sirve' serves v3
# El navegador tambien vuelve: lo que cambio tiene otro ETag, lo demas sigue en 304.
check '  main.dart.js de v4 ya no vale: otro ETag' test "$(etag /main.dart.js)" != "$etag_main_v4"
check '  canvaskit.wasm conserva el suyo' test "$(etag /canvaskit/chromium/canvaskit.wasm)" = "$etag_wasm_v4"
check 'otra vez: un paso mas atras' /usr/local/sbin/rc-web-deploy rollback
check '  v2 activa' is_active v2
check 'a una concreta' /usr/local/sbin/rc-web-deploy rollback "$(sha v4)"
check '  v4 activa' is_active v4
upload "$(sha v5)" "$(digest v5)" $W/v5/web.tar.gz >/dev/null
says 'no a una que nunca funciono' 'nunca quedo comprobada' /usr/local/sbin/rc-web-deploy rollback "$(sha v5)"
says 'no a la activa' 'ya es la release activa' /usr/local/sbin/rc-web-deploy rollback "$(sha v4)"
says 'ni como otro usuario' 'uso como root' runuser -u www-data -- /usr/local/sbin/rc-web-deploy --admin rollback
check 'queda en el historial' grep -q "$(sha v4) rollback" $BASE/shared/deployments.log

section '14. Releases que se conservan'
for version in v5 v6 v7; do expect "despliegue de $version" 0 $version; done
check 'quedan 5' test "$(ls $BASE/releases | wc -l)" = 5
check 'las ultimas cinco que funcionaron' bash -c "for v in v3 v4 v5 v6 v7; do test -d $BASE/releases/\$(cat $W/\$v/sha) || exit 1; done"
refuse 'sin las mas antiguas' test -d "$BASE/releases/$(sha v1)"
# La activa no se borra aunque sea la mas antigua: se le pone la fecha mas vieja y hay
# cinco comprobadas mas recientes.
cp -a "$BASE/releases/$(sha v7)" "$BASE/releases/$(sha v8)" && touch "$BASE/shared/verified/$(sha v8)"
chown -h rc-web-deploy: "$BASE/shared/verified/$(sha v8)"
/usr/local/sbin/rc-web-deploy rollback "$(sha v3)" >/dev/null
touch -d @1 "$BASE/shared/verified/$(sha v3)"
check 'reactivar la mas antigua' ci_ssh "activate $(sha v3)"
check '  sigue instalada y activa' is_active v3
check '  y no se borro ninguna de las cinco recientes' test "$(ls $BASE/releases | wc -l)" = 6
chmod -R u+w "$BASE/releases/$(sha v8)" && rm -rf "$BASE/releases/$(sha v8)" "$BASE/shared/verified/$(sha v8)"
expect 'y el siguiente despliegue limpia' 0 v7
check '  quedan 5' test "$(ls $BASE/releases | wc -l)" = 5

section '15. Permisos'
check 'ficheros 0444, directorios 0555' bash -c "[ -z \"\$(find $BASE/releases/ -mindepth 1 \( -type f ! -perm 0444 \) -o \( -type d ! -perm 0555 \))\" ]"
check 'www-data lee la release activa' runuser -u www-data -- cat $BASE/current/main.dart.js
refuse 'www-data no escribe' runuser -u www-data -- touch $BASE/current/x
refuse 'www-data no lee el historial' runuser -u www-data -- cat $BASE/shared/deployments.log
for user in nobody rc-backend deploy runner; do
  refuse "$user no entra en $BASE" runuser -u "$user" -- ls $BASE/releases
done
refuse 'rc-web-deploy no cambia su clave' as_web sh -c 'echo x >>/var/lib/rc-web-deploy/.ssh/authorized_keys'
refuse 'ni el comando de despliegue' as_web sh -c 'echo x >>/usr/local/sbin/rc-web-deploy'

section '16. Aislamiento respecto del backend'
refuse 'rc-web-deploy no lee backend.env' as_web cat /etc/teamviewer-propio/backend.env
refuse 'ni entra en las releases del backend' as_web ls /opt/teamviewer-propio/backend
refuse 'ni escribe en ellas' as_web touch /opt/teamviewer-propio/backend/releases/x
refuse 'ni usa sudo' as_web sudo -n true
refuse 'ni reinicia el backend' as_web sudo -n /usr/bin/systemctl restart remote-control-backend.service
refuse '  ni sin sudo' as_web systemctl restart remote-control-backend.service
refuse 'ni usa Docker (coturn)' as_web docker ps
refuse 'ni lee la clave de coturn' as_web cat /etc/remote-control-coturn/tls/privkey.pem
refuse 'ni cambia Nginx' as_web touch /etc/nginx/sites-enabled/x
refuse 'el usuario del backend no entra en la consola' runuser -u deploy -- ls $BASE
check 'Nginx: el mismo proceso en todo el laboratorio' test "$(systemctl show nginx -P MainPID)" = "$nginx_pid"
check 'el backend, coturn y sus claves: sin cambios' test "$(backend_state)" = "$before_backend"
check 'SSH y cortafuegos: sin cambios' bash -c "[ '$(sshd -T | sha256sum)' = '$before_ssh' ] && [ '$(firewall)' = '$before_fw' ]"

section '17. Restricciones SSH'
says 'la clave no da una shell' 'uso por SSH' ci_ssh
says 'ni ejecuta otra cosa' 'uso por SSH' ci_ssh id
says 'ni encadena ordenes' 'uso por SSH' ci_ssh 'status; id'
says 'ni una segunda linea' 'uso por SSH' ci_ssh $'status\nid'
says 'ni sale de releases/' 'uso por SSH' ci_ssh 'activate ../../etc'
# Con `--`: sin el, es ssh el que toma --admin por una opcion suya.
says 'ni pide el modo de root' 'uso por SSH' ci_ssh -- '--admin rollback'
refuse 'ni copia ficheros (scp)' scp -F /dev/null -i $W/ci -o BatchMode=yes -o UserKnownHostsFile=$W/known \
  rc-web-deploy@127.0.0.1:/etc/passwd $W/stolen
refuse 'ni sftp' bash -c "echo 'get /etc/passwd $W/stolen2' | sftp -F /dev/null -i $W/ci -o BatchMode=yes -o UserKnownHostsFile=$W/known -b - rc-web-deploy@127.0.0.1"
"${SSH[@]}" -N -L 127.0.0.1:15443:127.0.0.1:443 rc-web-deploy@127.0.0.1 >$W/out/tunnel.log 2>&1 & tunnel=$!
sleep 2
check '(control: Nginx contesta directamente)' curl -fsS --resolve "$SITE:443:127.0.0.1" -o /dev/null "https://$SITE/"
refuse 'ni abre tuneles' curl -fsS -m 5 --resolve "$SITE:15443:127.0.0.1" -o /dev/null "https://$SITE:15443/"
kill $tunnel 2>/dev/null
refuse 'root no acepta esta clave' ssh -F /dev/null -i $W/ci -o BatchMode=yes -o UserKnownHostsFile=$W/known root@127.0.0.1 true
check 'status si' ci_ssh status

section '20. Credenciales'
journalctl --no-pager -t rc-web-deploy >$W/out/journal.log 2>&1
check '(control: el journal tiene los despliegues)' grep -q activa $W/out/journal.log
canaries_in() { grep -rlaF -e CANARIO "$@" 2>/dev/null | grep -q .; }
refuse 'ningun secreto falso en salidas, resumen, journal ni historial' canaries_in $W/out $BASE/shared
for name in v1 v2 v3 v4 v5 v6 v7; do
  refuse "ni dentro del artefacto $name" bash -c "tar -xzOf $W/$name/web.tar.gz | grep -qaF CANARIO"
done
refuse 'ni en lo publicado' canaries_in /opt/teamviewer-propio/web/releases
refuse 'ni la clave privada' grep -rlF "$(sed -n 2p $W/ci)" $W/out $BASE /var/log/nginx

section 'Historial del servidor'
cat $BASE/shared/deployments.log
/usr/local/sbin/rc-web-deploy status
printf '\n%s comprobaciones, %s fallos\n' $count $failures
[ $failures = 0 ]
