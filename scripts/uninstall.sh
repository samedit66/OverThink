#!/bin/sh
set -eu
remove_skill() {
  skill="${HOME:?}/.agents/skills/overthink"
  if [ -L "$skill" ] && [ "$(readlink "$skill")" = "$1/Contents/Resources/skills/overthink" ]; then
    unlink "$skill"
  fi
}
case "$#" in 0|1) ;; *) exit 2 ;; esac
case "${1:-}" in
  '')
    apps="${HOME:?}/Applications"
    bin="$HOME/.local/bin"
    ;;
  --system)
    if [ "$(id -u)" != 0 ]; then
      sudo /bin/sh "$0" --system
      remove_skill /Applications/OverThink.app
      exit 0
    fi
    apps=/Applications
    bin=/usr/local/bin
    ;;
  *) echo "Usage: sh uninstall.sh [--system]" >&2; exit 2 ;;
esac

app="$apps/OverThink.app"
link="$bin/overthink"
if [ -L "$link" ]; then
  if [ "$(readlink "$link")" != "$app/Contents/MacOS/overthink" ]; then
    echo "Чужая ссылка $link" >&2
    exit 1
  fi
elif [ -e "$link" ]; then
  echo "Чужой файл $link" >&2
  exit 1
fi
if [ -L "$app" ]; then echo "Ссылка вместо приложения: $app" >&2; exit 1; fi
if [ -e "$app" ]; then
  bundle=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || :)
  if [ "$bundle" != local.overthink.editor ]; then
    echo "Чужое приложение $app" >&2
    exit 1
  fi
  rm -rf "$app"
fi
if [ -L "$link" ]; then unlink "$link"; fi
if [ "$apps" != /Applications ]; then remove_skill "$app"; fi
