#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
cli=${CLI:-.build/release/overthink}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp Examples/Domain.ot "$tmp/input.ot"
check() {
    expected=$1
    shift
    actual=0
    "$cli" "$@" --json > "$tmp/result.json" || actual=$?
    test "$actual" = "$expected"
    if test "$expected" = 0; then
        test "$(plutil -extract ok raw "$tmp/result.json")" = true
    else
        test "$(plutil -extract ok raw "$tmp/result.json")" = false
        plutil -extract error.code raw "$tmp/result.json" >/dev/null
    fi
}
check 0 validate "$tmp/input.ot"
check 0 project inspect "$tmp/input.ot"
test "$(plutil -extract result.diagrams.0.nodes raw "$tmp/result.json")" = 3
check 1 render "$tmp/input.ot" --output "$tmp/domain.png"
check 0 render "$tmp/input.ot" --diagram Domain --output "$tmp/domain.png"
check 0 render "$tmp/input.ot" --diagram Domain --output "$tmp/second.png"
check 1 render "$tmp/input.ot" --diagram Storage --output "$tmp/domain.png"
cmp "$tmp/domain.png" "$tmp/second.png"
check 0 render "$tmp/input.ot" --diagram Storage --output "$tmp/storage.pdf"
test -s "$tmp/storage.pdf"
cmp Examples/Domain.ot "$tmp/input.ot"

"$cli" schema document | plutil -extract properties.version.const raw - | grep -qx 4
check 0 layout "$tmp/input.ot" --diagram Domain
test "$(plutil -extract version raw "$tmp/input.ot")" = 4
cp Examples/Login.ot "$tmp/input.ot"
check 0 project inspect "$tmp/input.ot"
test "$(plutil -extract result.diagrams.1.relations raw "$tmp/result.json")" = 3
check 0 render "$tmp/input.ot" --diagram 'Sign in' --output "$tmp/flow.svg" --transparent
grep -q 'login()' "$tmp/flow.svg"
check 0 export "$tmp/input.ot" --diagram 'Sign in' --format mermaid --output "$tmp/flow.mmd"
grep -q 'alt valid' "$tmp/flow.mmd"
check 0 export "$tmp/input.ot" --diagram Auth --format puml --output "$tmp/domain.puml"
grep -q '@enduml' "$tmp/domain.puml"
cmp Examples/Login.ot "$tmp/input.ot"
cp Examples/Domain.ot "$tmp/input.ot"
first=$(plutil -extract diagrams.0.nodes.0.elementId raw "$tmp/input.ot")
second=$(plutil -extract diagrams.0.nodes.1.elementId raw "$tmp/input.ot")
check 0 element update "$tmp/input.ot" --id "$first" --package demo.api
check 0 element update "$tmp/input.ot" --id "$second" --owner "$first"
check 1 element update "$tmp/input.ot" --id "$first" --owner "$second"
check 0 layout "$tmp/input.ot" --diagram Domain --mode automatic --packages --nesting inline
check 0 project inspect "$tmp/input.ot"
box=$(plutil -extract result.diagrams.0.containers.0.id raw "$tmp/result.json")
check 0 container collapse "$tmp/input.ot" --id "$box"
check 0 validate "$tmp/input.ot"
check 0 container expand "$tmp/input.ot" --id "$box"
check 0 element update "$tmp/input.ot" --id "$second" --root
echo "CLI checks passed"

mkdir "$tmp/standalone"
doc="$tmp/standalone/Test.ot"
check 0 project create "$doc" --name Test
check 0 project inspect "$doc"
base=$(plutil -extract revision raw "$tmp/result.json")
test "$(ls -A "$tmp/standalone")" = Test.ot
cat > "$tmp/batch.json" <<EOF_BATCH
{"version":1,"baseRevision":"$base","operations":[
 {"op":"diagram.create","name":"API","type":"class","ref":"d"},
 {"op":"element.create","diagram":{"ref":"d"},"name":"Client","type":"class","ref":"a"},
 {"op":"element.create","diagram":{"ref":"d"},"name":"Server","type":"class","ref":"b"},
 {"op":"relation.create","diagram":{"ref":"d"},"from":{"ref":"a"},"to":{"ref":"b"},"type":"association"}
]}
EOF_BATCH
cp "$doc" "$tmp/before"
check 0 apply "$doc" --file "$tmp/batch.json" --dry-run
test "$(ls -A "$tmp/standalone")" = Test.ot
cmp "$doc" "$tmp/before"
check 3 apply "$doc" --file "$tmp/batch.json" --propose
test "$(plutil -extract error.code raw "$tmp/result.json")" = session_unavailable
check 3 proposal list "$doc"
check 3 proposal inspect "$doc" --id unknown
check 3 diff "$doc" --proposal unknown
cmp "$doc" "$tmp/before"
check 0 apply "$doc" --file "$tmp/batch.json"
check 0 diff "$tmp/before" --against "$doc" --diagram API --output "$tmp/changes.png"
test -s "$tmp/changes.png"
check 0 project update "$doc" --name Updated
test "$(ls -A "$tmp/standalone")" = Test.ot
cp "$doc" "$tmp/before"
check 3 apply "$doc" --file "$tmp/batch.json"
test "$(plutil -extract error.code raw "$tmp/result.json")" = revision_conflict
check 3 project update "$doc" --name Failed --revision unknown
check 2 inspect "$doc"
check 2 apply "$doc" --file "$tmp/batch.json" --dryrun
cmp "$doc" "$tmp/before"
echo "Standalone transaction checks passed"

activity="$tmp/Activity.ot"
check 0 project create "$activity" --name Activity
check 0 diagram create "$activity" --name Process --type activity
check 0 container create "$activity" --name Service --type swimlane --x 0 --y 0
check 0 element create "$activity" --type decision --name Paid --x 100 --y 60
decision=$(plutil -extract refs.created raw "$tmp/result.json")
check 0 element create "$activity" --type action --name Ship --x 60 --y 200
ship=$(plutil -extract refs.created raw "$tmp/result.json")
check 0 relation create "$activity" --type controlFlow --from "$decision" --to "$ship" --label yes
check 1 relation create "$activity" --type association --from "$ship" --to "$decision"
check 0 validate "$activity"
check 0 render "$activity" --output "$tmp/activity.svg"
grep -Fq '[yes]' "$tmp/activity.svg"
