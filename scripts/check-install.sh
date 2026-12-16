#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "$PWD/.build/install-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
ditto -x -k .build/OverThink-1.0.zip "$tmp"
release="$tmp/OverThink-1.0"
export HOME="$tmp/Test User"
cli="$HOME/.local/bin/overthink"
app="$HOME/Applications/OverThink.app"
mkdir -p "$HOME/.local/bin"
echo occupied > "$cli"
if sh "$release/install.sh" >"$tmp/conflict" 2>&1; then exit 1; fi
test "$(cat "$cli")" = occupied
test ! -e "$app"
mv "$cli" "$tmp/occupied"
sh "$release/install.sh"
sh "$release/install.sh"
mv "$release" "$tmp/moved"
codesign --verify --strict "$app"
"$cli" schema | cmp - Sources/overthink/ot.schema.json
"$cli" validate Examples/Login.ot --json
"$cli" render Examples/Login.ot --diagram Auth --output "$tmp/Auth.svg"
test -s "$tmp/Auth.svg"
echo 'Install checks passed'
