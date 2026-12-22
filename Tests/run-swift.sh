#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Quota.swift Tests/QuotaTests.swift -o build/QuotaTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Repository.swift Sources/CommandRisk.swift Sources/Core.swift Tests/Timeline.swift -o build/TimelineTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/CommandRisk.swift Tests/RiskTests.swift -o build/RiskTests
for lang in en zh-Hans; do
  build/QuotaTests -perch.language "$lang"
  build/TimelineTests -perch.language "$lang"
  build/RiskTests -perch.language "$lang"
done
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Repository.swift Sources/CommandRisk.swift Sources/Core.swift Tests/Repositories.swift -o build/RepositoryTests
build/RepositoryTests
