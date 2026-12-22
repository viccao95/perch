<img src="Assets/Perch.png" width="96" alt="Perch origami bird">

# Perch

A native macOS sidebar for Codex. Follow the active conversation, check what a child agent is running, and inspect the files it changes without leaving the conversation.

**Preview 0.2.0** · Apple Silicon · macOS 14+ · Chinese interface · [MIT](LICENSE)

[Download a preview](https://github.com/viccao95/perch/releases) · [中文快速上手](#中文快速上手) · [Build status](https://github.com/viccao95/perch/actions)

## See Perch in action

<p align="center">
  <img src="Assets/demo.gif" alt="The file tree switches to two child agents. Finch streams Swift test results, then finishes." width="320">
</p>

| Browse files and Git changes | Inspect a child agent |
| :---: | :---: |
| <img src="Assets/files.png" width="310" alt="Orbit file tree with two changes and a terminal preview"> | <img src="Assets/agents.png" width="310" alt="Finch running tests with Robin’s review complete"> |

The screenshots and animation use simulated projects, commands, and results rendered with Perch's sidebar components.

## Install or build

Download the arm64 DMG and its matching checksum from Releases. Run `shasum -a 256 -c Perch-0.2.0-arm64.dmg.sha256` in the download directory before opening the disk image. Drag Perch into Applications. This preview uses ad hoc signing and has no Apple notarization. If macOS blocks the app, build it locally.


Install Xcode Command Line Tools and check that `/usr/bin/python3` is available. From a terminal, run

```sh
git clone https://github.com/viccao95/perch.git
cd perch
./build.sh
open build/Perch.app
```

Look for the folded bird in the menu bar. Press **⌥⌘B** to toggle the sidebar. The build uses local ad hoc signing. For window tracking, grant Perch Accessibility access in System Settings → Privacy & Security. Rebuilding may require granting access again.

## Try a local project

1. Open a trusted test project in Codex. Check the project name in Perch before editing files.
2. Browse files, open multiple editor tabs, and review Git changes. The integrated terminal runs commands with your user permissions. Docker features require a working Docker CLI.
3. Open the agents panel and select a child agent to inspect its recorded commands. Perch relies on internal Codex session formats. Records may be delayed, incomplete, or unavailable after a Codex update.

## Experimental live output

Start with recorded output. Live streaming requires a separate trusted hook. Review [relay.py](Sources/relay.py) and [bridge.py](Sources/bridge.py) before enabling it.

**Approval warning** — Both relays return `permissionDecision: allow` when rewriting eligible Bash calls. This can change whether Codex prompts for approval. Leave hooks disabled if you rely on those prompts. Shell behavior and buffering may also change.

The local option **启用项目实时追踪** edits the project's `.codex/hooks.json`. Review it in Codex before trusting it. Use **移除项目实时追踪** before moving or deleting the app. Commands and output can contain secrets. Local snapshots are temporarily stored under `/private/tmp/perch-live-<uid>`. Check for leftovers after a crash.

## Configure an SSH workspace

1. Define a named Host in `~/.ssh/config` and verify its host key independently. Perch uses noninteractive SSH with strict host-key checking. The remote host needs Git and Python 3.9+ at `/usr/bin/python3`.
2. In the menu bar select **开发机设置…**, choose an alias and enter an absolute directory on that host. Use a real directory without symlinks. The filesystem root is rejected.
3. Click **测试连接** for a read-only Git and directory check. Click **保存** and reopen Perch. The alias and path stay in local preferences. **清除** disables the binding on next launch.
4. Select the same host alias in Codex. The selected root applies to remote file edits, Git, and conversation matching. The interactive shell and Docker retain the SSH user's privileges. The root is not a sandbox.

Perch sends its bundled Python helper over SSH for each request. Remote live streaming additionally needs a matching, trusted hook installed separately on the remote machine. The optional installer in `Sources/bridge.py` writes to `~/.codex/hooks.json`. Earlier helpers with fixed paths are incompatible. Changing the sidebar binding does not migrate installed hooks.

## Packaging

Run `python3 -m unittest discover -s Tests -v` and `./package.sh` on macOS. The DMG and SHA-256 file appear in `build/`. GitHub Actions builds pull requests and main pushes. The first successful main build of a new bundle version publishes a prerelease. Existing releases are left in place. Matching version tags can also publish, and manual runs only build artifacts.

## 中文快速上手

Perch 是一款跟随 Codex 窗口的 macOS 侧边栏。按上方命令编译后，点击菜单栏的折纸鸟，或按 **⌥⌘B** 显示和隐藏。首次使用建议先在测试项目里查看文件、Git 变更和子 Agent 的执行记录。

实时转发为实验功能。本机和远程 Hook 改写命令时会返回 `allow`，可能跳过原有审批提示。依赖审批时请保持关闭。在菜单栏选择「开发机设置…」，选择 SSH 别名、填写远程绝对目录，测试连接并保存后重启 Perch。更换目录不会迁移已安装的 Hook。演示素材全部使用模拟数据。反馈问题时，请移除会话内容、密钥和内部地址。

Perch is an independent project. The bundled terminal components retain their [xterm.js](Sources/Terminal/xterm-LICENSE) and [fit addon](Sources/Terminal/addon-fit-LICENSE) notices.
