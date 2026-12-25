#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
fail() { echo "$*" >&2; exit 1; }

check_closed() {
  if pgrep -x OverThinkMac >/dev/null; then
    fail "Закройте OverThink и повторите just update."
  else
    [ "$?" = 1 ] || fail "Не удалось проверить, запущен ли OverThink."
  fi
}

check_clean() {
  [ "$(git branch --show-current)" = main ] || fail "Для обновления перейдите на ветку main."
  changes=$(git status --porcelain --untracked-files=normal)
  [ -z "$changes" ] || fail "В рабочей копии есть изменения. Сохраните их перед обновлением."
}

# Parse the whole operation before pull can replace this script.
update() {
  check_clean
  check_closed
  git pull --ff-only origin main
  check_clean
  revision=$(git rev-parse HEAD)
  [ "$revision" = "$(git rev-parse FETCH_HEAD)" ] || fail "В main есть локальные коммиты."

  app="$HOME/Applications/OverThink.app"
  installed=$(plutil -extract OverThinkRevision raw "$app/Contents/Info.plist" 2>/dev/null || :)
  if [ "$installed" = "$revision" ] && codesign --verify --strict "$app"; then
    echo "Уже установлен OverThink из коммита $revision."
  else
    sh scripts/build.sh --app-only
    built=$(plutil -extract OverThinkRevision raw .build/OverThink.app/Contents/Info.plist)
    [ "$built" = "$revision" ] || fail "Исходники изменились во время сборки."
    check_closed
    sh .build/install.sh
  fi
  "$app/Contents/MacOS/overthink" doctor
}
update
