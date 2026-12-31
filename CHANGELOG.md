# Perch release notes

[简体中文](CHANGELOG.zh-CN.md) · [Setup and usage](README.md)

## 1.8.3 · Source release

Open a file from a Git diff and switch between editing and saved changes on Mac or SSH. Drop files or folders on the sidebar header to upload to a configurable SSH folder. Confirm before transfer and copy the resulting paths. Existing names are never overwritten.

### Repository discovery included from 1.8.2

Git verifies local and SSH worktree roots before listing them. Empty or broken Git markers no longer hide nested repositories. Multiple repositories open as compact rows with individual branches and change counts.

## 1.8.1-rc.1 · Source prerelease

Since 1.4.2, Flow brings skills, MCP calls, subtasks and test results into one overview. Developer mode retains the full timeline. Local and SSH chats can reuse in-memory token counts. Network recovery requires separate setup and is off by default.

Extract the tagged source, inspect it and run Install.command. The app reports 1.8.1 (build 46). This release has no notarized binary. Keep your existing path and signing identity when upgrading.

**Known limitations** · Short local chats can still show periodic CPU spikes. Opening a long thread can use substantial memory. Background sampling continues while the sidebar is hidden. Feedback on switching delays, test retries and idle power use is welcome.

### Long chat performance

Skip inline image data when decoding large Token records locally and over SSH. Wait for the active chat before reading local history in automatic mode. In an idle local Flow, check the chat file before refreshing Git and the session list. Other named chats catch up when selected. Updates to those lists may take about ten seconds while Flow is open.

## 1.8.0 · Faster session switching and background efficiency

Resume token estimates on local and SSH chats from bounded in-memory checkpoints. Reuse recent activity, update live output on relay writes and slow background polling. Network monitoring keeps its own schedule.

## 1.7.1 · Flow results and recent activity

Follow test retries through cleanup commands. See requested skills, per-operation MCP counts and recent steps with live output. Flow recognizes simple environment assignments and absolute test runner paths.

## 1.7.0 · First-turn tracking and Flow overview

Flow groups skills, tool calls, subtasks and test outcomes above expandable steps. Developer mode keeps the detailed timeline. Long histories show a sync state while loading.

## 1.6.1 · Chat matching and execution errors

- Look up the selected SSH chat by ID within its workspace. Show lookup failures, keep retrying with backoff and offer a manual retry.
- Flow flags a missing Codex execution host as a failed tool call. Open the alert to see the original error.

## 1.6.0 · Flow at a glance

- See the latest skill, MCP operation and subtask for the turn. Open a row for evidence or use the menu for more items. Collapse the summary for more space.
- Show up to three recent cases from recognized Swift and verbose Python unittest output. Retry labels require a matching failure. Local and SSH views share the same rules. Developer mode remains available.

## 1.5.0 · Opt-in Codex route recovery

- After repeated local transport errors, verify the affected route and try US backups first. Only a verified, process-scoped Perch Codex selector can change. Shared groups and SSH are excluded. A healthy primary is checked twice before returning to the original policy.

## 1.4.4 · Background network monitoring

- Monitor the selected session while the sidebar is hidden or the Mac is locked and awake. View up to 24 hours of in-memory interruption counts. Optional anonymous HTTPS checks run only after local stream interruptions.

## 1.4.3 · Keep Flow attached during live tests

- Live tests show temporary progress and preserve the selected chat. Network health follows the session independently of Token analysis, shows recent stream retries and separates desktop push interruptions from model errors. Route latency stays visible while waiting for activity. Local helpers fall back to Command Line Tools Python.

## 1.4.2 · Usage refresh recovery

- Retry temporary failures after 10, 30 and 60 seconds. Automatic mode also refreshes when the Mac reconnects. The usage popover has a refresh button and keeps the last successful reading during outages.

## 1.4.1 · Optional network insights

- Show score coverage and system connectivity. Detect active proxy groups without fixed names. Add an optional Mihomo Unix socket and a session-only mode. Check SwiftUI support before signing. Recognize user-installed Codex apps and avoid GitLab links on unknown hosts.

## 1.4.0 · Codex network health

- Flow shows an estimated score, 30 minutes of response history and a breakdown. SSH uses remote session evidence only. Missing or stale evidence is left unscored.

## 1.3.0 · Mac network

- Open the network icon beside usage to compare active OpenAI routes with the current Codex policy and last Clash Verge checks. Proxy traffic estimates run only while open.

## 1.2.2 · Token usage recovery

- Flow and cycle totals try the Command Line Tools Python when the system launcher fails. Flow identifies local Python, remote Python and SSH errors and offers a retry.

## 1.2.1 · Distinguish empty searches from errors

- Flow shows a gray **No match** label when it can attribute exit code 1 to `grep`, `egrep`, `fgrep`, `git grep` or `rg`. The details retain the original exit code.
- Searches with no matches no longer count as failures, appear in failure navigation or trigger repeated failure alerts.
- Invalid patterns (exit 2) and commands such as `false` (exit 1) still appear in red. Flow also keeps the failure warning for commands such as `build && grep pattern file`, where the first step could have stopped the search from running.

## 1.2.0 · Flow sidebar

Show tools on demand. Open quota, session usage and Git from the footer. Jump to the previous failure during a retry and see progress when Swift reports a test index.

## 1.1.3 · Cache gap analysis

Open the cache comparison to rank turns by their contribution to the session gap and inspect opening request intervals. GPT-5.6 and later use an optimistic 12-hour reuse window.

## 1.1.2 · Compare cache usage

- Compare recorded and estimated cache hit rates for a turn or session. See the percentage-point difference and the gap in uncached input.
- Perch estimates reuse of visible input prefixes on the transcript host. The local quota window continues to show recorded usage only.

## 1.1.1 · Input cache and tokenizers

- Inspect recorded cached and uncached input per turn, session and local quota window. Missing cache data stays unknown.
- Select o200k or cl100k automatically by model or override the vocabulary in Settings. Unmapped models show an o200k fallback. Local estimates cannot determine server cache hits.

## 1.1.0 · Token comparison

- Compare Codex usage with an independent Perch estimate for the current session and individual turns in Flow. Open either row for input, output, the difference and turns without tool calls.
- Local and SSH readers count visible text on the host that owns the transcript. Estimates include repeated context and may differ from billing records.

## 1.0.0-rc.3 · Swift build compatibility

- Split the Flow view into smaller SwiftUI expressions to fix a compiler type-checking timeout. If RC2 failed to build, run the installer from the RC3 source folder.
- Keep the RC2 installer, local signing identity and in-place upgrade workflow.

## 1.0.0-rc.2 · Local installation

- Double-click Install.command or run `bash install.sh` from a trusted checkout. Creating a local signing identity requires consent.
- Upgrades check the signer before quitting and keep the previous app. Uninstall moves the verified app to Trash and retains preferences, identity and backups.

## 1.0.0-rc.1 · Source preview

- Build from the tagged source. This candidate does not include a notarized installer.
- Flow brings skills, MCP calls, subtasks and commands together. Expand grouped reads, jump to failures and check whether the last edit was tested.
- Choose a folder, review optional Accessibility and SSH access, and open Flow from one setup window.
- Check for stable releases daily or on demand. Installation requires confirmation, a matching digest and the same signing certificate. Keep a backup and fall back to the release page when verification fails.

## 0.13.0 · Preview changes

- Expand consecutive single-file reads and repeated read-only checks in Timeline. Each child retains its command, output and ID. Developer mode keeps the terminal calls separate.
- Timeline initially loads the newest 240 records, extending the window for live and pinned items. Load earlier activity from the top. Search, filters and turn summaries use the full retained feed.

## 0.12.0 · Preview changes

- Open the Flow verdict to inspect edits, tests, builds and Git commits. Select a check to pin its evidence and browse the history. Follow latest resumes live updates.
- A recorded edit after a test marks the result as historical. Retry detection matches the test command and working directory within one turn. Only recognized commands and retained file events are covered.

## 0.11.0 · Preview changes

- Inspect two consecutive MCP failures or five identical recorded results for the same query. A live terminal hint appears after five minutes without a visible output change.

## 0.10.1 · Preview changes

- Select a failed turn summary to jump to the most recent failure, then use the arrows to inspect other failures in that turn.

## 0.10.0 · Preview changes

- See the current action, Skill evidence, MCP sources and child agents together. At turn end, inspect recorded command, change and failure counts without losing pinned details.

## 0.9.0 · Preview changes

- Inspect current work above the timeline. Jump from a warning to the command and compare its output with the recorded tool return. Repeated nonzero exits clear on a successful rerun of the same command in the same directory.

## 0.8.0 · Preview changes

- Expand subtasks in Flow to inspect each child’s status, terminal and reply. Open an activity inline or switch to Developer for the full event list.

## 0.7.1 · Preview changes

- Keep pinned live commands selected across completion and retain history IDs during remote merging.
- Reduce false skill requests from shell variables. Preserve waits within filtered MCP batches and search displayed action titles and sources.
- Index long timelines, read local transcripts in chunks and share SSH safety options. Add non-color selection and failure cues.

## 0.7.0 · Preview changes

Local and SSH sessions open in Timeline. The header shows the current action and tool even while inspecting a pinned result. Click Timeline at the top right for Developer mode with call names, timestamps and IDs. Click Developer to return. Perch remembers the selection.

Timeline folds returned exec wrappers linked to shell commands. Open Flow to inspect the request and return. Search and filters include the underlying records.

## 0.6.0 · Preview changes

- Follow a skill across an explicit request, context injection and file reads on local and SSH sessions. Shell commands remain visible separately.
- Inspect masked instructions, check for a skill header in the tool return and browse later events in the same turn. Timing alone cannot establish skill execution.

## 0.5.4 · Preview changes

- Read activity from oldest to newest. New entries appear at the bottom. Pin an entry to inspect it, then choose Follow latest to resume scrolling.
- Flow connects Model Request, Execution Steps and Returned to Model with a numbered line. Missing or pending results are labeled.

## 0.5.3 · Preview changes

- Select Flow to inspect a model request, activity observed during it and the recorded tool return. Compare shell output with what the tool sent back.
- Calls and returns are paired by ID. Concurrent events with ambiguous timing remain separate. The inspector flags omitted media and truncated text.

## 0.5.2 · Preview changes

- Show the original shell command for recognized Perch hooks, including the older SSH relay. Keep unfamiliar command lines intact.
- Prefer completed relay records when a second identical command is still running. This helps preserve the live row during history refresh.

## 0.5.1 · Preview changes

- Inspect recorded tool inputs and results alongside terminal commands. Filter by type, including MCP, skill file reads, file changes and subagent events.
- Expand repeated MCP queries to see individual results. An intervening wait remains visible without increasing the query count.
- SSH activity uses a bounded history window. Results depend on what Codex recorded. Review masked details before sharing.

## 0.4.3 · Preview

Changes since the 0.2.1 preview for Apple Silicon Macs running macOS 14 or later.

- **Git** discovers repositories up to two levels below a workspace. Open GitHub pull requests, Actions, issues and branches, or GitLab merge requests and pipelines, in your browser.
- **Activity** groups commands by conversation turn and step. Pin a call to inspect its output, then use **Follow latest** to resume live tracking.
- **Risk indicators** highlight commands such as force pushes and recursive deletions. A triangle marks a potential risk even if a command succeeded. The warnings do not block execution.
- **Menu bar** shows the lowest remaining Codex usage percentage and reset times for the local account. Automatic refresh is optional.
- **Language** supports English and Simplified Chinese. Restart after changing the language.
- **Local builds** can reuse a signing identity to preserve Accessibility access across updates.

### Upgrading

Quit Perch before replacing it. Keep the app at the same path if a local relay hook references it. Release downloads use ad hoc signing and are not notarized. Installing one over a locally signed build may require fresh Accessibility approval. To retain a locally configured signing identity, [build from source](README.md#build-from-source).

Read the [hook approval and privacy notes](README.md#live-output-is-optional) before enabling live output. Existing SSH settings are stored on your Mac.
