#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! xcrun --find swift >/dev/null || ! xcrun --find iconutil >/dev/null; then
  echo "Установите Xcode с Swift 6.2 или новее и выберите его через xcode-select." >&2
  exit 1
fi
swift build -c release
sh scripts/package.sh
