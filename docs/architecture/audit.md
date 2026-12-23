# Perch engineering baseline

Scope is the local 0.5.1 working tree before process changes, including the uncommitted activity work. This review did not deploy the app or change remote machines.

## What the checks establish

The original Swift suites pass in English and Simplified Chinese where localized. Seven Python tests pass. They cover parsing, grouping, selection, risk, workspace boundaries and relay activation. A passing parser test cannot establish what a person sees in a 250 pt pane. The previous preview generator lived under ignored build output.

| Priority | Evidence | Next acceptance check |
| --- | --- | --- |
| P0 | The release job in `.github/workflows/macos.yml` can publish on main. The plist says 0.5.1, both change logs start at 0.4.3. | Before pushing a new version, compare both notes to the plist, inspect the intended tag and check the exact release artifact. Decide separately whether to move to tag-only release. |
| P0 | `Sources/App.swift` startup diagnostics count feed entries. `Sources/Sidebar.swift` applies search, filters, disclosure and focus later. | Replay mixed events through the real timeline view in both locales. Verify visible rows and selected detail. |
| P1 | `Log.toolEvent` and `public_activity` maintain separate tool allowlists. SSH reads a bounded tail, so a return can arrive without its call. | Share one synthetic transcript across both paths. Compare matching calls and check that orphan outputs and private fields stay out. |
| P1 | `ActivityBatch.make` groups across a wait by adjacent step and argument hash. This cannot establish which operation was polled. | Exercise two simultaneous jobs and unrelated waits. Require independent call IDs and correct expandable children. |
| P2 | `TraceTurn.make` linearly searches turns and steps for every row. The selected log retains up to 3,200 entries. | Measure redraws on a large fixture before changing the collection types. |

## Complexity review

- Tests/run-swift.sh:L6,13,15: shrink: replace three repeated lists of five Swift files with one Bash array. Keep the independent executables.
- Tests/run-swift.sh:L16-17: shrink: move both activity runs inside the existing language loop after compiling the test once.

net: -0 lines possible.

## Follow-up

The shared fixture, offscreen renderer, localized notes and version gate address the first two findings locally. The SSH fixture covers one bounded replay. Interactive behavior, concurrent jobs and real SSH still need their own evidence. See [roadmap](../../ROADMAP.md).
