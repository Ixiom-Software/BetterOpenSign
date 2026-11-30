#!/usr/bin/env bash
# Checks an installed self-hosted Better DocSign (README.md, "Releasing"):
#
#   deploy/selfhost/smoke-test.sh <install dir> [--insecure]
#
# Run it on a VM where the release's install.sh just ran (amd64 and arm64).
# --insecure: TLS from Caddy's own CA, as for --host localhost.
# What it can't do is sign in with BetterID and sign a document in the
# browser; the release checklist does those by hand.
set -euo pipefail

DIR=${1:?usage: smoke-test.sh <install dir> [--insecure]}
K=''
[ "${2:-}" = --insecure ] && K=1
CURL=(curl -fsS --max-time 20 ${K:+-k})
cd "$DIR"
env_of() { sed -n "s/^$1=//p" .env | tail -1; }
HOST=$(env_of DOCSIGN_HOST)
APP_ID=$(env_of APP_ID)
MASTER_KEY=$(env_of MASTER_KEY)
BASE=https://$HOST

pass=0 fail=0
check() { # <name> <command...>
  local name=$1
  shift
  if out=$("$@" 2>&1); then
    pass=$((pass + 1)); echo "  ok    $name"
  else
    fail=$((fail + 1)); echo "  FAIL  $name"; printf '%s\n' "$out" | tail -5 | sed 's/^/        /'
  fi
}

healthy() {
  local id state
  for svc in $(docker compose config --services); do
    id=$(docker compose ps -q "$svc")
    [ -n "$id" ] || continue   # a profile that's off
    state=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "$id")
    case $state in "running healthy" | "running ") ;; *) echo "$svc: $state"; return 1 ;; esac
  done
}
page() { "${CURL[@]}" "$BASE/$1" | grep -q '<div id="root"'; }
envjs() { "${CURL[@]}" "$BASE/env.js" | grep -q "REACT_APP_APPID: \"$APP_ID\""; }
health() { "${CURL[@]}" "$BASE/api/app/health" | grep -q '"ok"'; }
desktop_api() { "${CURL[@]}" "$BASE/api/v1/relay-key" >/dev/null; }
# The certificates page calls <SERVER_URL without /app>/api/v1, so /api/api/v1:
# the server must answer (JSON), not the web app.
certs_api() {
  local zeros
  zeros=$(printf '0%.0s' {1..64})
  curl -sS --max-time 20 ${K:+-k} -o /dev/null -w '%{content_type}' "$BASE/api/api/v1/certs/$zeros" | grep -q json
}
migrations() {
  "${CURL[@]}" -H "X-Parse-Application-Id: $APP_ID" -H "X-Parse-Master-Key: $MASTER_KEY" \
    "$BASE/api/app/schemas/bs_LicenseTeam" | grep -q '"className":"bs_LicenseTeam"'
}
no_mongo_port() { ! docker compose port mongo 27017 >/dev/null 2>&1; }
no_server_port() { ! docker compose port server 8080 >/dev/null 2>&1; }
addadmin_closed() {
  # Only once there's an admin: then addadmin must refuse.
  local n
  n=$("${CURL[@]}" -H "X-Parse-Application-Id: $APP_ID" -H "X-Parse-Master-Key: $MASTER_KEY" \
    "$BASE/api/app/classes/contracts_Users?where=%7B%22UserRole%22%3A%22contracts_Admin%22%7D&count=1&limit=0" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["count"])')
  [ "$n" = 0 ] && { echo "no admin yet: skipped"; return 0; }
  # Not -f: the 400 is the answer we want
  curl -sS --max-time 20 ${K:+-k} -o /dev/null -w '%{http_code}' -X POST -H "X-Parse-Application-Id: $APP_ID" \
    -H 'Content-Type: application/json' -d '{"userDetails":{"email":"smoke@example.invalid","password":"x","name":"x","company":"x","role":"contracts_Admin"}}' \
    "$BASE/api/app/functions/addadmin" | grep -q 400
}
libreoffice() {
  docker compose exec -T server sh -c \
    'cd /tmp && printf "smoke test" > smoke.txt && soffice --headless --convert-to pdf smoke.txt >/dev/null 2>&1 && head -c 5 smoke.pdf | grep -q %PDF'
}
seal() {
  # Seals a one-page PDF the way completed documents are (utils/seal.js),
  # with whichever SEAL_BACKEND .env sets.
  docker compose exec -T server node --input-type=module -e "
    import { PDFDocument } from 'pdf-lib';
    import { sealPdf } from './utils/seal.js';
    const doc = await PDFDocument.create(); doc.addPage();
    const { pdf } = await sealPdf({ pdfBytes: Buffer.from(await doc.save()), reason: 'smoke test', filename: 'smoke.pdf' });
    if (!Buffer.from(pdf).includes('/ByteRange')) throw new Error('no signature in the sealed PDF');
    process.exit(0);"
}

echo "Better DocSign at $BASE ($(cat VERSION 2>/dev/null || echo '?'))"
check "every container healthy" healthy
check "home page" page ""
check "a deep link (SPA fallback)" page "auth/bettersign/callback"
check "env.js has this site's APP_ID" envjs
check "API health (/api/app/health)" health
check "desktop API routing (/api/v1)" desktop_api
check "published certificates routing" certs_api
check "migrations ran (bs_LicenseTeam)" migrations
check "MongoDB not published" no_mongo_port
check "server only behind Caddy" no_server_port
check "addadmin refused once there's an admin" addadmin_closed
check "LibreOffice converts" libreoffice
check "sealing" seal
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
