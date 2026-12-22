<p align="center"><img src="Assets/Perch.png" width="96" alt="Perch origami bird"></p>
<h1 align="center">Perch</h1>
<p align="center"><strong>See what each Codex agent is running, right beside your conversation.</strong></p>
<p align="center">
  English · <a href="README.zh-CN.md">简体中文</a> · <a href="https://github.com/viccao95/perch/releases">Download for Mac</a> · <a href="https://github.com/viccao95/perch/actions/workflows/macos.yml">Build status</a>
</p>

Perch is a native macOS sidebar for Codex. Switch from a local bug fix to a conversation on your SSH development host and the file tree, Git changes, and agent activity follow the selected project.

**Preview 0.2.1** · Apple Silicon · macOS 14+ · Chinese app interface · [MIT](LICENSE)

## Follow a task from command to change

Imagine two agents working in parallel. Finch is running tests while Robin reviews a change. Open Finch to see which test is running, watch the next result arrive, then open the changed file in the same sidebar.

<p align="center"><img src="Assets/demo.gif" width="330" alt="Perch switches from the Orbit file tree to Finch and Robin. Finch streams test results and finishes."></p>

- **Follow the active conversation.** Perch matches the selected Codex thread to its workspace. Turn off automatic following to inspect a different project manually.
- **Watch each child agent separately.** Expand an agent to inspect its task, status, commands, and output. With a trusted relay, eligible commands stream stdout and stderr before they finish.
- **Review and edit in place.** Search across files, open syntax-highlighted tabs, compare Git changes, and edit local or remote files. Perch checks for conflicting changes before saving remote edits.
- **Investigate a failure.** Open an interactive terminal in the project, inspect Docker containers, or follow service logs while the conversation stays visible.
- **Keep the sidebar close.** Dock it on either side of Codex, match the system appearance, or hide it with **⌥⌘B**. The menu bar bird brings it back.

| Project files and terminal preview | An individual agent's output |
| :---: | :---: |
| <img src="Assets/files.png" width="310" alt="Orbit files, two changes, and a running test command"> | <img src="Assets/agents.png" width="310" alt="Finch streaming test results while Robin has completed its review"> |

All screenshots and the animation use simulated data rendered with Perch's sidebar components.

## Get started

1. Download the arm64 DMG and matching checksum from [Releases](https://github.com/viccao95/perch/releases). For version 0.2.1, run `shasum -a 256 -c Perch-0.2.1-arm64.dmg.sha256` in the download directory.
2. Open the verified image and drag Perch into Applications. Preview builds are ad hoc signed and lack Apple notarization. If macOS blocks the app, follow the source build instructions below.
3. Launch Perch and look for the bird in the menu bar. For precise window tracking, use the window-following menu item and grant Perch access in **System Settings → Privacy & Security → Accessibility**. A rebuild may require renewed permission.
4. Open a trusted test project in Codex. Check the project name before editing. Select the people icon to inspect child agents. The default view uses recorded events, which can arrive late or be incomplete. Perch depends on internal Codex session formats that may change.

## Live output is optional

**Review the approval behavior first.** The [local relay](Sources/relay.py) and [remote bridge](Sources/bridge.py) return `permissionDecision: allow` when rewriting eligible Bash commands. This can skip approval prompts and change shell behavior or buffering. Leave hooks disabled if you rely on those prompts.

- **Local.** In the execution log menu, enable project live tracking. This edits the project's `.codex/hooks.json`. Review the hook in Codex before trusting it, then open a fresh conversation. Existing sessions may keep their previous hook configuration. Remove project tracking from the same menu before moving or deleting Perch.
- **Remote.** The SSH connection supports file access and recorded activity. Live output additionally requires a separately installed and trusted hook on the host. The optional installer in `bridge.py` edits the remote user's `~/.codex/hooks.json`. Changing the workspace does not migrate existing hooks.
- **Privacy.** Commands and output can contain secrets. Local live snapshots use `/private/tmp/perch-live-<uid>`. Check for leftovers after a crash and redact private data before sharing logs.

## Connect an SSH workspace

1. Define a named host in `~/.ssh/config` and verify its host key independently. Perch uses noninteractive SSH with strict host-key checking. The host needs Git and Python 3.9+ at `/usr/bin/python3`.
2. Open development host settings from the menu bar. Select the alias and enter a real absolute directory without symlinks. The filesystem root is rejected.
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

Run `python3 -m unittest discover -s Tests -v` to test and `./package.sh` to create a DMG and checksum in `build/`. GitHub Actions builds pull requests and pushes to main. The first successful main build of a new version publishes a prerelease. Matching version tags can also publish. Manual runs only build artifacts.

Perch is an independent project. See the [MIT license](LICENSE) and the bundled [xterm.js](Sources/Terminal/xterm-LICENSE) and [fit addon](Sources/Terminal/addon-fit-LICENSE) notices.
