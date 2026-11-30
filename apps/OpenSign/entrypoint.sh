#!/bin/sh
# Writes build/env.js (window.RUNTIME_ENV, read by getEnv() in
# src/constant/Utils.js) from the container's environment, so one image serves
# any site. A key that's unset falls back to .env.prod, then to the default
# built into the app (same-origin /api/app, id.betterid.net, bs-opensign).

ENV_FILE=./build/env.js
DOTENV_FILE=./.env.prod

RUNTIME_KEYS="REACT_APP_SERVERURL REACT_APP_APPID REACT_APP_BS_ID_URL REACT_APP_BS_ID_CLIENT_ID"

echo "Generating runtime env file at $ENV_FILE..."

TMP_FILE="$ENV_FILE.tmp"
echo "window.RUNTIME_ENV = {" > "$TMP_FILE"

for key in $RUNTIME_KEYS; do
  # First the container's environment (-e), then the .env file
  value=$(printenv "$key")
  if [ -z "$value" ] && [ -f "$DOTENV_FILE" ]; then
    value=$(grep "^$key=" "$DOTENV_FILE" | cut -d '=' -f2- | tr -d '\r\n')
  fi
  # A JS string: escape backslashes and quotes, drop newlines
  value=$(printf '%s' "$value" | tr -d '\r\n' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')
  # printf, not echo: sh's echo would undo the escaping
  printf '  %s: "%s",\n' "$key" "$value" >> "$TMP_FILE"
done

echo "};" >> "$TMP_FILE"
mv "$TMP_FILE" "$ENV_FILE"

exec "$@"
