#!/bin/sh
set -eu
version=$(cat VERSION)
case "$version" in
  *[!0-9.]*) exit 1 ;;
esac
echo "$version" | grep -Eq '^[1-9][0-9]{3}\.([1-9]|1[0-2])\.(0|[1-9][0-9]*)$' || {
  echo "VERSION должен иметь формат YYYY.M.PATCH (месяц от 1 до 12 без ведущего нуля)" >&2
  exit 1
}
echo "$version"
