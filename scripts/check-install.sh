#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sh scripts/version.sh)
archive="OverThink-$version-macos-arm64.zip"
tmp=$(mktemp -d "$PWD/.build/install-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
ditto -x -k ".build/$archive" "$tmp"
release="$tmp/OverThink"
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
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
cp Examples/Login.ot "$HOME/Project.ot"
uninstall="$tmp/moved/uninstall.sh"
mv "$cli" "$tmp/link"
ln -s "$tmp/occupied" "$cli"
if sh "$uninstall"; then exit 1; fi
test -d "$app"
test "$(readlink "$cli")" = "$tmp/occupied"
unlink "$cli"
mv "$tmp/link" "$cli"
mv "$app" "$tmp/original.app"
mkdir "$app"
if sh "$uninstall"; then exit 1; fi
test -L "$cli"
rmdir "$app"
mv "$tmp/original.app" "$app"
sh "$uninstall"
sh "$uninstall"
test ! -e "$app"
test ! -L "$cli"
cmp Examples/Login.ot "$HOME/Project.ot"
sh "$tmp/moved/install.sh"
"$cli" schema | cmp - Sources/overthink/ot.schema.json
sh "$uninstall"
echo 'Install checks passed'
