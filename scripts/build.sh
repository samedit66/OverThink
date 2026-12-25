#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! xcrun --find swift >/dev/null || ! xcrun --find iconutil >/dev/null; then
  echo "Установите Xcode с Swift 6.4 или новее и выберите его через xcode-select." >&2
  exit 1
fi
clean_revision() {
  changes=$(git status --porcelain --untracked-files=normal 2>/dev/null) || return 0
  if [ -z "$changes" ]; then git rev-parse --verify HEAD 2>/dev/null || :; fi
}
revision=$(clean_revision)
swift build -c release
if [ "$revision" != "$(clean_revision)" ]; then revision=; fi
OVERTHINK_REVISION="$revision" sh scripts/package.sh "$@"
