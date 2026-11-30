#!/usr/bin/env bash
# Upgrades Better DocSign to another release (README.md, "Upgrades"):
# downloads its bundle and checks the checksum (and the image signatures, if
# cosign is installed), backs up, replaces the bundle's files (never .env),
# pulls and restarts. Migrations run when the server starts.
#
#   ./upgrade.sh <version>                 e.g. ./upgrade.sh 1.4.0
#   ./upgrade.sh <bundle.tar.gz>           a bundle you downloaded
#   ./upgrade.sh ... --no-backup
#
# To roll back: ./restore.sh with the backup this made (it brings back the
# old compose.yml, so the old images).
set -euo pipefail

REPO=https://github.com/Ixiom-Software/BetterOpenSign/releases/download
ARG='' BACKUP=1
while [ $# -gt 0 ]; do
  case $1 in
    --no-backup) BACKUP=; shift ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Unknown option $1" >&2; exit 2 ;;
    *) ARG=$1; shift ;;
  esac
done

if [ -f "$ARG" ]; then
  case $ARG in /*) ;; *) ARG=$PWD/$ARG ;; esac
fi
cd "$(dirname "$0")"

die() { echo "upgrade.sh: $*" >&2; exit 1; }
[ -n "$ARG" ] || die "usage: ./upgrade.sh <version | bundle.tar.gz> [--no-backup]"
[ -f .env ] || die "no .env here: run from the install directory"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if [ -f "$ARG" ]; then
  BUNDLE=$ARG
  if [ -f "$ARG.sha256" ]; then
    (cd "$(dirname "$ARG")" && sha256sum -c "$(basename "$ARG").sha256") \
      || die "checksum mismatch: don't use this bundle"
  else
    echo "upgrade.sh: no $ARG.sha256 next to it; check the bundle's checksum yourself." >&2
  fi
else
  VERSION=${ARG#v}
  NAME=better-docsign-selfhost-$VERSION.tar.gz
  echo "Downloading $NAME"
  curl -fsSL -o "$WORK/$NAME" "$REPO/v$VERSION/$NAME" || die "no release $VERSION"
  curl -fsSL -o "$WORK/$NAME.sha256" "$REPO/v$VERSION/$NAME.sha256" || die "release $VERSION has no checksum"
  (cd "$WORK" && sha256sum -c "$NAME.sha256") || die "checksum mismatch: don't use this download"
  BUNDLE=$WORK/$NAME
fi

mkdir "$WORK/new"
tar -xzf "$BUNDLE" -C "$WORK/new" --strip-components=1
[ -f "$WORK/new/compose.yml" ] && [ -f "$WORK/new/VERSION" ] || die "$BUNDLE isn't a Better DocSign bundle"
NEW=$(cat "$WORK/new/VERSION")
echo "Upgrading from $(cat VERSION 2>/dev/null || echo unknown) to $NEW"

if command -v cosign >/dev/null; then
  echo "Checking image signatures"
  # The release's own images. mongo and caddy are Docker Official Images;
  # bs-service-identity is built by BetterSignApps.
  grep -oE 'ghcr\.io/ixiom-software/better-docsign-[^[:space:]"]+' "$WORK/new/compose.yml" | sort -u | while read -r img; do
    cosign verify "$img" \
      --certificate-identity-regexp '^https://github\.com/Ixiom-Software/BetterOpenSign/\.github/workflows/selfhost-release\.yml@refs/tags/v' \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null \
      || die "$img has no valid signature from our release workflow"
    echo "  ok  $img"
  done
else
  echo "cosign isn't installed: image signatures not checked (README.md, \"Check the bundle\")."
fi

if [ -n "$BACKUP" ]; then
  echo "Backing up first"
  ./backup.sh
fi

# Each file replaced by a rename, never rewritten in place: bash is still
# reading this script.
for f in compose.yml Caddyfile .env.example install.sh upgrade.sh backup.sh restore.sh README.md VERSION license-issuer.env; do
  if [ -f "$WORK/new/$f" ]; then
    cp -p "$WORK/new/$f" "$f.new" && mv -f "$f.new" "$f"
  fi
done

# Settings the new release knows about that .env doesn't have yet
missing=$(comm -23 <(sed -n 's/^\([A-Z_][A-Z0-9_]*\)=.*/\1/p' .env.example | sort -u) \
                   <(sed -n 's/^\([A-Z_][A-Z0-9_]*\)=.*/\1/p' .env | sort -u))
if [ -n "$missing" ]; then
  echo "New settings in .env.example (optional unless the release notes say otherwise):"
  printf '  %s\n' $missing
fi

echo "Pulling"
docker compose pull --quiet
echo "Restarting"
docker compose up -d --wait --wait-timeout 600 --remove-orphans
docker compose ps
echo "Now on $NEW."
