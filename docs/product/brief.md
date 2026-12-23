# Feature or bug brief

- Who is affected and what action are they taking?
- What is visible now? Give a minimal synthetic reproduction.
- What should change on screen? What stays out of scope?
- Which paths are affected — local, SSH, language, permissions, previous versions?
- Which test fails first? Which observation proves the fix?
- How can the change be reversed safely?

## Example

When inspecting a tool that ran a shell command, the user must see both the outer call and shell result in the same step. Filtering Tools must keep the outer call. Returning to Follow latest must clear the filter and show the latest command. Verify each language at 250 pt. Do not execute recorded commands during replay.
