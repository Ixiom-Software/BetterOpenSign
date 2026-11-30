#!/usr/bin/env bash
# Installs Better DocSign from this bundle (README.md, "Install").
#
#   ./install.sh --host sign.acme.example --email admin@acme.example \
#                [--client-id <your bs-id client id>] [--no-start]
#
# Checks Docker, writes .env (mode 600) with new secrets and a self-signed
# sealing certificate, pulls the images, starts them, waits until they're
# healthy and prints what's next. Refuses to touch an existing .env.
set -euo pipefail
cd "$(dirname "$0")"

HOST='' EMAIL='' CLIENT_ID='' START=1
while [ $# -gt 0 ]; do
  case $1 in
    --host) HOST=${2:-}; shift 2 ;;
    --email) EMAIL=${2:-}; shift 2 ;;
    --client-id) CLIENT_ID=${2:-}; shift 2 ;;
    --no-start) START=; shift ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done

die() { echo "install.sh: $*" >&2; exit 1; }
ok() { echo "  ok  $*"; }

echo "Checking prerequisites"
command -v docker >/dev/null || die "Docker isn't installed: https://docs.docker.com/engine/install/"
docker info >/dev/null 2>&1 || die "can't reach the Docker daemon (are you in the docker group, or root?)"
engine=$(docker version --format '{{.Server.Version}}')
[ "${engine%%.*}" -ge 24 ] 2>/dev/null || die "Docker Engine $engine is too old: 24 or later"
ok "Docker Engine $engine"
docker compose version >/dev/null 2>&1 || die "the Docker Compose plugin is missing (package docker-compose-plugin)"
ok "$(docker compose version)"
command -v openssl >/dev/null || die "openssl is missing"
ok "openssl"
[ -f compose.yml ] && [ -f .env.example ] && [ -f Caddyfile ] || die "run this from the unpacked bundle"
[ ! -e .env ] || die ".env already exists. To start again, move it away (it holds this site's secrets: without them the data can't be read)."

prompt() { # <var> <question>
  local v
  [ -t 0 ] || die "missing --$3"
  read -r -p "$2: " v
  printf -v "$1" '%s' "$v"
}
[ -n "$HOST" ] || prompt HOST "Hostname people will open (e.g. sign.acme.example)" host
[ -n "$EMAIL" ] || prompt EMAIL "Email for Let's Encrypt notices" email
HOST=${HOST#https://}; HOST=${HOST%%/*}
[[ $HOST =~ ^[A-Za-z0-9.-]+$ ]] || die "not a hostname: $HOST"
[[ $EMAIL =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]] || die "not an email address: $EMAIL"

# DNS: a warning only (it may be behind NAT, or not switched over yet).
if [ "$HOST" != localhost ]; then
  resolved=$(getent ahosts "$HOST" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ' || true)
  if [ -z "$resolved" ]; then
    echo "  !!  $HOST doesn't resolve yet. Let's Encrypt needs it to point here, with ports 80 and 443 open."
  else
    ok "$HOST resolves to $resolved"
  fi
fi

echo "Writing .env"
hex() { openssl rand -hex "$1"; }
umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# A self-signed sealing certificate, so documents can be completed from the
# start (README.md, "Sealing").
PASS=$(hex 16)
openssl req -x509 -newkey rsa:3072 -sha256 -days 1095 -nodes \
  -subj "/CN=$HOST Better DocSign/O=$HOST" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1 \
  || die "openssl couldn't make the sealing certificate"
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -passout "pass:$PASS" -out "$WORK/seal.p12" >/dev/null 2>&1 \
  || die "openssl couldn't make the PKCS#12"
PFX=$(openssl base64 -A -in "$WORK/seal.p12")

# The values install.sh sets; every other line of .env.example is kept as is.
{
  echo "DOCSIGN_HOST=$HOST"
  echo "ACME_EMAIL=$EMAIL"
  echo "APP_ID=$(hex 6)"
  echo "MASTER_KEY=$(hex 24)"
  echo "MONGO_PASSWORD=$(hex 24)"
  echo "BS_LOGIN_SECRET=$(hex 32)"
  echo "BS_SERVICE_IDENTITY_TOKEN=$(hex 32)"
  echo "BS_ID_CLIENT_ID=$CLIENT_ID"
  echo "PFX_BASE64=$PFX"
  echo "PASS_PHRASE=$PASS"
  # BetterID's license issuer, if the release ships it
  if [ -f license-issuer.env ]; then
    grep -E '^LICENSE_ISSUER_(VLAD|KEY)=' license-issuer.env || true
  fi
} > "$WORK/set"

awk -F= 'NR == FNR { if (index($0, "=")) set[$1] = substr($0, index($0, "=") + 1); next }
         !/^#/ && index($0, "=") && ($1 in set) { print $1 "=" set[$1]; next }
         { print }' "$WORK/set" .env.example > "$WORK/env"
install -m 600 "$WORK/env" .env
ok ".env (mode 600). It holds the master key and database password: back it up somewhere safe."

if [ -z "$START" ]; then
  echo "Not started (--no-start). Next: docker compose pull && docker compose up -d --wait"
  exit 0
fi

echo "Pulling images"
docker compose pull --quiet || die "couldn't pull the images. Once fixed: docker compose pull && docker compose up -d --wait"
echo "Starting (the first start runs database migrations: a minute or two)"
if ! docker compose up -d --wait --wait-timeout 600; then
  docker compose ps
  die "not healthy yet. See: docker compose logs server"
fi
docker compose ps

cat <<EOF

Better DocSign is running at https://$HOST

Next (README.md has each step):
  1. Email: fill in the SMTP_* settings in .env, then: docker compose up -d
  2. Sign in with BetterID: send us your hostname and this redirect URI,
       https://$HOST/auth/bettersign/callback
     and put the client id we send back in .env as BS_ID_CLIENT_ID.
  3. Create the admin account: open https://$HOST/addadmin
  4. Sealing: optionally set up your own service identity ("Sealing").
  5. Backups: add ./backup.sh to cron ("Backups").
EOF
