#!/bin/bash
set -eu
cd "$(dirname "$0")/Sources"
app="${APP_DEST:-../build/Perch.app}"
mkdir -p "$app/Contents/MacOS"
obj=$(mktemp "/private/tmp/perchXXXXXX")
trap 'rm -f "$obj"' EXIT
clang -target arm64-apple-macos14.0 -c Session.c -o "$obj"
swiftc -import-objc-header Session.h "$obj" -module-cache-path "${TMPDIR:-/tmp}/perch-swift" -swift-version 5 -target arm64-apple-macos14.0 Language.swift Quota.swift Workspace.swift Repository.swift CommandRisk.swift Core.swift Live.swift Code.swift Dock.swift Sidebar.swift Remote.swift Developer.swift Shell.swift Workbench.swift Docker.swift Agents.swift App.swift -o "$app/Contents/MacOS/Perch"
mkdir -p "$app/Contents/Resources"
cp ../Assets/Perch.icns "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/Terminal"
cp Terminal/* "$app/Contents/Resources/Terminal/"
cp agents.py containers.py actions.py relay.py discover.py bridge.py "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
bash ../sign.sh "$app"
