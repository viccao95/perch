---
name: perch-release
description: Prepare or review a Perch macOS build, signed upgrade, GitHub preview or rollback. Use when packaging or publishing Perch.
---

Read docs/testing/release.md and .github/workflows/macos.yml. Separate local verification, installation and publication. Follow the requested scope.

1. Inspect git status, the version and both change logs. Run bash Tests/verify.sh --release and the UI checks in docs/testing/acceptance.md.
2. For a requested package run ./package.sh and verify the exact disk image and checksum. Check the signature before an upgrade. Keep the previous bundle for rollback and preserve settings.
3. Before a push inspect main and tag triggers, the exact diff, release target and public assets. Only publish when requested. Never commit a personal signing identity, user data or device settings.
4. Report version, checks, artifact paths and whether installation or publication actually occurred. If a gate fails, report the blocker and keep the previous app intact.
