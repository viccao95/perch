# Working on Perch

Perch is a native SwiftUI and AppKit sidebar for Codex on Apple Silicon. Read [CONTEXT.md](CONTEXT.md) and relevant [decisions](docs/decisions/) before changing behavior. Inspect the working tree first. Preserve unrelated edits and separate feature, maintenance and release changes.

## Use Matt Pocock and Ponytail during development

For code changes, use both approaches from the first slice. Read the applicable installed skills before their step. Respect skills that require an explicit user invocation. If a skill is unavailable or cannot be invoked, apply the corresponding checks below and identify them as manual. Do not install skills or change global settings to satisfy this workflow.

1. **Before editing**, state the observable behavior and first check. Use `ponytail` to trace the existing path, identify what can be reused and choose the simplest change that preserves privacy, accessibility and error handling. For shared behavior, check both local and SSH callers.
2. **While implementing**, use Matt Pocock's `tdd` for one behavior at a time. Observe a failing check, make it pass, then use `ponytail` to remove duplication before starting the next slice. Prefer the existing Swift or Python test harness. If the behavior can only be checked interactively, record the before and after observations instead.
3. **Before handoff**, review the full change including new files against the agreed behavior and project standards. Use `review` with a baseline and spec when applicable, then `ponytail-review` for unnecessary complexity. Rerun affected checks after simplification. Report the actual checks, one concrete simplification or reuse decision, and remaining gaps. A skill file read alone does not establish completion.

## Adjust the scope to the task

- Copy or style adjustment — check both languages at the affected size.
- Bug — reproduce the reported scenario. Record expected and observed behavior. Add a failing regression where practical, make the smallest fix and rerun it. Use `diagnosing-bugs` for uncertain causes.
- Feature — define the user action, observable result and exclusions. For unclear scope use `grill-me` or `grill-with-docs`. Use `to-prd` and `to-issues` for work spanning independent changes. Keep drafts local until publication is requested.
- Scoped implementation — follow the accepted ticket or brief. Use `implement` when requested. For boundary changes use `codebase-design` and record alternatives and consequences in a decision.
- Architecture or repository audit — reserve `improve-codebase-architecture` and `ponytail-audit` for requested audits. Keep unrelated refactors separate. Include privacy, performance and rollback in reviews.

## Evidence before completion

Run `bash Tests/verify.sh` for code changes. Use `perch-verify` for UI and tracking changes. See [acceptance](docs/testing/acceptance.md) and [sidebar design](docs/design/sidebar.md). A count in startup diagnostics cannot prove that a row is visible. Distinguish automated tests, offscreen UI, running local app and real SSH. Report skipped checks and remaining risks.

Preserve unsaved work, signing identity, app path, Accessibility access and SSH settings. Avoid desktop automation unless explicitly requested. Never reset permissions, trust hooks, send test messages or modify remote state without authorization. Use synthetic data for tests and public assets. Keep session logs, credentials and personal machine details out of the repository.

Use `perch-release` for upgrades and releases. Pushing main can publish a preview. Check [release steps](docs/testing/release.md) before pushing. Keep README, change logs and demo assets separate by language.

## Agent skills

### Issue tracker

Use GitHub Issues for accepted work. Review external PRs separately. See [tracker](docs/agents/issue-tracker.md).

### Triage labels

Use the five canonical roles in [triage labels](docs/agents/triage-labels.md).

### Domain docs

One shared context covers the app and SSH helper. See [domain docs](docs/agents/domain.md).
