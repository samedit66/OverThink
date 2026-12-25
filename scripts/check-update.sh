#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "$PWD/.build/update-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/Test User"
export PATH="$tmp/bin:$HOME/.local/bin:$PATH"
origin="$tmp/origin"
mkdir -p "$HOME" "$tmp/bin" "$origin/Sources/OverThinkMac"
# Reuse the release binaries and simulate process state without touching a running editor.
printf '%s\n' '#!/bin/sh' 'echo build >> .build/builds' > "$tmp/bin/swift"
printf '%s\n' '#!/bin/sh' 'exit "${PGREP_STATUS:-1}"' > "$tmp/bin/pgrep"
chmod +x "$tmp/bin/swift" "$tmp/bin/pgrep"
cp -R scripts skills App VERSION justfile .gitignore "$origin/"
cp -R Sources/OverThinkMac/Resources "$origin/Sources/OverThinkMac/"
git init -q -b main "$origin"
commit() {
  git -C "$origin" add .
  git -C "$origin" -c user.name=Test -c user.email=test@example.org commit -qm test
}
commit
git clone -q "$origin" "$tmp/local"
mkdir "$tmp/local/.build"
ln -s "$PWD/.build/release" "$tmp/local/.build/release"
cd "$tmp/local"
app="$HOME/Applications/OverThink.app"
expect_stop() {
  if just update > "$tmp/output" 2>&1; then exit 1; fi
  grep -F "$1" "$tmp/output"
}
git switch -qc feature
expect_stop 'перейдите на ветку main'
git switch -q main
touch local-change
expect_stop 'есть изменения'
mv local-change "$tmp/"
(PGREP_STATUS=0 expect_stop 'Закройте OverThink')
(PGREP_STATUS=2 expect_stop 'Не удалось проверить')
test ! -e .build/builds
just update
test ! -e ".build/OverThink-$(cat VERSION)-macos-arm64.zip"
just update > "$tmp/output"
grep -F 'Уже установлен' "$tmp/output"
grep -F 'Session transport' "$tmp/output"
test "$(wc -l < .build/builds)" -eq 1
touch "$origin/new-file"
commit
just update
test -f new-file
test "$(wc -l < .build/builds)" -eq 2
test "$(plutil -extract OverThinkRevision raw "$app/Contents/Info.plist")" = "$(git rev-parse HEAD)"
git -c user.name=Test -c user.email=test@example.org commit -q --allow-empty -m local
expect_stop 'локальные коммиты'
test "$(wc -l < .build/builds)" -eq 2
echo 'Update checks passed'
