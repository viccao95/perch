---
name: perch-verify
description: Verify Perch fixes, sidebar UI and local or SSH activity tracking before reporting completion. Use for Perch regression checks and acceptance testing.
---

From the repository root read CONTEXT.md and docs/testing/acceptance.md. Identify the reported scenario, the previous failure and an observable pass condition.

1. Run bash Tests/verify.sh on macOS. For sidebar changes also run bash Tests/render-activity.sh and inspect both localized images. Compare visible rows and details to the acceptance table.
2. For tracking changes check the shared fixture through the SSH bridge and local parser. Distinguish fixture replay, real SSH and in-progress relay evidence.
3. Only use a real session or device within the user's authorized scope. Preserve the user's foreground app, SSH configuration, hook trust and Accessibility settings. Never publish a real session.
4. Report pass, failure or untested for each relevant scenario with evidence. A startup count alone does not verify a visible row. If a check fails, reproduce it and add a targeted regression before fixing it.
