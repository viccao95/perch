# 0001 — Shared activity interpretation

Status — accepted for the 0.5.1 baseline.

Local and SSH sessions can record an outer tool call, a nested command and separate results. Maintaining two independent UI parsers risks different grouping or exposing private data.

Keep the remote helper responsible for workspace checks, field selection and bounded transport. Interpret the permitted records in the shared Swift log. Preserve distinct call IDs. Drop unmatched tool outputs. Mask before presentation, search and copy.

A complete transcript transfer would simplify parsing but disclose unnecessary records. A separate remote UI model would duplicate grouping rules. Bounded transport may omit old results. Never infer success from a missing result.

Verify with Tests/activity_fixture.py and Tests/Activities.swift. Live relay timing requires separate evidence.
