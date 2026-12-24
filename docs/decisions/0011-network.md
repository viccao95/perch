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
