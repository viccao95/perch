<p align="center"><img src="Assets/Perch.png" width="96" alt="Perch 折纸鸟"></p>
<h1 align="center">Perch</h1>
<p align="center"><strong>在 Codex 对话旁，看清每个 Agent 正在执行什么。</strong></p>
<p align="center">
  <a href="README.md">English</a> · 简体中文 · <a href="https://github.com/viccao95/perch/releases">下载 Mac 版</a> · <a href="https://github.com/viccao95/perch/actions/workflows/macos.yml">构建状态</a>
</p>

Perch 是一款为 Codex 设计的 macOS 原生侧边栏。当你从本机修复问题的对话切到 SSH 开发机上的任务时，文件树、Git 变更和 Agent 活动会跟着切到对应的项目。

**预览版 0.2.1** · Apple Silicon · macOS 14 及以上 · 中文界面 · [MIT 许可证](LICENSE)

## 从一条命令追到一处改动

假设两个子 Agent 正在并行工作，Finch 跑测试，Robin 做代码审查。展开 Finch，就能看到它执行的命令和逐条出现的测试结果。发现异常时，直接在侧栏打开相关文件，查看改动并修正。

<p align="center"><img src="Assets/demo.gif" width="330" alt="从 Orbit 文件树切到子 Agent 列表，展开 Finch 查看逐条出现的测试结果"></p>

- **切换对话，项目跟着切换。** Perch 根据当前选中的 Codex 会话匹配工作区。想留在某个项目里排查问题，可以关闭「自动跟随」并手动选择。
- **每个子 Agent 都有自己的执行记录。** 展开查看任务、状态、命令和输出。启用并信任转发脚本后，支持的命令还在运行时就能看到标准输出和错误输出。
- **看完改动，直接编辑。** 在文件树中搜索，打开多个带语法高亮的标签页，查看 Git 差异，修改本地或远程文件。保存远程文件前会检查是否有其他改动，避免覆盖。
- **遇到报错，现场排查。** 在项目目录打开交互式终端，查看 Docker 容器和服务日志，同时保留 Codex 对话。
- **随窗口移动，随时收起。** 侧栏可以吸附在 Codex 左右两侧，跟随系统切换深浅色。按 **⌥⌘B** 显示或隐藏，也可以点击菜单栏的折纸鸟。

| 文件树与终端预览 | 单个子 Agent 的执行详情 |
| :---: | :---: |
| <img src="Assets/files.png" width="310" alt="Orbit 项目中有两项变更，底部显示正在执行的测试命令"> | <img src="Assets/agents.png" width="310" alt="Finch 正在跑测试，Robin 已完成审查"> |

截图和动图均由 Perch 侧栏组件配合模拟数据生成。

## 快速上手

1. 前往[版本发布页](https://github.com/viccao95/perch/releases)，下载 arm64 版 DMG 和配套的校验文件。以 0.2.1 为例，在下载目录运行 `shasum -a 256 -c Perch-0.2.1-arm64.dmg.sha256`。
2. 校验通过后打开镜像，把 Perch 拖入「应用程序」。预览版使用临时签名，尚未经过 Apple 公证。如果系统阻止启动，可以按下方说明从源码构建。
3. 启动后点击菜单栏的折纸鸟。需要精确跟随窗口时，选择「改善窗口跟随」，在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Perch。重新构建后可能需要重新授权。
4. 在 Codex 打开可信的测试项目，编辑前核对侧栏顶部的项目名。点击双人图标查看子 Agent。默认显示会话中已记录的事件，可能存在延迟或缺失。Codex 更新内部会话格式后，部分功能可能需要适配。

## 按需开启实时输出

**请先了解命令审批的变化。** [本机转发脚本](Sources/relay.py)和[远程桥接脚本](Sources/bridge.py)改写符合条件的 Bash 命令时会返回 `permissionDecision: allow`，可能跳过原有审批提示，也可能改变 Shell 行为和输出缓冲。如果你依赖逐条审批，请保持关闭。

- **本机。** 在执行日志的「…」菜单中选择「启用项目实时追踪」。这会修改项目的 `.codex/hooks.json`。在 Codex 中审核并信任 Hook 后，新开一个对话进行验证。原有会话可能继续使用旧配置。移动或删除应用前，请在同一菜单选择「移除项目实时追踪」。
- **开发机。** SSH 连接可用于访问文件和读取已有记录。实时输出还需要在开发机单独安装并信任对应的 Hook。`bridge.py` 的可选安装程序会修改远程用户的 `~/.codex/hooks.json`。更换工作区不会自动迁移已安装的 Hook。
- **隐私。** 命令和输出可能含有密钥或其他敏感信息。本机实时快照暂存于 `/private/tmp/perch-live-<uid>`。异常退出后请检查残留文件，分享日志前请移除敏感内容。

## 连接 SSH 开发机

1. 在 `~/.ssh/config` 中设置主机别名，提前核验主机密钥。Perch 使用非交互式 SSH 并严格检查主机密钥。开发机需要 Git 和位于 `/usr/bin/python3` 的 Python 3.9 或更高版本。
2. 点击菜单栏的折纸鸟，打开「开发机设置」，选择别名并填写远程工作区的绝对路径。请选择真实目录，不能使用符号链接或文件系统根目录。
3. 点击「测试连接」只读检查目录和 Git。保存后重新打开 Perch。别名和路径保存在本机偏好设置中，清除配置后重启生效。
4. 在 Codex 中选择相同的 SSH 别名。Perch 每次请求会通过 SSH 发送内置 Python 辅助脚本。工作区范围限制远程文件和 Git 操作，交互式终端与 Docker 仍具有 SSH 用户的权限。使用容器功能需要可用的 Docker 命令行工具。

## 从源码构建

安装 Xcode 命令行工具，并确认 `/usr/bin/python3` 可用。

```sh
git clone https://github.com/viccao95/perch.git
cd perch
./build.sh
open build/Perch.app
```

运行 `python3 -m unittest discover -s Tests -v` 执行测试。运行 `./package.sh` 在 `build/` 目录生成 DMG 和校验文件。GitHub Actions 会构建拉取请求和主分支提交。主分支首次成功构建新版本时会创建预发布版本。匹配的版本标签也可触发发布，手动运行只生成构建产物。

Perch 是独立开源项目。详见 [MIT 许可证](LICENSE)及内置终端组件 [xterm.js](Sources/Terminal/xterm-LICENSE) 和 [fit 插件](Sources/Terminal/addon-fit-LICENSE) 的许可声明。
