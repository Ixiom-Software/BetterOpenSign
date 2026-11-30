#!/usr/bin/env bash
# Builds better-docsign-web and better-docsign-server for linux/amd64 and
# linux/arm64 and pushes them, without Docker: the org's runners have none
# (WSL, no sudo). npm and vite run here, crane puts the result on the bases in
# images.lock. The images match apps/OpenSign/Dockerhubfile and
# apps/OpenSignServer/Dockerhubfile; keep them in step.
#
#   deploy/selfhost/build-images.sh <version>
#
# Builds what's committed at SRC_REF (default HEAD), not the working tree.
# Writes $OUT (default deploy/selfhost/out):
#   images.env     WEB_IMAGE= / SERVER_IMAGE=, each <repo>:<version>@<index digest>
#   platforms.txt  <image> <platform> <repo>@<platform digest>, one a line
#
# Settings (environment): REGISTRY (default ghcr.io/ixiom-software), CRANE
# (default crane), CRANE_INSECURE=1 for a plain-HTTP test registry,
# PLATFORMS (default "linux/amd64 linux/arm64"), SOURCE_DATE_EPOCH (default
# the commit's time). Registry login is crane's (crane auth login).
set -euo pipefail

VERSION=${1:?usage: build-images.sh <version>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SELFHOST="$ROOT/deploy/selfhost"
REGISTRY=${REGISTRY:-ghcr.io/ixiom-software}
SRC_REF=${SRC_REF:-HEAD}
PLATFORMS=${PLATFORMS:-linux/amd64 linux/arm64}
OUT=${OUT:-$SELFHOST/out}
CRANE_BIN=${CRANE:-crane}
crane() { "$CRANE_BIN" ${CRANE_INSECURE:+--insecure} "$@"; }

WEB_REPO="$REGISTRY/better-docsign-web"
SERVER_REPO="$REGISTRY/better-docsign-server"

# shellcheck source=images.lock
source "$SELFHOST/images.lock"
WEB_BASE=${WEB_BASE_OVERRIDE:-$WEB_BASE}
SERVER_BASE=${SERVER_BASE_OVERRIDE:-$SERVER_BASE}
[ -n "$WEB_BASE" ] || { echo "images.lock has no WEB_BASE" >&2; exit 1; }
[ -n "$SERVER_BASE" ] || { echo "images.lock has no SERVER_BASE: run build-base.sh first" >&2; exit 1; }

REVISION=$(git -C "$ROOT" rev-parse "$SRC_REF^{commit}")
export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct "$REVISION")}

# A version tag is never moved: stop if either already exists.
for repo in "$WEB_REPO" "$SERVER_REPO"; do
  if crane digest "$repo:$VERSION" >/dev/null 2>&1; then
    echo "$repo:$VERSION already exists; version tags are never moved." >&2
    exit 1
  fi
done

# Nothing from the environment gets baked into the web bundle (vite.config.js
# reads every REACT_APP_* variable).
for var in $(env | sed -n 's/^\(REACT_APP_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$var"; done

WORK=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/docsign-images.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
: > "$OUT/platforms.txt"

# <ref with tag and/or digest> -> repository
repo_of() {
  local ref=${1%@*} last
  last=${ref##*/}
  case $last in *:*) ref=${ref%:*} ;; esac
  printf '%s\n' "$ref"
}

# git archive of one app at SRC_REF into $2
export_app() {
  mkdir -p "$2"
  git -C "$ROOT" archive "$REVISION" "apps/$1" | tar -x -C "$2" --strip-components=2
}

LABELS=(
  --label "org.opencontainers.image.source=https://github.com/Ixiom-Software/BetterOpenSign"
  --label "org.opencontainers.image.version=$VERSION"
  --label "org.opencontainers.image.revision=$REVISION"
  --label "org.opencontainers.image.licenses=AGPL-3.0"
  --label "org.opencontainers.image.vendor=Ixiom Software"
)

# <image name> <base> <layer tar> <platform> <mutate args...>
# Pushes one platform's image by digest and prints <repo>@<digest>.
assemble() {
  local name=$1 base=$2 layer=$3 platform=$4 repo pd ref
  shift 4
  repo="$REGISTRY/$name"
  pd=$(crane digest --platform "$platform" "$base")
  ref=$(crane mutate "$(repo_of "$base")@$pd" --append "$layer" "${LABELS[@]}" "$@" --repo "$repo")
  case $ref in *@sha256:*) ;; *) echo "crane mutate printed $ref, not a digest" >&2; exit 1 ;; esac
  printf '%s %s %s\n' "$name" "$platform" "$ref" >> "$OUT/platforms.txt"
  printf '%s\n' "$ref"
}

# <repo> <refs...>: one index for all platforms, tagged <version>; prints
# <repo>:<version>@<digest>.
publish_index() {
  local repo=$1 args=() ref
  shift
  for ref in "$@"; do args+=(-m "$ref"); done
  crane index append "${args[@]}" -t "$repo:$VERSION" >/dev/null
  printf '%s:%s@%s\n' "$repo" "$VERSION" "$(crane digest "$repo:$VERSION")"
}

cpu_of() {
  case $1 in
    linux/amd64) echo x64 ;;
    linux/arm64) echo arm64 ;;
    *) echo "unsupported platform $1" >&2; exit 1 ;;
  esac
}

# --- web: one build, the same files on every platform ---
echo "== web: build"
SRC="$WORK/web-src"
export_app OpenSign "$SRC"
(
  cd "$SRC"
  rm -f .env .env.*
  # patch-package by hand: npm 11 skips the postinstall
  npm ci --ignore-scripts --no-audit --no-fund
  npx --no-install patch-package
  echo "$VERSION" > public/version.txt
  NODE_ENV=production GENERATE_SOURCEMAP=false NODE_OPTIONS="--max-old-space-size=8192" \
    npx --no-install vite build
  perl -0pi -e 's|<head>|<head>\n<script src="/env.js"></script>|' build/index.html
  grep -q '<script src="/env.js"></script>' build/index.html
)
APP="$WORK/web-root/usr/src/app"
mkdir -p "$APP"
cp -a "$SRC/build" "$APP/build"
cp "$SRC/server.cjs" "$SRC/entrypoint.sh" "$APP/"
chmod 755 "$APP/entrypoint.sh"
python3 "$SELFHOST/mklayer.py" "$WORK/web-root" "$WORK/web.tar" --owner 1000:1000 --owned usr/src/app

WEB_REFS=()
for platform in $PLATFORMS; do
  echo "== web: $platform"
  WEB_REFS+=("$(assemble better-docsign-web "$WEB_BASE" "$WORK/web.tar" "$platform" \
    --label "org.opencontainers.image.title=better-docsign-web" \
    --label "org.opencontainers.image.description=Better DocSign web app, configured at runtime" \
    --workdir /usr/src/app --user node \
    --env NODE_ENV=production --env PORT=3000 \
    --exposed-ports 3000/tcp \
    --entrypoint ./entrypoint.sh --cmd node,server.cjs)")
done
WEB_IMAGE=$(publish_index "$WEB_REPO" "${WEB_REFS[@]}")

# --- server: node_modules per platform (sharp and bcrypt are prebuilt per CPU) ---
SRC="$WORK/server-src"
export_app OpenSignServer "$SRC"
SERVER_REFS=()
for platform in $PLATFORMS; do
  echo "== server: $platform"
  LAYER_ROOT="$WORK/server-root-${platform//\//-}"
  APP="$LAYER_ROOT/usr/src/app"
  mkdir -p "$APP"
  cp -a "$SRC/." "$APP/"
  (
    cd "$APP"
    npm ci --omit=dev --no-audit --no-fund --os=linux --cpu="$(cpu_of "$platform")" --libc=glibc
    cp -a files files_seed
    chmod 755 entrypoint.sh
  )
  layer="$WORK/server-${platform//\//-}.tar"
  python3 "$SELFHOST/mklayer.py" "$LAYER_ROOT" "$layer" \
    --owner 1000:1000 --owned usr/src/app
  SERVER_REFS+=("$(assemble better-docsign-server "$SERVER_BASE" "$layer" "$platform" \
    --label "org.opencontainers.image.title=better-docsign-server" \
    --label "org.opencontainers.image.description=Better DocSign server: Parse Server and cloud code" \
    --workdir /usr/src/app --user node \
    --env NODE_ENV=production --env PORT=8080 --env PARSE_MOUNT=/app --env USE_LOCAL=TRUE \
    --exposed-ports 8080/tcp \
    --entrypoint ./entrypoint.sh --cmd node,index.js)")
done
SERVER_IMAGE=$(publish_index "$SERVER_REPO" "${SERVER_REFS[@]}")

printf 'WEB_IMAGE=%s\nSERVER_IMAGE=%s\n' "$WEB_IMAGE" "$SERVER_IMAGE" > "$OUT/images.env"
echo "== done"
cat "$OUT/images.env"
