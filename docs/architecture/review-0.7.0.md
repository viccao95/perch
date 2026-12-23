# Perch 0.7.0 working tree review

Baseline commit `033d764` (0.4.3) through the local 0.7.0 tree, including untracked source and tests. There is no separate 0.6.0 commit here. Findings may predate 0.7.0. The reference is the accepted Timeline and Developer design, [acceptance scenarios](../testing/acceptance.md), [sidebar checks](../design/sidebar.md) and [presentation decision](../decisions/0003-activity-presentation.md). No application fixes are included.

## Standards

1. **Reproduced — MCP batch composition.** The shared fixture yields seven matching calls and eight expanded children. Filtering before grouping in `Sidebar.swift:287–290` yields seven children and loses the wait. The Batch rule in CONTEXT.md requires retaining intervening waits without counting them. Check filtered and unfiltered results on both transports.
2. **Static — non-color cues.** In `ActivityViews.swift:296–326`, Developer mode represents failure in collapsed batches with icon color alone, and automatic selection depends on highlighting. The sidebar checks require distinct non-color cues. Verify a failed batch and selected item in grayscale.
3. **Reproduced — ambiguous operation.** `Activity.swift:249–259` labels `swift test --help` as running tests. Preserve ambiguous commands as masked text under decision 0003. Test help, dry runs, version flags and a real test invocation separately.
4. **Coverage gap — appearance.** `Tests/RenderActivity.swift` pairs English with dark appearance and Chinese with light. Exercise both appearances per language at 250 pt before claiming all four combinations.

## Spec

1. **Static risk with a reproduced state transition — pin lifetime.** The acceptance requirement is a stable pin until resume. A live PID disappears in `App.swift:94–105` and `Core.swift:89–90` clears the pin when given the empty snapshot. The actual SwiftUI scheduling race has not been reproduced on screen. Remote merge changes the original ID at `Activity.swift:191`, while `ActivityViews.swift:131–132` excludes skill reads by original ID. Replay live → overlapping history → completed with two identical commands. Expect one terminal row per execution, the same pinned output, and no duplicate skill read in later events.
2. **Reproduced — MCP inspection.** The missing wait also violates the Filter and inspect scenario above.
3. **Partial — progress.** The approved Timeline prototype includes passing test counts and whole-turn progress. `ActivityViews.swift:259–278` shows the current action and elapsed time. Only show counts supplied by reliable output. Keep the raw result available.
4. **Reproduced — title search.** `Core.swift:111` omits displayed titles and subtitles. Searching for the visible English title in the help-command example returns zero rows. Check translated text alongside raw command search.

Four standards findings, led by the lost wait. Four spec findings, led by the risk of losing the pin. The MCP finding overlaps.

## Additional evidence

- **Skill precision.** A synthetic UserMessage containing `echo $path $file` creates two requested skills via `Skills.swift:28–34,55–59`. Distinguish unverified tokens from catalog matches, injected instructions and read evidence. Keep delegated requests working when the catalog is unavailable.
- **Performance.** Seven iterations with the project's default unoptimized Swift compiler settings, synthetic rows, no text query. Median time for projection, grouping and ID filtering at 3,200 rows was 10.38 ms for 64 turns, 32.28 ms for 320 turns and 277.60 ms for 3,200 turns. This excludes rendering, parsing and SSH. Repeat with a release build before setting a UI budget. `Core.swift:114–119` scans accumulated turns per row. Benchmark ordered arrays with a lookup table before considering caching.
- **Memory and history.** `Core.swift:229–235` reads all bytes since the offset before retaining a bounded number of entries. `bridge.py:310–325` starts from a bounded tail. Test a large initial transcript, a partial line and a truncated file. Peak memory has not been measured.
- **Privacy.** The SSH reader checks the workspace, session path, owner and file type in `bridge.py:299–308`. Preserve those checks. Diagnostic mode writes directory and repository names in `Developer.swift:317–322`. Prefer counts and match booleans. No evidence of external disclosure was collected. This review used synthetic inputs only.
- **Rollback.** Keep the same signed bundle path, accessible prior version and unchanged workspace. This review did not install, publish, restart, change hooks or run live SSH commands.

## Ponytail audit

- shrink — `Sources/Sidebar.swift:290–292`. Select from the filtered rows directly for an empty query. For text queries, reuse the same match predicate before grouping and drop the second ID set and filter. Estimated net saving of two lines if the predicate moves into the existing filter.
- shrink — `Sources/ActivityViews.swift:37–38`. Use the selected entry as the single source of detail instead of passing both the entry and its detail. Only do this if optional handling stays equally clear. Estimated zero lines.
- shrink — `Sources/Developer.swift:34`, `Remote.swift:25`, `Docker.swift:36`, `Workbench.swift:23`, `Shell.swift:21`. Five SSH argument lists repeat transport policy. Reuse the common options when changing them next. Keep PTY selection, timeouts and host selection explicit. No new transport framework or dependency.

Estimated net: −2 lines, 0 dependencies. No simplification applied.

## Verification

The existing release verification suite passed. Additional synthetic probes ran separately and exposed cases outside that suite. They are acceptance examples for future failing regression tests. No real transcripts were recorded or committed.
