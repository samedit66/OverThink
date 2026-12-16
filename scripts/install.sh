#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  ''|--system) ;;
  *) echo "Usage: sh scripts/install.sh [--system]" >&2; exit 2 ;;
esac
sh scripts/build.sh
exec /bin/sh .build/install.sh "$@"
