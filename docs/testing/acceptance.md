# Acceptance checks

Run from the repository root on an Apple Silicon Mac with Xcode command line tools and Python 3. Record the version, scenario, observation and any skipped steps.

## Reproducible checks

1. Run `bash Tests/verify.sh`. A synthetic turn passes through the local parser and the SSH helper using a temporary workspace. Both must produce the same ordered IDs, kinds, names, inputs and outputs. The Swift test checks the seven-call batch, its wait and the absence of fixture secrets.
2. Run `bash Tests/render-activity.sh` in a macOS graphical session. It renders CommandTimeline with synthetic data in a transparent test window. Mouse events are dispatched only inside the test process. Inspect both sets of PNGs under build/acceptance. Rendering alone cannot validate layout.
3. Check both images against the table. Record mismatches. The fixture text “12 tests passed” is sample output.

| Visible at 250 pt | Expected |
| --- | --- |
| Filter counts | 15 total, 2 terminals, 7 MCP, 3 tools, 1 skill, 1 file, 1 agent |
| Tree | Timeline shows skill, cat, file, agent, MCP ×7 and Swift tests. Developer also includes both exec rows and the CI group |
| Detail | Shell exit 0 and “12 tests passed” |
| Language | English dark and Simplified Chinese light, matching controls in each |

### Interaction snapshots

For both languages inspect the suffixes below. Coordinates target a 250 × 680 pt test window. If system controls move, inspect the screenshots before changing the tap coordinates.

- `-flow` shows the request and a shell result containing “Compiling Orbit…” while the recorded model return contains only “12 tests passed”. One media part is omitted.
- `-tools` and `-input` show exec and wait, then the exec input containing swift test.
- `-mcp` shows seven distinct calls, with the last result completed and individual IDs on expanded rows.
- `-pinned` keeps job-3 and its queued result after job-7 and another command arrive.
- `-follow` returns to All, selects echo next and shows next.

- `-long` ends at command 32 and output line 40. In `-held`, appending eight more entries must leave the selected earlier command in view. In `-resumed`, command 40 and its last output line are visible.
- In Flow, check numbered markers and the connecting line. Read each repeated query from oldest to newest.

## Interactive checks when affected

| Scenario | Observe |
| --- | --- |
| Filter and inspect | Select Tools, inspect exec input and output, then MCP. Expand ×7 and inspect the seven distinct IDs and the intervening wait. |
| Pin and resume | Pin a prior result, let a newer call arrive, then choose Follow latest. The pin stays stable until resume. Search and filters clear on resume. |
| Route changes | Switch between authorized local and SSH test conversations, including two threads in one folder. Files, Git and timeline must follow the chosen thread without stale output. Return to the original thread. |
| Live relay | In an authorized disposable session run `printf 'first\\n'; sleep 4; printf 'last\\n'`. Observe the first marker while running and the second before or at completion. Count one completed shell call. Repeat on the remote host when applicable. |
| Fallback | With no listener, check the normal command result still appears when recorded. Do not disable a user's hook just for this check. |
| Upgrade | Compare workspace selection, signing requirement, Accessibility and window tracking before and after. Check moving the window and switching to another app. |

Fixture replay covers transport and interpretation. Offscreen rendering covers initial appearance. Neither proves live SSH timing, interactive behavior or permission retention. Report each independently.

Check both -skill previews for one node with a delegated request, context injection, one read and a returned header. Confirm later events are labeled as temporal only.

Inspect -live for the active operation and partial output. Toggle to -developer for the raw wrapper and terminal rows. Switching back must restore the chronological projection. Confirm the header still tracks newer activity in -held.

For 0.7.1 inspect both the default and alternate appearances for each language. In -completion the later echo appears above the pinned completion detail. In MCP, a batch of seven still expands to eight children including the wait. Use a real live command with a distinct second command to check pin transfer, then resume and confirm the second output. Never send a test prompt without permission.

For 0.8, check the counts in Developer. Timeline opens details inline. On each host, expand a turn with two child threads, check distinct commands, intermediate output and latest replies. Verify Developer still exposes the individual calls. Restore Timeline and the original chat.

For 0.9, compare the notice, evidence, fixed and recovered snapshots at 250 pt. A second failed command links to its own shell output and the recorded return. After a successful retry the notice clears and the pinned failure stays visible until Follow latest. Check an unrelated event cannot displace an active risk. Use only synthetic markers for live checks.

For 0.10, compare the same fixture in active and completed states. Check the three shortcuts, seven calls for GitHub, one named child, the final command result and two commands. Starting an empty turn must clear the prior summary. Unknown, interrupted and failed states cannot imply success.

For 0.11, check both languages and appearances at 250 pt. In -repeat, five identical MCP results show a blue hint. In -mcp-failed, two consecutive failures show an orange warning. Clicking it must pin query-5 with the timeout in -mcp-evidence. In -quiet, the live command has unchanged visible output. In -progress, new text clears the hint. The renderer uses one second in place of five minutes. This checks presentation, not real elapsed time or SSH transport.

For 0.12 compare -stale, -checks, -history, -retested and -raw12 at 250 pt. A second edit after a passing retry must flag the latest edit. Selecting Tests must pin the previous result. A fresh pass updates the headline while leaving that pin intact. Check Follow latest, developer mode and the original failure link. Repeat with a disposable test on each approved host. Keep the test command and directory unchanged and remove only the temporary files created for that run.

For 0.13, inspect -compact, -expanded, -read-pin, -read-follow, -window and -earlier at 250 pt. The four reads and three status checks form two rows. The failed read stays separate. Confirm an individual input/output survives selection and the next 240 records load on request. Exercise the same behavior on each approved host.

Run `bash Tests/render-activity.sh --benchmark` separately from other builds. This measures seven synchronous SwiftUI root updates through layout and display in a transparent 250 × 680 window. Compare medians with the same harness, machine and compiler settings. Each run changes the newest ID in 3,200 records across 40 turns or a single turn. This excludes log parsing, SSH latency and subsequent asynchronous drawing.

### First run and updates

Run `bash Tests/verify.sh --release`, then `bash Tests/render-activity.sh`, `bash Tests/render-activity.sh --tokens`, `bash Tests/render-activity.sh --workspace` and `swift Tests/MakeDemo.swift`. Inspect both setup windows. Check all five frames of each GIF for repository counts, the edit button, the Edit/Diff switch, the upload destination and the copy action. Check retry progress, the tool rail, timeline, quota, token comparison and cache analysis. Confirm the guide can be skipped and reopened without asking for Accessibility or changing SSH. With an existing profile, compare its saved settings before and after installation and verify the running process has window access.

On disposable signed copies only, run `build/UpdateTests /scratch/Perch.app build/Perch-1.0.0-arm64.dmg /scratch/wrong.app` with 0.13.0 as the first app and a differently signed 1.0.0 as the last. This swaps and restores the first copy. Separately check the public endpoint and the manual fallback. Never use personal transcripts in demo assets.

### Local installer

Run `bash Tests/install-smoke.sh` only with permission for a disposable keychain and test app in Trash. On an Apple Silicon Mac the script builds twice with an isolated home and explicit test keychain. Check refusal of an exchanged target and wrong signer, repeat upgrade, uninstall cancellation, and pin preservation after uninstall. Never use the user's active install for uninstall tests.

For an authorized real upgrade, compare signing requirements, workspace configuration, relay script and SSH settings before and after. Set `PERCH_CHECK_STARTUP=1` for the installer, pass the existing absolute app path with `--app`, and require diagnostics from the new PID. Verify Accessibility and the Codex window observer. Keep the backup at its printed path and restore it on regression.
