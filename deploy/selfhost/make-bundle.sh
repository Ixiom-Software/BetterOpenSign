#!/usr/bin/env bash
# Packs the self-hosted bundle for one release: bundle/ with the images in
# compose.yml filled in by tag and digest, docs/SelfHosting.md as README.md.
#
#   deploy/selfhost/make-bundle.sh <version>
#
# Reads $OUT/images.env (build-images.sh) and, from the environment:
#   MONGO_IMAGE, CADDY_IMAGE               required, <image>:<tag>@<digest>
#   SERVICE_IDENTITY_IMAGE                 optional, the same; unset: the bundle
#                                          has no service-identity container
#   LICENSE_ISSUER_VLAD, LICENSE_ISSUER_KEY optional, into license-issuer.env
# Writes $OUT/better-docsign-selfhost-<version>.tar.gz and its .sha256.
set -euo pipefail

VERSION=${1:?usage: make-bundle.sh <version>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SELFHOST="$ROOT/deploy/selfhost"
OUT=${OUT:-$SELFHOST/out}

set -a
# shellcheck source=/dev/null
source "$OUT/images.env"
set +a
export MONGO_IMAGE CADDY_IMAGE SERVICE_IDENTITY_IMAGE="${SERVICE_IDENTITY_IMAGE:-}"
pinned='^[^[:space:]@]+:[^[:space:]@/]+@sha256:[0-9a-f]{64}$'
for var in WEB_IMAGE SERVER_IMAGE MONGO_IMAGE CADDY_IMAGE; do
  [[ ${!var:-} =~ $pinned ]] || { echo "$var must be <image>:<tag>@sha256:<digest>, not '${!var:-}'" >&2; exit 1; }
done
if [ -n "${SERVICE_IDENTITY_IMAGE:-}" ] && ! [[ $SERVICE_IDENTITY_IMAGE =~ $pinned ]]; then
  echo "SERVICE_IDENTITY_IMAGE must be <image>:<tag>@sha256:<digest>" >&2
  exit 1
fi

NAME=better-docsign-selfhost-$VERSION
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DIR="$STAGE/better-docsign-$VERSION"
mkdir -p "$DIR"

cp "$SELFHOST/bundle/Caddyfile" "$SELFHOST/bundle/.env.example" "$DIR/"
for f in install.sh upgrade.sh backup.sh restore.sh; do
  install -m 755 "$SELFHOST/bundle/$f" "$DIR/$f"
done
cp "$ROOT/docs/SelfHosting.md" "$DIR/README.md"
echo "$VERSION" > "$DIR/VERSION"

python3 - "$SELFHOST/bundle/compose.yml" "$DIR/compose.yml" <<'EOF'
import os, re, sys
src, dst = sys.argv[1:]
text = open(src).read()
si = os.environ.get("SERVICE_IDENTITY_IMAGE", "")
block = re.compile(r"^# BEGIN service-identity\n.*?^# END service-identity\n", re.S | re.M)
if si:
    text = text.replace("# BEGIN service-identity\n", "").replace("# END service-identity\n", "")
else:
    text = block.sub("", text)
for key, value in {
    "__WEB_IMAGE__": os.environ["WEB_IMAGE"],
    "__SERVER_IMAGE__": os.environ["SERVER_IMAGE"],
    "__MONGO_IMAGE__": os.environ["MONGO_IMAGE"],
    "__CADDY_IMAGE__": os.environ["CADDY_IMAGE"],
    "__SERVICE_IDENTITY_IMAGE__": si,
}.items():
    text = text.replace(key, value)
left = re.findall(r"__[A-Z_]+__", text)
if left:
    sys.exit(f"compose.yml still has {left}")
open(dst, "w").write(text)
EOF

if [ -n "${LICENSE_ISSUER_VLAD:-}" ] || [ -n "${LICENSE_ISSUER_KEY:-}" ]; then
  printf 'LICENSE_ISSUER_VLAD=%s\nLICENSE_ISSUER_KEY=%s\n' "${LICENSE_ISSUER_VLAD:-}" "${LICENSE_ISSUER_KEY:-}" \
    > "$DIR/license-issuer.env"
fi

mkdir -p "$OUT"
# Reproducible: fixed order, owner and times (mklayer.py, the same on any OS).
python3 "$SELFHOST/mklayer.py" "$STAGE" "$STAGE.tar"
gzip -n -9 < "$STAGE.tar" > "$OUT/$NAME.tar.gz"
rm -f "$STAGE.tar"
(cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")
cat "$OUT/$NAME.tar.gz.sha256"
