#!/bin/sh
set -eu
xcrun swift-format --version
swift package dump-package >/dev/null
case "$(git config --get core.hooksPath || :)" in
  .githooks) exit 0 ;;
  '') ;;
  *) echo "Уже настроен другой core.hooksPath" >&2; exit 1 ;;
esac
for hook in "$(git rev-parse --git-path hooks)"/*; do
  case "$hook" in *.sample) continue ;; esac
  if [ -f "$hook" ] && [ -x "$hook" ]; then
    echo "Обнаружен активный хук $hook" >&2
    exit 1
  fi
done
git config --local core.hooksPath .githooks
