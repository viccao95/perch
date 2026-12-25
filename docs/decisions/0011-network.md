# 0011 · Inspect local network routes while the panel is open

The selected Clash policy can change while existing OpenAI connections stay on an older route. Show both, and label domain matches as OpenAI connections. A domain cannot establish the originating application, account availability or model health.

Read only connections and proxies from the current user's Clash Verge Unix socket. The Codex 路由 selector is optional. Use the existing health history in place of probing or changing nodes. Ignore other controller transports to avoid handling credentials. A missing controller is distinct from zero active connections.

Sample every five seconds while open. Keep only per-connection counters, grouped totals and route summaries in memory. Short connections can be missed. A failed sample clears the baseline. Closing the panel ends collection. SSH views describe the Mac too. No remote helper changes are needed.

## 1.4 · Estimate health for the selected Flow

Reuse the incremental token reader on each host. The helper returns at most 30 minute summaries of structured response and transport events, without text. Avoid an additional SSH connection, active probes or a network log. The history describes the current conversation. It cannot measure packet loss or guarantee the service is available. Silent commands and tool failures do not imply a network outage.

An observation within five minutes is required. A response after the last known interruption contributes 40 points. Stability starts at 30 and loses 10 per explicit transport incident within 30 minute buckets. Only on the Mac, a selected node test within three minutes adds up to 20 (300, 700 and 1200 ms steps), and a healthy fallback adds 10. Unknown factors are omitted and the remaining points normalized to 100. The ring uses the last fresh sample when closed. Traffic collection stays limited to the open local panel. SSH scores exclude all Mac route evidence.

## 1.4.1 · Optional local enhancements

The Mac path monitor detects an unavailable network without a probe. A satisfied path alone never demonstrates a successful request. A lack of proxy data is normal. Show coverage as the sum of available scoring weights, not a probability. Session-only coverage is 70%. Availability of a fresh selected-node check contributes 20% and fallback evidence contributes 10%.

Infer the outer group from observed OpenAI chains and resolve its current selection with cycle detection. Ambiguous, absent and unsupported groups contribute no points. A manual choice is local to Perch and never changes the proxy. Direct routes do not imply a fallback. If no group is observed, keep showing the actual connections.

The default socket is the per-user Clash Verge socket. Users can disable inspection or explicitly supply a user-owned Mihomo Unix socket. Never discover arbitrary ports or read controller tokens. Remote scoring always excludes the Mac path and proxy. The read-only policy and foreground sampling limits still apply.

## 1.4.3 · Independent session evidence

A live test displays a short-lived status line. It never selects a conversation, replaces the activity list or stops either reader. Network health uses the selected thread's activity tail and optional read-only Codex diagnostic timestamps. The Mac runs the bundled bridge in local health mode. SSH includes numeric snapshots in the existing activity stream. Both paths use the same classifier without starting a tokenizer or opening another SSH connection.

Only the selected thread's response stream errors and subsequent stream activity affect its score. Within each minute the largest of the transcript, socket failure and retry counts avoids counting the same incident across sources. This is an estimate. The recent tail is bounded to 4 MiB at attachment and 2,000 diagnostic timestamps. The Mac separately reports desktop notification interruptions from recent daily logs. These do not affect session scores. A missing diagnostics database leaves transcript scoring available. An unreadable transcript is a read error, and an idle session has no score. Both can still display a recent route measurement.

## 1.4.4 · Background session sampling

The app requests a numeric sample from its local reader or the existing SSH stream even when Flow is hidden. Active and idle intervals are 5 and 60 seconds, or 10 and 300 seconds while locked. Sleep suspends timers. Keep minute counts in memory for up to 24 hours per session, with at most 32 sessions. Proxy inspection stays foreground only.

An unresolved local stream interruption permits one ephemeral HEAD request to chatgpt.com every 15 seconds for up to five minutes. Stop after an HTTP response or renewed session activity. A response only indicates transport reachability. No redirects, cookies, model requests, proxy changes or remote probes. Users can disable sampling, locked sampling or probes in Details.

## 1.5.0 · Opt-in route recovery

A domain rule includes browsers. Do not write to shared policies. Limit control to the default user-owned Verge socket, rule mode, a dedicated Perch Codex selector, exact Codex executable paths AND chatgpt.com or openai.com AND TCP port 443, and require a recorded hit. No wildcard or domain-only fallback. Its first member is the original Codex 路由 with Codex 美国优先 selected. Probe only independent Perch CC NNN node copies. Re-read the rules and selection before PUT. The controller offers no atomic compare-and-set. Never terminate existing connections or replay commands.

After enabling, require three distinct transport events in 90 seconds for the active local turn. Classify bounded WebSocket errors locally, pass only timestamps and avoid adding overlapping streams. Check the primary twice against a public static endpoint. Failures or delays of at least 1800 ms allow a verified alternative, US first. Keep selection ownership across restarts, yield to manual changes and wait 300 seconds after switching before a new switch. Start checking for return after 90 seconds without a reply or 300 seconds with a reply. Require two successful checks below 1800 ms before automatic return. Disabling requests restoration when the local controller is reachable and ownership still matches.

An HTTP probe cannot prove stream health. Static checks that stay fast can prevent failover. Unsupported process detection leaves the switch unavailable. A separate loopback listener is used for integration testing only and is not accepted as production evidence.
