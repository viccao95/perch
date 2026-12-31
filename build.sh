#!/bin/bash
set -eu
cd "$(dirname "$0")/Sources"
app="${APP_DEST:-../build/Perch.app}"
mkdir -p "$app/Contents/MacOS"
obj=$(mktemp "/private/tmp/perchXXXXXX")
trap 'rm -f "$obj"' EXIT
clang -target arm64-apple-macos14.0 -c Session.c -o "$obj"
swiftc -O -import-objc-header Session.h "$obj" -module-cache-path "${TMPDIR:-/tmp}/perch-swift" -swift-version 5 -target arm64-apple-macos14.0 Language.swift Network.swift NetworkViews.swift TokenUsage.swift Updates.swift Setup.swift Quota.swift Workspace.swift Upload.swift Repository.swift CommandRisk.swift Activity.swift Skills.swift ActivityViews.swift Core.swift Live.swift Code.swift Dock.swift Sidebar.swift Remote.swift Developer.swift Shell.swift Workbench.swift Docker.swift Agents.swift App.swift -o "$app/Contents/MacOS/Perch"
mkdir -p "$app/Contents/Resources"
cp cycle.py tokens.py ../Assets/cl100k.gz ../Assets/tiktoken-LICENSE.txt ../Assets/o200k.gz ../Assets/Perch.icns "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/Terminal"
cp Terminal/* "$app/Contents/Resources/Terminal/"
cp upload.py agents.py containers.py actions.py relay.py discover.py bridge.py "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
if [[ ${1:-} == --public ]]; then
  [[ "$app" == "${PWD%/Sources}"/build-stage.*/image/Perch.app ]] || exit 1
  id="${PERCH_DEVELOPER_ID:?Missing Developer ID}"
  [[ "$id" =~ ^[A-F0-9]{40}$ ]] || exit 1
  codesign --force --sign "$id" --options runtime --timestamp "$app"
  codesign --verify --strict -R="identifier \"app.perch.desktop\" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf = H\"$id\"" "$app"
else
  bash ../sign.sh "$app"
fi
