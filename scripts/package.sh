#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sh scripts/version.sh)
archive="OverThink-$version-macos-arm64.zip"
stage=$(mktemp -d .build/package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/OverThink.app"
mkdir -p "$app/Contents/MacOS"
plutil -lint App/Info.plist
test "$(uname -m)" = arm64
cp App/Info.plist "$app/Contents/"
plutil -insert CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -insert CFBundleVersion -string "$version" "$app/Contents/Info.plist"
if [ -n "${OVERTHINK_REVISION:-}" ]; then
  plutil -insert OverThinkRevision -string "$OVERTHINK_REVISION" "$app/Contents/Info.plist"
fi
cp .build/release/OverThinkMac "$app/Contents/MacOS/"
cp .build/release/overthink "$app/Contents/MacOS/"
resources="$app/Contents/Resources"
mkdir -p "$resources"
ditto Sources/OverThinkMac/Resources "$resources"
ditto .build/release/OverThink_overthink.bundle "$resources/OverThink_overthink.bundle"
icons="$stage/OverThink.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$((size * scale))
    suffix=""
    if [ "$scale" = 2 ]; then suffix="@2x"; fi
    sips -z "$pixels" "$pixels" "$resources/Mark.png" --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$icons" -o "$resources/OverThink.icns"
ditto skills/overthink "$resources/skills/overthink"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
publish_app() {
  if [ -e .build/OverThink.app ]; then mv .build/OverThink.app "$stage/previous.app"; fi
  mv "$app" .build/OverThink.app
  cp scripts/install-app.sh .build/install.sh
}
if [ "${1:-}" = --app-only ]; then
  publish_app
  exit 0
fi

# A relocatable local distribution. The CLI and its resource bundle travel together.
dest="$stage/OverThink"
mkdir -p "$dest"
ditto "$app" "$dest/OverThink.app"
cp scripts/install-app.sh "$dest/install.sh"
cp scripts/uninstall.sh "$dest/"
ditto .build/release/OverThink_overthink.bundle "$dest/OverThink_overthink.bundle"
cp .build/release/overthink "$dest/"
mkdir "$dest/Examples"
cp Examples/Domain.ot Examples/Login.ot Examples/Notes.ot Examples/Shop.ot Examples/Styles.ot Examples/Arrows.ot "$dest/Examples/"
ditto skills/overthink "$dest/skills/overthink"
ditto docs "$dest/docs"
mkdir -p "$dest/plugins/orca"
cp plugins/orca/orca-plugin.json plugins/orca/worker.mjs plugins/orca/panel.tsx "$dest/plugins/orca/"
cp VERSION README.md AGENTS.md Sources/overthink/ot.schema.json "$dest/"
sed -i '' 's|Sources/overthink/ot.schema.json|ot.schema.json|g' "$dest/docs/user-guide.md" "$dest/docs/document-format.md"
ditto -c -k --keepParent "$dest" "$stage/$archive"
publish_app
mv "$stage/$archive" .build/
