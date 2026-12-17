#!/bin/sh
# Distributed next to OverThink.app. No compiler is needed for this step.
set -eu
cd "$(dirname "$0")"
fail() { echo "$*" >&2; exit 1; }
install_skill() {
  "$1" skill install || echo "Skill не подключён. Проверьте overthink doctor." >&2
}
case "${1:-}" in
  '')
    apps="$HOME/Applications"
    bin="$HOME/.local/bin"
    ;;
  --system)
    if [ "$(id -u)" != 0 ]; then
      sudo /bin/sh "$PWD/install.sh" --system
      install_skill /Applications/OverThink.app/Contents/MacOS/overthink
      exit 0
    fi
    apps=/Applications
    bin=/usr/local/bin
    ;;
  *) fail "Usage: sh install.sh [--system]" ;;
esac

app="$apps/OverThink.app"
link="$bin/overthink"
cli="$app/Contents/MacOS/overthink"
codesign --verify --strict OverThink.app
[ -x OverThink.app/Contents/MacOS/overthink ] || fail "В пакете отсутствует CLI."
if [ -L "$link" ]; then
  [ "$(readlink "$link")" = "$cli" ] || fail "Ссылка $link указывает на другую программу."
elif [ -e "$link" ]; then
  fail "Файл $link уже существует. Установка остановлена."
fi
[ ! -L "$app" ] || fail "$app является символической ссылкой."
if [ -e "$app" ]; then
  bundle=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || :)
  [ "$bundle" = local.overthink.editor ] || fail "В $app находится другое приложение."
fi

mkdir -p "$apps" "$bin"
stage=$(mktemp -d "$apps/.overthink.XXXXXX")
cleanup() {
  if [ -d "$stage/previous.app" ] && [ ! -e "$app" ]; then
    mv "$stage/previous.app" "$app"
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ditto OverThink.app "$stage/OverThink.app"
if [ "$apps" = /Applications ]; then
  chown -R root:wheel "$stage/OverThink.app"
fi
codesign --verify --strict "$stage/OverThink.app"
if [ -d "$app" ]; then mv "$app" "$stage/previous.app"; fi
mv "$stage/OverThink.app" "$app"
if [ ! -L "$link" ]; then
  if ! ln -s "$cli" "$link"; then
    mv "$app" "$stage/OverThink.app"
    fail "Не удалось создать $link"
  fi
fi
if [ "$apps" != /Applications ]; then install_skill "$cli"; fi
printf 'Приложение установлено в %s\nCLI установлен в %s\n' "$app" "$link"
case ":$PATH:" in
  *":$bin:"*) ;;
  *) printf 'Для запуска CLI добавьте в PATH каталог %s\n' "$bin" ;;
esac
