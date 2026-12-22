<p align="center"><img src="Assets/Perch.png" width="96" alt="Perch origami bird"></p>
<h1 align="center">Perch</h1>
<p align="center"><strong>See what each Codex agent is running, right beside your conversation.</strong></p>
<p align="center">
  English · <a href="README.zh-CN.md">简体中文</a> · <a href="https://github.com/viccao95/perch/releases">Download for Mac</a> · <a href="https://github.com/viccao95/perch/actions/workflows/macos.yml">Build status</a>
</p>

Perch is a native macOS sidebar for Codex. Switch from a local bug fix to a conversation on your SSH development host and the file tree, Git changes, and agent activity follow the selected project.

**Preview 0.4.3** · Apple Silicon · macOS 14+ · English and Simplified Chinese · [MIT](LICENSE)

## Watch a command from start to finish

Finch runs the search tests while Robin reviews the empty state. Watch results arrive, select an earlier force push to see why it was flagged, then click **Follow latest** to return to the running tests.

<p align="center"><img src="Assets/en/demo.gif" width="360" alt="Orbit demo showing live test output, a pinned force push and a return to the latest results"></p>

**New in 0.4.3** · Find nested repositories in a workspace and open GitHub pull requests or Actions from the Git panel. [See the changes since 0.2.1](CHANGELOG.md).

- **Follow the active conversation.** Perch matches the selected Codex thread to its workspace. Turn off automatic following to inspect a different project manually.
- **Watch each child agent separately.** Expand an agent to inspect its task, status, commands, and output. With a trusted relay, eligible commands stream stdout and stderr before they finish.
- **Review and edit in place.** Search across files, open syntax-highlighted tabs, compare Git changes, and edit local or remote files. Perch checks for conflicting changes before saving remote edits.
- **Investigate a failure.** Open an interactive terminal in the project, inspect Docker containers, or follow service logs while the conversation stays visible.
- **Keep the sidebar close.** Dock it on either side of Codex, match the system appearance, or hide it with **⌥⌘B**. The menu bar bird brings it back.

| Workspace and live terminal | Subagent activity |
| :---: | :---: |
| <img src="Assets/en/files.png" width="310" alt="Orbit file tree and a running test"> | <img src="Assets/en/agents.png" width="310" alt="Finch streaming test results while Robin has completed a review"> |
| **Pinned command and risk details** | **Following the latest result** |
| <img src="Assets/en/risk.png" width="310" alt="A successful force push with a warning about rewriting remote history"> | <img src="Assets/en/timeline.png" width="310" alt="Four tests pass in the grouped command log"> |

All images use simulated data rendered with Perch’s sidebar components.

## Get started

1. Download the arm64 DMG and matching checksum from [Releases](https://github.com/viccao95/perch/releases). For version 0.4.3, run `shasum -a 256 -c Perch-0.4.3-arm64.dmg.sha256` in the download directory.
2. Open the verified image and drag Perch into Applications. Preview builds are ad hoc signed and lack Apple notarization. If macOS blocks the app, follow the source build instructions below.
3. Launch Perch and look for the bird in the menu bar. For precise window tracking, choose **Settings → Improve window tracking** and grant Perch access in **System Settings → Privacy & Security → Accessibility**. A rebuild may require renewed permission.
4. Open a trusted test project in Codex. Check the project name before editing. Select the people icon to inspect child agents. The default view uses recorded events, which can arrive late or be incomplete. Perch depends on internal Codex session formats that may change.

## GitHub and GitLab

Open Git to see repositories in the current workspace, including repositories up to two folders below it. Each repository has its own branch and changes. The file tree and terminal stay in the conversation’s working directory. Discovery skips symbolic links and common build and dependency folders and lists up to 40 repositories.

Perch reads the Git origin locally or over SSH. GitHub links open the repository, pull requests, Actions, issues and current branch. GitLab links open the corresponding merge requests and pipelines. Links open in your browser. Fetch, pull and push use the Git credentials of the machine hosting the checkout.

## Follow command output

Select a command to pin its output while newer commands arrive. Click **Follow latest** to clear search and risk filters, return to the latest running command and scroll to the end of its output. If nothing is running, Perch shows the most recent command. **Following** indicates automatic selection. The same control appears in subagent details. This setting is independent of chat tracking.

## Review flagged commands

In the activity log, the triangle counts flagged commands in each turn or step. The red circle counts failed or interrupted commands separately. Select the triangle in the search bar to filter the log, then select a command to read the reason above its output.

- **Orange** highlights changes such as a normal push or a container restart.
- **Red** highlights potentially destructive operations such as a force push, recursive deletion or a hard reset.

Perch checks visible command text locally, including commands in SSH and subagent logs. It never executes or blocks commands for this check. Warnings can appear after execution. Shell aliases, scripts, dynamic arguments and truncated commands can hide effects, and some matches may be false positives. An unmarked command still needs review.

## Codex usage and language

The number beside the bird shows the lowest remaining percentage across the usage windows reported by the local Codex CLI. Click the bird to see each window, its reset time, and the last successful update. Switching to an SSH project does not change the account. Perch stores no sign-in tokens. If a refresh fails, **!** marks the last known reading.

- Press **⌘R** in the menu to refresh. Choose **Open usage dashboard** for details. In **Settings**, hide the percentage or turn off automatic checks at launch, after wake, and every 15 minutes.
- The interface follows the system language by default, with English as the fallback. Choose **Language → English** or Simplified Chinese and reopen Perch to apply. Commands, output, and file contents stay in their original language.

## Live output is optional

**Review the approval behavior first.** The [local relay](Sources/relay.py) and [remote bridge](Sources/bridge.py) return `permissionDecision: allow` when rewriting eligible Bash commands. This can skip approval prompts and change shell behavior or buffering. Leave hooks disabled if you rely on those prompts.

- **Local.** In the execution log menu, enable project live tracking. This edits the project's `.codex/hooks.json`. Review the hook in Codex before trusting it, then open a fresh conversation. Existing sessions may keep their previous hook configuration. Remove project tracking from the same menu before moving or deleting Perch.
- **Remote.** The SSH connection supports file access and recorded activity. Live output additionally requires a separately installed and trusted hook on the host. The optional installer in `bridge.py` edits the remote user's `~/.codex/hooks.json`. Changing the workspace does not migrate existing hooks.
- **Privacy.** Commands and output can contain secrets. Local live snapshots use `/private/tmp/perch-live-<uid>`. Check for leftovers after a crash and redact private data before sharing logs.

## Connect an SSH workspace

1. Define a named host in `~/.ssh/config` and verify its host key independently. Perch uses noninteractive SSH with strict host-key checking. The host needs Git and Python 3.9+ at `/usr/bin/python3`.
2. Choose **Settings → Remote settings** from the menu bar. Select the alias and enter a real absolute directory without symlinks. The filesystem root is rejected.
3. Run the read-only connection test, save, and reopen Perch. The alias and path stay in local preferences. Clearing the binding takes effect on relaunch.
4. Select the same alias in Codex. Perch sends its bundled Python helper over SSH for each request. The workspace limits remote file and Git operations. The interactive shell and Docker retain the SSH user's privileges. Docker features require a working Docker CLI.

## Build from source

Install Xcode Command Line Tools and check that `/usr/bin/python3` is available.

```sh
git clone https://github.com/viccao95/perch.git
cd perch
./build.sh
open build/Perch.app
```

### Keep Accessibility access across local builds

Use the same code-signing identity and bundle ID for every update. For local builds, save the 40-character SHA-1 certificate fingerprint of your code-signing identity in `~/Library/Application Support/Perch/signing-id` (one line). Keep the private key in Keychain. The fingerprint selects the certificate. It contains no private key. Alternatively, set `PERCH_SIGNING_ID` for each build. A configured identity that cannot sign stops the build.

Switching from an ad hoc build can require one new approval. Without a configured identity, builds use ad hoc signing. Installing a GitHub build over a locally signed copy can require new approval. Only build trusted source with an identity you have granted Accessibility access to.

Run `python3 -m unittest discover -s Tests -v` and `bash Tests/run-swift.sh` to test and `./package.sh` to create a DMG and checksum in `build/`. GitHub Actions builds pull requests and pushes to main. The first successful main build of a new version publishes a prerelease. Matching version tags can also publish. Manual runs only build artifacts.

Perch is an independent project. See the [MIT license](LICENSE) and the bundled [xterm.js](Sources/Terminal/xterm-LICENSE) and [fit addon](Sources/Terminal/addon-fit-LICENSE) notices.
