# Perch domain guide

| Term | Meaning and ownership |
| --- | --- |
| Conversation | The Codex thread being followed or explicitly selected. A working directory alone cannot identify it. Window observations and routing live in App.swift, Dock.swift and Developer.swift. |
| Workspace | Local root or SSH host and remote root. A workspace may contain several repositories. Repository.swift and Workspace.swift handle project boundaries. |
| Turn and step | One user request and the progress messages within it. Core.swift assigns events to a trace. Preserve explicit event IDs and timestamps. |
| Activity | One observed command, tool call, MCP call, file event, subagent event or skill file read. An outer exec and a shell command are distinct. A skill read cannot prove completion. |
| Batch | A visual grouping of matching MCP calls in one step. Keep individual IDs, outputs and intervening waits. Waits do not increment the query count. |
| Live output | Bytes delivered during command execution by an optional relay. Completed history and MCP results can arrive later. |
| Following | Conversation tracking selects the thread. Follow latest selects an activity within it. Pinning output affects only the latter. |
| Risk | An advisory classification independent of execution status. Never treat a warning as enforcement. |

## Data paths

- Local session → Core.swift Log → feed and optional live records → Sidebar.swift CommandTimeline.
- SSH session → bridge.py ActivityTail and optional relay packets → Developer.swift → Log and Entry.mergeRemote → CommandTimeline.
- Activity.swift classifies and masks details. ActivityViews.swift presents filters and input or output. Search and copy must respect masking.
- The interactive terminal in Shell.swift executes user input. The activity timeline observes Codex. Replaying a record must never run its contents.

See [baseline](docs/architecture/audit.md), [decision 0001](docs/decisions/0001-activity.md) and [roadmap](ROADMAP.md).

A Skill node groups evidence by turn and name. Requests, injected instructions, matching SKILL.md headers from successful reads, and matching returned headers are separate observations. Catalog presence and downstream activity never imply execution.

Timeline and Developer mode use the same masked activity feed. The overview follows current work independently of the pinned detail. Filtering and search use the underlying events. Presentation titles describe observed operations, never intentions or inferred success.

In Flow, a subtask group links one parent turn to its observed child thread IDs. Its counts describe that turn. Opening a child shows that thread’s current state and latest public reply, which may reflect a later interaction.

Flow summarizes the newest recorded turn independently of timeline selection. Count nonzero shell exits for the same visible command and directory since the most recent zero exit. Exclude redacted commands. A missing error line is a literal text comparison with a recorded tool return observed in the same interval. Never infer what the model understood or that user intervention is mandatory.

Verification reads retained events from one turn in order. A recorded edit makes earlier checks historical. A retry matches the same test command and working directory. The result describes the observed command only. A missing build or commit record cannot establish that the action never happened. Pinning evidence does not freeze the current verdict.

Compact Timeline initially projects 240 recent records. The full retained feed remains authoritative for verification, search, filters and Developer. Expand the window for pins, live records and exceptions in the boundary turn. Only adjacent compatible reads or identical allowlisted checks in the same turn, step and directory fold together. Expanding a group must retain every original command ID.
