#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sh scripts/version.sh)
archive="OverThink-$version-macos-arm64.zip"
dest=$(mktemp -d .build/portable.XXXXXX)
ditto -x -k ".build/$archive" "$dest"
cd "$dest/OverThink"
echo "Checking $PWD"
codesign --verify --strict OverThink.app
offline() {
  sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$@"
}
test "$(offline ./overthink --version)" = "OverThink $version"
cmp "$(offline ./overthink skill path)/SKILL.md" OverThink.app/Contents/Resources/skills/overthink/SKILL.md
offline ./overthink schema document | cmp - ot.schema.json
cp Examples/Login.ot Acceptance.ot
offline ./overthink validate Acceptance.ot --json
offline ./overthink layout Acceptance.ot --diagram Auth
offline ./overthink project inspect Acceptance.ot --json
for format in png pdf svg; do
  offline ./overthink render Acceptance.ot --diagram "Sign in" --output "Flow.$format"
done
for format in puml mermaid; do
  offline ./overthink export Acceptance.ot --format "$format" --all --output "$format"
done
if [ "${1:-}" = --window ]; then
  offline ./OverThink.app/Contents/MacOS/OverThinkMac "$PWD/Acceptance.ot"
fi
