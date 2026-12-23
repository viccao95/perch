#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B Tests/activity_fixture.py
d=build/acceptance
main=Tests/RenderActivity.swift
if [[ ${1:-} == --tokens ]]; then main=Tests/RenderTokens.swift; fi
if [[ ${1:-} == --benchmark ]]; then
  d=build/benchmark
  main=Tests/BenchmarkActivity.swift
fi
mkdir -p "$d"
# Replace only the application entry point. Never run the real app delegate.
sed 's/@main struct Perch/struct Perch/' Sources/App.swift > "$d/App.swift"
sources=()
for f in Sources/*.swift; do
  if [[ "$f" != Sources/App.swift ]]; then sources+=("$f"); fi
done
clang -c Sources/Session.c -o "$d/session.o"
swiftc -import-objc-header Sources/Session.h "$d/session.o" -module-cache-path "${TMPDIR:-/tmp}/perch-swift" -swift-version 5 "${sources[@]}" "$d/App.swift" "$main" -o "$d/render"
if [[ ${1:-} == --benchmark ]]; then
  "$d/render"
  "$d/render" --single
  exit 0
fi
for lang in en zh-Hans; do
  "$d/render" -perch.language "$lang"
  if [[ ${1:-} != --tokens ]]; then "$d/render" -perch.language "$lang" --alternate; fi
done
