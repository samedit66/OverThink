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
mkdir "$tmp/project"
cp Examples/Login.ot "$tmp/project/Session.ot"
"$bin/OverThinkMac" "$tmp/project/Session.ot" &
pid=$!
attempts=0
until "$cli" session inspect --active --json > "$tmp/context.json" &&
  test "$(plutil -extract result.path raw "$tmp/context.json")" -ef "$tmp/project/Session.ot"; do
  attempts=$((attempts+1))
  test "$attempts" -le 50 || exit 1
  sleep 0.2
done
test "$(plutil -extract result.protocol raw "$tmp/context.json")" = 2
# Only send writes to the temporary copy, even if another window becomes active.
id=$(plutil -extract model.classes.0.id raw "$tmp/project/Session.ot")
"$cli" selection set "$tmp/project/Session.ot" --id "$id" --json
"$cli" selection inspect --active --json > "$tmp/context.json"
test "$(plutil -extract result.selection.0.id raw "$tmp/context.json")" = "$id"
"$cli" element update "$tmp/project/Session.ot" --id "$id" --name SessionExample --json > "$tmp/result.json"
test "$(plutil -extract applied raw "$tmp/result.json")" = false
proposal=$(plutil -extract proposal raw "$tmp/result.json")
"$cli" proposal inspect "$tmp/project/Session.ot" --id "$proposal" --json > "$tmp/result.json"
grep -q SessionExample "$tmp/result.json"
"$cli" project update "$tmp/project/Session.ot" --name Second --propose --json > "$tmp/result.json"
"$cli" proposal list "$tmp/project/Session.ot" --json > "$tmp/result.json"
test "$(plutil -extract result.1.id raw "$tmp/result.json")" = "$proposal"
diagram=$(plutil -extract diagrams.0.id raw "$tmp/project/Session.ot")
"$cli" diff "$tmp/project/Session.ot" --proposal "$proposal" --diagram "$diagram" --output "$tmp/diff.png" --json > "$tmp/result.json"
test -s "$tmp/diff.png"
grep -q SessionExample "$tmp/result.json"
test "$(ls -A "$tmp/project")" = Session.ot
cmp "$tmp/project/Session.ot" Examples/Login.ot
echo "Session checks passed"
