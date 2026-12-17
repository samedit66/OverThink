#!/bin/sh
set -eu
version=$(sh scripts/version.sh)
if [ "$1" != "$version" ]; then
  echo "Сначала обновите VERSION и закоммитьте изменения." >&2
  exit 1
fi
if [ -n "$(git status --porcelain)" ] || [ "$(git branch --show-current)" != main ]; then
  echo "Нужна чистая рабочая копия main." >&2
  exit 1
fi
tag="v$version"
git tag -a "$tag" -m "OverThink $version"
git push origin "refs/tags/$tag"
