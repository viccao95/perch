# Perch release notes

[简体中文](CHANGELOG.zh-CN.md) · [Setup and usage](README.md)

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
