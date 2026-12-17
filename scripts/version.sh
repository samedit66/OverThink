#!/bin/sh
set -eu
version=$(cat VERSION)
case "$version" in
  *[!0-9.]*) exit 1 ;;
esac
echo "$version" | grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' || {
  echo "VERSION должен иметь формат MAJOR.MINOR.PATCH" >&2
  exit 1
}
echo "$version"
