#!/bin/sh
# Runs as root only long enough to give the data folder to the unprivileged "node" user,
# then starts the app as that user (busybox su keeps the environment).
set -e
DIR="${DATA_DIR:-/app/data}"
mkdir -p "$DIR"
chown -R node:node "$DIR"
if [ "$(id -u)" = "0" ]; then
  exec su node -s /bin/sh -c 'exec "$0" "$@"' -- "$@"
fi
exec "$@"
