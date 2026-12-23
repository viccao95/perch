# Preserve transcript IDs during relay matching

Local and SSH adapters use the same relay merge. The transcript ID remains the reference for Skill evidence and tool relationships. A relay ID can be attached as an alias. A pin holds a single masked snapshot during the gap between a live command and history. An alias takes precedence over command, turn and time matching.

A new durable identifier would require changes to both hooks. Matching remains best effort for simultaneous identical commands because existing records lack that shared identifier. Prefer the original history order when timestamps are missing. Scope view state to the selected conversation.
