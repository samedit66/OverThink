#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/Crash.ot "$tmp"/Crash.ot.lock "$tmp"/Draft-*.ot "$tmp"/check; rmdir "$tmp"' EXIT
cp Examples/Login.ot "$tmp/Crash.ot"
swiftc -I .build/release -L .build/release -lOverThinkCore Tests/CrashCheck.swift -o "$tmp/check"
"$tmp/check" "$tmp"
