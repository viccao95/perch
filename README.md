<p align="center"><img src="Assets/Perch.png" width="80" alt="Perch"></p>
<h1 align="center">Perch</h1>
<p align="center"><strong>Everything you need, right beside Codex.</strong></p>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a> · <a href="https://viccao95.github.io/perch/">Website</a></p>

**Perch 1.8.3 · Source release**

Manage several Git repositories, edit files right from a diff and drag files or folders from Finder to an SSH host. Keep Codex activity and token usage in the same native macOS sidebar.

[Download v1.8.3 source ZIP](https://github.com/viccao95/perch/archive/refs/tags/v1.8.3.zip) · [Installation](#first-installation) · [Release notes](CHANGELOG.md) · [MIT](LICENSE) · [macOS CI](https://github.com/viccao95/perch/actions/workflows/macos.yml)

Apple Silicon · macOS 14+ · Xcode Command Line Tools · Build locally from source

<p align="center"><img src="Assets/en/demo.gif" width="800" alt="Orbit demo showing three Git repositories, a config diff, editing and a two-item SSH upload"></p>

*Perch components with fictional Orbit data. No live connection is used in this demo.*

### Multiple repositories · Which repo changed?

Open Git in a local or SSH workspace. Each repository shows its branch and change count. Expand orbit-api to review its changes without scrolling through orbit-web.

### Git diff editing · From a diff to the file

Select a changed text file and choose Edit file. Switch between Edit and Diff without losing your draft. Diff shows saved changes. Save explicitly to update the file on your Mac or SSH host.

### SSH uploads · From Finder to Codex

Drag files or folders onto the sidebar header. Check the destination for this host and confirm. Choose Copy path and paste the remote paths into Codex. Existing items are never overwritten.

### Lightweight IDE · Tweak a setting in place

Search the project, compare files in highlighted tabs and review the Git diff. Open a terminal or check Docker logs without leaving the sidebar.

### Workflow · Did the fix hold?

Flow brings skills, MCP requests, subagents and test outcomes together. Jump to the failed step or open Developer mode for the arguments and recorded tool returns. Live command output requires the optional relay.

### Tokens · Which turn used those tokens?

Go from session totals to individual turns. Compare Codex records with local estimates and find the turns with the largest cache gaps. Estimates use visible data and are unsuitable for billing. Return to a recent chat to resume counting from an in-memory checkpoint when available.

### Network health · Is Codex still responding?

Check 30 minutes of response history and see how much evidence supports the score. No proxy required. If a quota check times out, Perch keeps the last reading and retries after 10, 30 and 60 seconds in automatic mode.

**Let Codex work. Stay in control.**

**Before you try it** · Opening long chats can use substantial memory. Short chats can still show CPU spikes. The app displays 1.8.3 (build 48). Upgrade from source using your existing signer and app path.

## First installation

Use an Apple Silicon Mac with macOS 14 or later and Xcode Command Line Tools. If needed, run `xcode-select --install` and wait for it to finish. Build v1.8.3 locally. The ZIP contains no notarized installer.

1. Download and extract the ZIP above. Review the source and double-click **Install.command** in the extracted folder. Alternatively, run `bash install.sh` in that folder.
2. If you have no signing identity configured, verify the keychain path and enter `y` to create one. The installer imports the private key as non-exportable into your login keychain and saves the certificate fingerprint. Check that any signing request comes from `codesign`.
3. When the build finishes, Perch opens from `~/Applications/Perch.app`.

The installer needs no administrator privileges. It leaves system trust, Accessibility and hooks unchanged.

## Upgrade from an earlier version

Save your work and finish active terminal jobs. Extract the new source and use the installer in the **new folder**.

- **Default location** — Double-click **Install.command** again.
- **Custom location** — Run the command below with the absolute path of the existing app. Using the default path would create a second copy.
- **Ad hoc or missing pin** — The installer stops. For an ad hoc installation, quit and move the old app to a backup location before installing with a new identity. If you already used a fixed identity, restore its original fingerprint and keychain item.

```sh
bash install.sh --app "$HOME/Tools/Perch.app"
```

Keeping the same path and signer helps preserve Accessibility access. macOS may still request approval. To install without launching, quit the target first and add `--no-launch`.

### Uninstall

Disable any Codex hooks that point into the app. Run `bash uninstall.sh` with the same `--app` argument for a custom path. Confirm to move the verified app to Trash. Preferences, SSH settings, signing identity and backups remain. The script leaves hooks untouched.

## First steps

1. Look for the bird in the menu bar.
2. Open a Codex chat or choose a local folder. Click the menu bar bird → **Setup & Updates** to reopen the guide. Upgrades keep configured profiles.
3. Switch to Codex and open Flow to see the most recent turn.
4. For precise tracking, click **Open settings**, enable Perch under **Privacy & Security → Accessibility**, then return to the guide to check access. You can skip this and select projects manually. SSH and live forwarding are optional. Verify the project path before editing.

## Network health

Start with a local Codex conversation. No SSH account, Docker, proxy, Git hosting account or hook is required. Open Flow and click the ring in the footer. Recent recorded responses and stream interruptions provide an estimate. After five minutes without evidence, a dash replaces the score. Click the large ring for the breakdown. Coverage is the share of available scoring weights, not a success rate. A session alone covers 70%. Remote chats use their own records only.

On the Mac, **Details** shows system connectivity and optional proxy inspection. Perch reads a user-owned Clash Verge socket while the panel is open. You can disable it or provide your own Mihomo Unix socket under **Configure**. Choose a group if automatic detection is ambiguous. Inspection alone does not change nodes. Use only a trusted controller. Other clients work in session-only mode. No TCP controller, password or subscription is needed.

**Automatic route recovery is off by default.** On the Mac, it can switch a dedicated Codex group and return to its primary route only with a compatible Mihomo setup and verified process rules. Other configurations and SSH sessions support monitoring only. [Requirements](docs/decisions/0011-network.md)

## Reading the usage numbers

The footer shows the lowest remaining percentage across the quota windows Codex reports. Cycle totals cover available records on this Mac. Session totals follow the selected chat, including chats on an SSH host.

Turn and session details compare Codex records with an independent Perch estimate. The reader runs beside the log, selects an offline vocabulary by model and checks for repeated visible input prefixes. Cached tokens are part of input. A dash means data is unavailable. Hidden context, compaction and actual cache lifetimes can all affect the estimate. Do not use it to calculate billing. [How the estimates work](docs/decisions/0010-token-usage.md)

## Updates and recovery

The stable channel skips prereleases and source commits. For source-only releases like v1.8.3, the update button opens GitHub. Download the source ZIP and run Install.command from the extracted folder. Perch checks GitHub for a public stable release daily by default. The request excludes chats, files and SSH settings. Turn off daily checks or click **Check now** at any time. If offline or rate limited, retry later or visit Releases.

Confirm before downloading. Perch verifies the version, SHA-256 digest, bundle ID and signing certificate. Save drafts and finish terminal jobs first. If verification fails or the signer differs, only the release page is offered. Public ad hoc builds require manual updates. For locally signed builds, keep the same certificate and path to preserve Accessibility access.

An in-place upgrade keeps `Previous.app` in a hidden `.Perch-backup-…` folder beside the app. To revert, quit Perch, move the new app aside and restore the backup as `Perch.app` at the original path.

## GitHub and GitLab

Open Git to see repositories in the current workspace, including repositories up to two folders below it. Each repository has its own branch and changes. The file tree and terminal stay in the conversation’s working directory. Discovery skips symbolic links and common build and dependency folders and lists up to 40 repositories.

Perch reads the Git origin locally or over SSH. GitHub links open the repository, pull requests, Actions, issues and current branch. GitLab links open the corresponding merge requests and pipelines. Links open in your browser. Fetch, pull and push use the Git credentials of the machine hosting the checkout.

## Inspect a conversation’s activity

Local and SSH sessions open in Timeline. The header shows the current action and tool even while inspecting a pinned result. Click Timeline at the top right for Developer mode with call names, timestamps and IDs. Click Developer to return. Perch remembers the selection.

Timeline folds returned exec wrappers linked to shell commands. Open Flow to inspect the request and return. Search and filters include the underlying records.

Open **Flow** to see commands and tool calls grouped by turn and step. Expand a repeated call to inspect each request and result separately. Use **MCP** for connector calls, **Tools** for calls such as `exec` and `wait`, and **Skill** to inspect requests, injected instructions, file reads and returned headers per turn. Expand a skill to see masked text and later events. Catalog entries alone never count as use.

Local and SSH timelines depend on the events Codex records. Tool results appear when logged and may be truncated. A skill file read does not establish that the skill completed. Perch masks common credentials, but review details before sharing them.

Select an activity and open **Flow** to compare the outer model request, events observed while it was open, and the recorded text returned to the model. Expand an event to see its own output. Perch pairs requests and returns by call ID. Timing alone cannot prove that one call caused another. Missing history, omitted media and long results can limit what is shown. This view cannot confirm what the model used later.

## Follow command output

Activity runs from oldest to newest. Select an entry to pin it. **Follow latest** clears search and filters and scrolls to the newest activity and its output. In Flow, read ① Model Request, ② Execution Steps and ③ Returned to Model in order. Following activity is independent of chat tracking.

## Review flagged commands

In the activity log, the triangle counts flagged commands in each turn or step. The red circle counts failed or interrupted commands separately. Select the triangle in the search bar to filter the log, then select a command to read the reason above its output.

- **Orange** highlights changes such as a normal push or a container restart.
- **Red** highlights potentially destructive operations such as a force push, recursive deletion or a hard reset.

Perch checks visible command text locally, including commands in SSH and subagent logs. It never executes or blocks commands for this check. Warnings can appear after execution. Shell aliases, scripts, dynamic arguments and truncated commands can hide effects, and some matches may be false positives. An unmarked command still needs review.

## Codex usage and language

The number beside the bird shows the lowest remaining percentage across the usage windows reported by the local Codex CLI. Click the bird to see each window, its reset time, and the last successful update. Switching to an SSH project does not change the account. Perch stores no sign-in tokens. If a refresh fails, **!** marks the last known reading.

- Click the refresh arrow in the sidebar usage popover or press **⌘R** in the menu. In automatic mode, Perch checks at launch, after wake, on network recovery and every 15 minutes. Temporary failures trigger up to three retries after 10, 30 and 60 seconds. Turn off automatic refresh in **Settings** for manual checks only. A sign-in error clears previous readings.
- The interface follows the system language by default, with English as the fallback. Choose **Language → English** or Simplified Chinese and reopen Perch to apply. Commands, output, and file contents stay in their original language.

## Live output is optional

**Review the approval behavior first.** The [local relay](Sources/relay.py) and [remote bridge](Sources/bridge.py) return `permissionDecision: allow` when rewriting eligible Bash commands. This can skip approval prompts and change shell behavior or buffering. Leave hooks disabled if you rely on those prompts.

After updating the optional SSH relay, noninteractive Bash commands in the configured workspace may be wrapped and return allow during the first 60 seconds of a new chat, even without a listener. This can change approvals. The relay keeps the last 64 KiB in memory for up to 30 seconds while connecting. Completed commands rely on session history.

- **Local.** In the execution log menu, enable project live tracking. This edits the project's `.codex/hooks.json`. Review the hook in Codex before trusting it, then open a fresh conversation. Existing sessions may keep their previous hook configuration. Remove project tracking from the same menu before moving or deleting Perch.
- **Remote.** The SSH connection supports file access and recorded activity. Live output additionally requires a separately installed and trusted hook on the host. The optional installer in `bridge.py` edits the remote user's `~/.codex/hooks.json`. Changing the workspace does not migrate existing hooks.
- **Privacy.** Commands and output can contain secrets. Local live snapshots use `/private/tmp/perch-live-<uid>`. Check for leftovers after a crash and redact private data before sharing logs.

## Connect an SSH workspace

1. Define a named host in `~/.ssh/config` and verify its host key independently. Perch uses noninteractive SSH with strict host-key checking. The host needs Git and Python 3.9+ at `/usr/bin/python3`.
2. Choose **Settings → Remote settings** from the menu bar. Select the alias and enter a real absolute directory without symlinks. The filesystem root is rejected.
3. Run the read-only connection test, save, and reopen Perch. The alias and path stay in local preferences. Clearing the binding takes effect on relaunch.
4. Select the same alias in Codex. Perch sends its bundled Python helper over SSH for each request. The workspace limits remote editor and Git operations. The interactive shell and Docker retain the SSH user's privileges. Docker features require a working Docker CLI.

**Upload folder** · Click the destination in the upload bar to select an existing writable absolute directory for this host. It can be outside the workspace. Check the path before confirming. Hidden children are skipped and symbolic links are rejected. Uploading does not send a chat message.

## Keep Accessibility access across local builds

The installer manages the pin for you. The following instructions apply to manual builds with `build.sh`. For local builds, save the 40-character SHA-1 certificate fingerprint of your code-signing identity in `~/Library/Application Support/Perch/signing-id` (one line). Keep the private key in Keychain. The fingerprint selects the certificate. It contains no private key. Alternatively, set `PERCH_SIGNING_ID` for each build. A configured identity that cannot sign stops the build.

Switching from an ad hoc build can require one new approval. Without a configured identity, builds use ad hoc signing. Installing a GitHub build over a locally signed copy can require new approval. Only build trusted source with an identity you have granted Accessibility access to.

Run `python3 -m unittest discover -s Tests -v` and `bash Tests/run-swift.sh` to test and `./package.sh` to create a DMG and checksum in `build/`. GitHub Actions only builds test artifacts. Maintainers run `./package.sh --public` on a Mac with Developer ID and notarization credentials. Follow the [release checklist](docs/testing/release.md) before publishing.

Perch is an independent project. Bundled tokenizer data includes the [tiktoken license](Assets/tiktoken-LICENSE.txt). See the [MIT license](LICENSE) and the bundled [xterm.js](Sources/Terminal/xterm-LICENSE) and [fit addon](Sources/Terminal/addon-fit-LICENSE) notices.
