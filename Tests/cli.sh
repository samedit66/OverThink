#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
cli=.build/release/overthink
tmp=$(mktemp -d)
trap 'rm -f "$tmp/input.ot" "$tmp/result.json" "$tmp/domain.png" "$tmp/second.png" "$tmp/storage.pdf" "$tmp/flow.svg" "$tmp/flow.mmd" "$tmp/domain.puml"; rmdir "$tmp"' EXIT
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
        plutil -extract error raw "$tmp/result.json" >/dev/null
    fi
}
check 0 validate "$tmp/input.ot"
check 0 inspect "$tmp/input.ot"
test "$(plutil -extract diagrams.0.nodes raw "$tmp/result.json")" = 3
check 1 render "$tmp/input.ot" --output "$tmp/domain.png"
check 0 render "$tmp/input.ot" --diagram Domain --output "$tmp/domain.png"
check 0 render "$tmp/input.ot" --diagram Domain --output "$tmp/second.png"
check 1 render "$tmp/input.ot" --diagram Storage --output "$tmp/domain.png"
cmp "$tmp/domain.png" "$tmp/second.png"
check 0 render "$tmp/input.ot" --diagram Storage --output "$tmp/storage.pdf"
test -s "$tmp/storage.pdf"
cmp Examples/Domain.ot "$tmp/input.ot"

"$cli" schema | plutil -extract properties.version.const raw - | grep -qx 4
check 0 layout "$tmp/input.ot" --diagram Domain
test "$(plutil -extract version raw "$tmp/input.ot")" = 4
cp Examples/Login.ot "$tmp/input.ot"
check 0 inspect "$tmp/input.ot"
test "$(plutil -extract diagrams.1.relations raw "$tmp/result.json")" = 3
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
check 0 scope "$tmp/input.ot" --id "$first" --package demo.api
check 0 scope "$tmp/input.ot" --id "$second" --owner "$first"
check 1 scope "$tmp/input.ot" --id "$first" --owner "$second"
check 0 layout "$tmp/input.ot" --diagram Domain --mode automatic --packages --nesting inline
check 0 inspect "$tmp/input.ot"
box=$(plutil -extract diagrams.0.containers.0.id raw "$tmp/result.json")
check 0 fold "$tmp/input.ot" --id "$box" --state collapsed
check 0 validate "$tmp/input.ot"
check 0 fold "$tmp/input.ot" --id "$box" --state expanded
check 0 scope "$tmp/input.ot" --id "$second" --root
echo "CLI checks passed"
