#!/usr/bin/env bash
# Builds and pushes the server's base image (node + LibreOffice), the "base"
# stage of apps/OpenSignServer/Dockerhubfile, for linux/amd64 and linux/arm64.
# The release workflow can't: the org's runners have no Docker. Run it by hand
# on a machine with Docker and buildx (Docker Desktop has both, and emulates
# the other architecture), when Debian or LibreOffice need updates, then
# commit the SERVER_BASE line it prints to deploy/selfhost/images.lock.
#
#   gh auth token | docker login ghcr.io -u <github user> --password-stdin
#   deploy/selfhost/build-base.sh            # tag: today's date, YYYYMMDD
#   deploy/selfhost/build-base.sh 20261201.1 # or your own
#
# Needs write:packages on the org's packages (gh auth refresh -s write:packages).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
IMAGE=${IMAGE:-ghcr.io/ixiom-software/better-docsign-server-base}
TAG=${1:-$(date -u +%Y%m%d)}
PLATFORMS=${PLATFORMS:-linux/amd64,linux/arm64}

if docker buildx imagetools inspect "$IMAGE:$TAG" >/dev/null 2>&1; then
  echo "$IMAGE:$TAG already exists; tags are never moved. Pick another tag." >&2
  exit 1
fi

docker buildx build "$ROOT" \
  -f "$ROOT/apps/OpenSignServer/Dockerhubfile" \
  --target base \
  --platform "$PLATFORMS" \
  --pull \
  --label org.opencontainers.image.source=https://github.com/Ixiom-Software/BetterOpenSign \
  --label org.opencontainers.image.description="Better DocSign server base: node and LibreOffice" \
  --label org.opencontainers.image.version="$TAG" \
  --provenance=false \
  -t "$IMAGE:$TAG" \
  --push

DIGEST=$(docker buildx imagetools inspect "$IMAGE:$TAG" --format '{{json .Manifest.Digest}}' | tr -d '"')
echo
echo "Put this in deploy/selfhost/images.lock:"
echo "SERVER_BASE=$IMAGE:$TAG@$DIGEST"
