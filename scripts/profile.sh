#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swiftc -swift-version 6 -O -I .build/release -L .build/release -lOverThinkCore Tests/ReleaseProfile.swift -o .build/profile
.build/profile
if [ "${1:-}" = --window ]; then
  swiftc -swift-version 6 -O -I .build/release -L .build/release -lOverThinkCore Tests/ReleaseWindow.swift -o .build/profile-window
  .build/profile-window .build/window-profile.ot
fi
