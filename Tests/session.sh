#!/bin/sh
# Run in a logged-in macOS session after building both executables.
set -eu
cd "$(dirname "$0")/.."
bin=${BIN:-.build/release}
cli="$bin/overthink"
tmp=$(mktemp -d)
pid=
cleanup() {
  if [ -n "$pid" ]; then kill -TERM "$pid" 2>/dev/null || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
cp Examples/Login.ot "$tmp/Session.ot"
"$bin/OverThinkMac" "$tmp/Session.ot" &
pid=$!
attempts=0
until "$cli" session inspect --active --json > "$tmp/context.json" &&
  test "$(plutil -extract result.project raw "$tmp/context.json")" = Login; do
  attempts=$((attempts+1))
  test "$attempts" -le 50 || exit 1
  sleep 0.2
done
# Only send writes to the temporary copy, even if another window becomes active.
id=$(plutil -extract model.classes.0.id raw "$tmp/Session.ot")
"$cli" selection set "$tmp/Session.ot" --id "$id" --json
"$cli" selection inspect --active --json > "$tmp/context.json"
test "$(plutil -extract result.selection.0.id raw "$tmp/context.json")" = "$id"
"$cli" element update "$tmp/Session.ot" --id "$id" --name SessionExample --json > "$tmp/result.json"
test "$(plutil -extract applied raw "$tmp/result.json")" = false
proposal=$(plutil -extract proposal raw "$tmp/result.json")
"$cli" proposal inspect "$tmp/Session.ot" --id "$proposal" --json > "$tmp/result.json"
grep -q SessionExample "$tmp/result.json"
cmp "$tmp/Session.ot" Examples/Login.ot
echo "Session checks passed"
