# Perch roadmap

This is a local planning list. GitHub numbers are assigned only after publication. See the [baseline](docs/architecture/audit.md) for evidence and the [brief](docs/product/brief.md) for new work.

| Order | Work | Acceptance | State |
| --- | --- | --- | --- |
| 1 | Reproduce mixed activity | One synthetic turn through local and SSH paths, both language previews, no private fields | Implemented locally |
| 2 | Check release consistency | Reject a mismatched tag or either stale change log before packaging | Implemented locally |
| 3 | Verify the actual inspection flow | Filter, select input and output, expand waits, pin and resume on a narrow panel. Check [interactive scenarios](docs/testing/acceptance.md). | Verified in isolated UI with synthetic data |
| 4 | Exercise a real SSH connector call | In an approved test conversation, verify tool I/O, isolation on switch, live shell timing and reconnect without duplicates | Tool I/O, live timing and fresh SSH replay verified. Foreground chat switching still open. |
| 5 | Stress overlapping calls | Interleave two workflows and an unrelated wait. Preserve separate IDs and results. Measure a 3,200-entry redraw before optimizing. | Planned |
| 6 | Decide how to publish previews | Compare main and tag-only releases, document the choice and verify a nonpublishing build | Maintainer decision |

Keep feature work separate from release changes. Revisit priority after the interactive checks.
