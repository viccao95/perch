<img src="Assets/Perch.png" width="96" alt="Perch origami bird">

# Perch

A native macOS sidebar for Codex. Follow the active conversation, check what a child agent is running, and inspect the files it changes without leaving the conversation.

**Source preview 0.1.0** · Apple Silicon · macOS 14+ · Chinese interface · [MIT](LICENSE)

## Build and run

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

Remote editing and tracking currently assume the SSH alias `perch-dev`, workspace `/srv/perch-workspace`, and remote helper `~/.local/share/perch/bridge.py`. These are fixed examples. Review the configuration before connecting. The remote hook installer changes the remote user's `~/.codex/hooks.json`. Building Perch does not install that hook.

## 中文快速上手

Perch 是一款跟随 Codex 窗口的 macOS 侧边栏。按上方命令编译后，点击菜单栏的折纸鸟，或按 **⌥⌘B** 显示和隐藏。首次使用建议先在测试项目里查看文件、Git 变更和子 Agent 的执行记录。

实时转发为实验功能。本机和远程 Hook 改写命令时会返回 `allow`，可能跳过原有审批提示。依赖审批时请保持关闭。远程功能暂时使用固定的示例主机和路径。反馈问题时，请移除会话内容、密钥和内部地址。

Perch is an independent project. The bundled terminal components retain their [xterm.js](Sources/Terminal/xterm-LICENSE) and [fit addon](Sources/Terminal/addon-fit-LICENSE) notices.
