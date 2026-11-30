#!/usr/bin/env bash
# Backs up Better DocSign (README.md, "Backups") into one encrypted file:
#   the database (mongodump), the files volume (uploaded and signed
#   documents), the service identity's volume (if it runs), .env and
#   compose.yml (so restore.sh brings back this version's images too).
#
#   ./backup.sh [--to DIR] [--keep N]
#
# DIR defaults to ./backups, N (how many to keep there) to 14. Encrypted with
# gpg (AES-256) and the passphrase in ./backup.key, made on the first run:
# keep a copy of it away from this server, or the backups can't be read.
# Nightly: 15 3 * * * cd /opt/better-docsign && ./backup.sh >> backups/backup.log 2>&1
set -euo pipefail

DEST=$(dirname "$0")/backups KEEP=14
while [ $# -gt 0 ]; do
  case $1 in
    --to) DEST=${2:?}; shift 2 ;;
    --keep) KEEP=${2:?}; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option $1" >&2; exit 2 ;;
  esac
done

abs() { case $1 in /*) printf '%s\n' "$1" ;; *) printf '%s\n' "$PWD/$1" ;; esac; }
DEST=$(abs "$DEST")
KEY=$(abs "${BACKUP_KEY_FILE:-$(dirname "$0")/backup.key}")
cd "$(dirname "$0")"

die() { echo "backup.sh: $*" >&2; exit 1; }
[ -f .env ] || die "no .env here: run from the install directory"
command -v gpg >/dev/null || die "gpg is missing (apt install gnupg)"

umask 077
if [ ! -s "$KEY" ]; then
  openssl rand -base64 32 > "$KEY"
  echo "backup.sh: made $KEY. Copy it somewhere safe, away from this server: without it the backups can't be read." >&2
fi

mkdir -p "$DEST"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/b"

running() { [ -n "$(docker compose ps -q --status running "$1" 2>/dev/null)" ]; }
running mongo || die "mongo isn't running (docker compose up -d)"

echo "$(date -u +%FT%TZ) database"
docker compose exec -T mongo sh -c \
  'mongodump --quiet --archive --gzip --username docsign --password "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin' \
  > "$WORK/b/mongo.archive.gz"

echo "$(date -u +%FT%TZ) files"
docker compose run --rm --no-deps -T --entrypoint tar server -C /usr/src/app/files -czf - . \
  > "$WORK/b/files.tar.gz"

if running service-identity; then
  # serve holds a lock on its data dir: copy it stopped (a few seconds).
  echo "$(date -u +%FT%TZ) service identity"
  docker compose stop service-identity >/dev/null
  docker compose run --rm --no-deps -T --entrypoint tar service-identity -C /data -czf - . \
    > "$WORK/b/service-identity.tar.gz" || { docker compose start service-identity; die "service identity backup failed"; }
  docker compose start service-identity >/dev/null
fi

cp .env "$WORK/b/env"
cp compose.yml "$WORK/b/compose.yml"
[ -f VERSION ] && cp VERSION "$WORK/b/VERSION"

OUT="$DEST/better-docsign-$STAMP.tar.gpg"
tar -C "$WORK/b" -cf - . \
  | gpg --batch --yes --quiet --pinentry-mode loopback --passphrase-file "$KEY" \
      --symmetric --cipher-algo AES256 -o "$OUT.partial"
mv "$OUT.partial" "$OUT"
echo "$(date -u +%FT%TZ) wrote $OUT ($(du -h "$OUT" | cut -f1))"

# Keep the newest KEEP
ls -1t "$DEST"/better-docsign-*.tar.gpg 2>/dev/null | tail -n +"$((KEEP + 1))" | while read -r old; do
  rm -f -- "$old" && echo "removed $old"
done
