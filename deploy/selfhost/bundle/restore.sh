#!/usr/bin/env bash
# Restores a backup made by backup.sh (README.md, "Restoring"), here or on a
# new server: the database, the files, the service identity, .env and
# compose.yml. compose.yml comes back too, so the images are the backup's
# version again; that's also how to roll back an upgrade.
#
#   ./restore.sh <backup.tar.gpg> [--key FILE] [--yes]
#
# FILE is the backup's passphrase file (default ./backup.key). Everything
# now on this server's Better DocSign volumes is replaced.
set -euo pipefail

FILE='' KEY=${BACKUP_KEY_FILE:-$(dirname "$0")/backup.key} YES=''
while [ $# -gt 0 ]; do
  case $1 in
    --key) KEY=${2:?}; shift 2 ;;
    --yes) YES=1; shift ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Unknown option $1" >&2; exit 2 ;;
    *) FILE=$1; shift ;;
  esac
done

abs() { case $1 in /*) printf '%s\n' "$1" ;; *) printf '%s\n' "$PWD/$1" ;; esac; }
[ -z "$FILE" ] || FILE=$(abs "$FILE")
KEY=$(abs "$KEY")
cd "$(dirname "$0")"

die() { echo "restore.sh: $*" >&2; exit 1; }
[ -n "$FILE" ] || die "usage: ./restore.sh <backup.tar.gpg> [--key FILE] [--yes]"
[ -f "$FILE" ] || die "no such file: $FILE"
[ -s "$KEY" ] || die "no passphrase file $KEY (--key)"
command -v gpg >/dev/null || die "gpg is missing (apt install gnupg)"

umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
gpg --batch --quiet --pinentry-mode loopback --passphrase-file "$KEY" -d "$FILE" | tar -C "$WORK" -xf - \
  || die "couldn't decrypt $FILE (wrong passphrase file?)"
[ -f "$WORK/env" ] && [ -f "$WORK/mongo.archive.gz" ] && [ -f "$WORK/files.tar.gz" ] \
  || die "$FILE isn't a Better DocSign backup"

echo "Backup of version $(cat "$WORK/VERSION" 2>/dev/null || echo unknown), host $(sed -n 's/^DOCSIGN_HOST=//p' "$WORK/env")"
if [ -z "$YES" ]; then
  [ -t 0 ] || die "add --yes to restore without asking"
  read -r -p "Replace this server's Better DocSign data with it? [y/N] " a
  [ "$a" = y ] || [ "$a" = Y ] || die "stopped"
fi

# This server's own .env and compose.yml, in case
[ -f .env ] && cp .env ".env.before-restore.$(date -u +%Y%m%dT%H%M%SZ)"
[ -f compose.yml ] && cp compose.yml "compose.yml.before-restore.$(date -u +%Y%m%dT%H%M%SZ)"
install -m 600 "$WORK/env" .env
cp "$WORK/compose.yml" compose.yml
[ -f "$WORK/VERSION" ] && cp "$WORK/VERSION" VERSION

echo "Stopping"
docker compose down
docker compose pull --quiet

echo "Database"
# A fresh mongo volume takes the restored .env's password; an existing one
# keeps its own, which must be the same.
docker compose up -d --wait mongo
docker compose exec -T mongo sh -c \
  'mongorestore --quiet --drop --archive --gzip --username docsign --password "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin' \
  < "$WORK/mongo.archive.gz"

echo "Files"
docker compose run --rm --no-deps -T --entrypoint sh server -c \
  'find /usr/src/app/files -mindepth 1 -delete && tar -C /usr/src/app/files -xzf -' \
  < "$WORK/files.tar.gz"

if [ -f "$WORK/service-identity.tar.gz" ]; then
  echo "Service identity"
  docker compose run --rm --no-deps -T --entrypoint sh service-identity -c \
    'find /data -mindepth 1 -delete && tar -C /data -xzf -' \
    < "$WORK/service-identity.tar.gz"
fi

echo "Starting"
docker compose up -d --wait --wait-timeout 600
docker compose ps
echo "Restored. If this is a new server, point $(sed -n 's/^DOCSIGN_HOST=//p' .env)'s DNS at it."
