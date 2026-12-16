#!/bin/sh
# Local test dependencies only. Place the PlantUML jar and Mermaid bundle under .build.
set -eu
cd "$(dirname "$0")/.."
dest=$(mktemp -d .build/formats.XXXXXX)
for project in Examples/*.ot; do
  for format in puml mermaid; do
    .build/release/overthink export "$project" --all --format "$format" --output "$dest/$(basename "$project").$format"
  done
done
java -Djava.awt.headless=true -jar .build/plantuml.jar -tsvg "$dest"/*.puml/*.puml
swift Tests/MermaidCheck.swift .build/mermaid.min.js "$dest"/*.mermaid/*.mmd
for file in "$dest"/*.puml/*.svg "$dest"/*.mermaid/*.svg; do
  grep -q '<svg' "$file"
  if grep -qiE 'syntax error|cannot find graphviz|dot executable does not exist' "$file"; then exit 1; fi
done
echo "External renders passed in $dest"
