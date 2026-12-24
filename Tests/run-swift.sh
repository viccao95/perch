#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
python3 -B Tests/activity_fixture.py
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Network.swift Tests/NetworkTests.swift -o build/NetworkTests
build/NetworkTests
timeline=(Sources/Language.swift Sources/Repository.swift Sources/CommandRisk.swift Sources/Activity.swift Sources/Skills.swift Sources/Core.swift)
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Quota.swift Tests/QuotaTests.swift -o build/QuotaTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" "${timeline[@]}" Tests/Timeline.swift -o build/TimelineTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/CommandRisk.swift Tests/RiskTests.swift -o build/RiskTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" "${timeline[@]}" Tests/Activities.swift -o build/ActivityTests
for lang in en zh-Hans; do
  build/QuotaTests -perch.language "$lang"
  build/TimelineTests -perch.language "$lang"
  build/RiskTests -perch.language "$lang"
  build/ActivityTests -perch.language "$lang"
done
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" "${timeline[@]}" Tests/Repositories.swift -o build/RepositoryTests
build/RepositoryTests
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Language.swift Sources/Updates.swift Tests/UpdateTests.swift -o build/UpdateTests
build/UpdateTests
