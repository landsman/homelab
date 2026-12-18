#!/bin/sh
# Substitute BASE_PATH and TAILNET into index.html once at container start. Runs from
# nginx:alpine's /docker-entrypoint.d/ hook before nginx itself boots.
# Default '/' is a no-op; override e.g. BASE_PATH=/dashboard/ in compose.
set -eu

: "${BASE_PATH:=/}"
: "${TAILNET:=}"
: "${INDEX:=/usr/share/nginx/html/index.html}"

# Whitelist safe URL-path chars. Anything else (quotes, brackets, backslashes,
# whitespace) would break the JS string literal or invite injection.
case "$BASE_PATH" in
    *[!A-Za-z0-9/_.-]*)
        echo "base-path: refusing unsafe BASE_PATH='$BASE_PATH'" >&2
        exit 1
        ;;
esac

case "$TAILNET" in
    *[!A-Za-z0-9.-]*)
        echo "base-path: refusing unsafe TAILNET" >&2
        exit 1
        ;;
esac

# Escape sed delimiter '|' and '&' (special in replacement)
ESCAPED=$(printf '%s\n' "$BASE_PATH" | sed 's/[|&]/\\&/g')

# Portable in-place edit (BSD vs GNU sed differ on `-i` syntax). The scratch
# file sits in /tmp and the result is written back through the existing file
# rather than moved over it: the container runs as a non-root user that owns
# index.html but not the directory around it, so creating a sibling there fails.
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
sed \
    -e "s|window.__BASE_PATH__ = '/';|window.__BASE_PATH__ = '${ESCAPED}';|" \
    -e "s|window.__TAILNET__ = '';|window.__TAILNET__ = '${TAILNET}';|" \
    -e "s|<base href=\"/\">|<base href=\"${ESCAPED}\">|" \
    "$INDEX" > "$TMP"
cat "$TMP" > "$INDEX"

echo "base-path: rewrote <base href> + __BASE_PATH__ → '${BASE_PATH}'"
