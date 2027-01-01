# NotchDeck（原 TermIsland）

macOS 刘海「灵动岛」：只读监控 Terminal.app 中各标签页 agent（Claude Code / Codex / OpenCode / Oh My Pi / Antigravity CLI）的运行状态，点击跳转到对应窗口；不管理终端本身。

- 技术栈：Swift Package（SwiftUI + AppKit），无端口占用。
- 构建：`./scripts/build-app.sh` → `build/NotchDeck.app`（`ARCH=arm64|x86_64` 指定架构；`scripts/make-dmg.sh` 出 dmg；Release 按架构各出 dmg + zip）（本地有 `NotchDeck Local` 证书时自动稳定签名，否则回退 ad-hoc；保留 Bundle ID `local.chen.termisland` 与可执行名 `TermIsland`）。
- 本机重启：安装到 `/Applications/NotchDeck.app` 后用 `open -a /Applications/NotchDeck.app` 走 `launchd` 独立托管启动并核验 `PPID=1`，不要在 agent 会话中直接 exec 常驻（详见 `AGENTS.md`）。
- 版本发布：更新推送后记得升级版本并打 `v*` tag 触发 `release.yml` 出包（`scripts/build-app.sh` 本机打包需显式传 `VERSION=`，详见 `AGENTS.md`）。
- 状态来源：`osascript -l JavaScript` 每 1.5s 批量读取（每项属性一次 Apple Event，23 个终端约 0.15s；途中窗口开关导致数组不齐时退回逐个读取）。另用 kqueue 监听 login/shell/agent 进程退出，退出即刷新（实测 0.04–0.37s）；疑似结束的防抖期 0.4s 后补读确认。
- 进程识别：`omp` 由 Bun 安装时进程名是 `bun`，Terminal 的 processes 只报 `bun`；按 tty 用 `ps ... ucomm,args` 确认参数里的 `omp` / `@oh-my-pi/pi-coding-agent` 后再合成 `omp`，普通 Bun 脚本不会被当成 agent。Antigravity CLI（`agy`）直接按进程名 `agy` 识别；Terminal 默认标题「终端」/「Terminal」或切工具残留的 OMP `π …` 标题均视为无会话标题。
- 运行判定：底部 8 行含 `esc to interrupt` / `esc interrupt`，或 Claude 标题前缀为转圈字符（◐◓◑◒/盲文点阵；`✳` 为空闲）；Oh My Pi 标题为 `π <spinner> 会话`（运行）、`π > 会话`（空闲）、`π ! 会话`（等待用户），关闭标题状态时用尾部 `Working…` / 中断键提示兜底；Antigravity CLI 只查底部分隔线后的状态栏（避免正文提及误判），含 `⚑ N needs you` 优先判为等你处理（`.waiting`），含 `esc to cancel` 为运行（空闲时为 `? for shortcuts`）。运行→空闲需连续两次判定。
- 状态：等你处理（玫红，`agy` 的 `needs you` / `omp` 的 `π !`；进入时提醒但不记完成）/ 运行中 / 后台运行（回合结束但状态栏挂着 `N shell` 等后台任务、Codex `background terminal`、OpenCode `↓ N shell` 等、Oh My Pi 的 `Subagents · N running` / agent·job 徽标，或 Antigravity CLI 的 `N task(s) · /tasks` / `N subagent(s) · /agents` / `Waiting for … timer`）/ 完成未看 / 空闲。
- 打开目录：会话目录 = 该 tty 上 agent 进程（无则 shell）的 cwd（`ps -t` + `lsof -d cwd`），默认 VS Code，设置可改。
- 截图：Carbon 全局热键（默认 `⇧⌘X`，设置页可录制修改/禁用）抓取全屏冻结画面并弹出内置选区浮层（拖拽框选区域、轻点一下直接截全屏、右键/Esc 取消），默认进入内置标注编辑器（矩形 / 圆圈 / 箭头 / 画笔 / 文字 / 马赛克，支持颜色/粗细/撤销重做/另存，回车完成并高清合成复制到剪贴板）；支持一键 **OCR 流式翻译覆盖**（启动静默预热 + 打开编辑器后台预跑 Apple Vision OCR，本地同行/段落合并、目标语言与代码噪声过滤、去重与会话 LRU 缓存，单次 SSE 流式 `id\t译文` 逐行覆盖渲染，对接本机 `omp/qwen4` OpenAI 兼容服务 `127.0.0.1:28180/v1`；OCR 空检出时自动回退 1-pass VLM 视觉直出，设置中亦可手动切换 VLM 模式，服务离线时显示不可用）。
- 调试与自测（不动用户鼠标）：
  - `.build/debug/TermIsland --selftest`：判定规则 + 状态机场景 + 截图/标注/翻译单测。
  - `.build/debug/TermIsland --bench-translate`：实机 2560×1600 混合图端到端翻译耗时基准（冷/热态/缓存/VLM 对照）。
  - `.build/debug/TermIsland --cwd ttys005 …`：打印各 tty 的会话目录。
  - `TI_DEBUG_SECTION=settings|sessions|history|diagnostics`：后台打开主界面，窗口号写入 `/tmp/termisland-debug-window`；`TI_DEBUG_TALL=1` 拉高窗口。
  - `TI_DEBUG_LOG=1`：agent 终端增减时向 stderr 打印带时间戳的日志，用于测延迟。
  - `TI_DEBUG_EXPANDED=1`：灵动岛常驻展开，面板窗口号写入 `/tmp/termisland-debug-panel`；用 `screencapture -l <号>` 截图。
