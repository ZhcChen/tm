# TermIsland

macOS 刘海「灵动岛」：只读监控 Terminal.app 中各标签页 agent（Claude Code / Codex / OpenCode / Oh My Pi）的运行状态，点击跳转到对应窗口；不管理终端本身。

- 技术栈：Swift Package（SwiftUI + AppKit），无端口占用。
- 构建：`./scripts/build-app.sh` → `build/TermIsland.app`（`ARCH=arm64|x86_64` 指定架构；`scripts/make-dmg.sh` 出 dmg；Release 按架构各出 dmg + zip）（ad-hoc 签名，重建后可能需重新授权「自动化 → 终端」）。
- 状态来源：`osascript -l JavaScript` 每 1.5s 批量读取（每项属性一次 Apple Event，23 个终端约 0.15s；途中窗口开关导致数组不齐时退回逐个读取）。另用 kqueue 监听 login/shell/agent 进程退出，退出即刷新（实测 0.04–0.37s）；疑似结束的防抖期 0.4s 后补读确认。
- 进程识别：`omp` 由 Bun 安装时进程名是 `bun`，Terminal 的 processes 只报 `bun`；按 tty 用 `ps ... ucomm,args` 确认参数里的 `omp` / `@oh-my-pi/pi-coding-agent` 后再合成 `omp`，普通 Bun 脚本不会被当成 agent。
- 运行判定：底部 8 行含 `esc to interrupt` / `esc interrupt`，或 Claude 标题前缀为转圈字符（◐◓◑◒/盲文点阵；`✳` 为空闲）；Oh My Pi 标题为 `π <spinner> 会话`（运行）、`π > 会话`（空闲）、`π ! 会话`（等待用户），关闭标题状态时用尾部 `Working…` / 中断键提示兜底。运行→空闲需连续两次判定。
- 状态：运行中 / 后台运行（回合结束但状态栏挂着 `N shell` 等后台任务、Codex `background terminal`，或 Oh My Pi 的 `Subagents · N running` / agent·job 徽标）/ 完成未看 / 空闲。
- 打开目录：会话目录 = 该 tty 上 agent 进程（无则 shell）的 cwd（`ps -t` + `lsof -d cwd`），默认 VS Code，设置可改。
- 调试与自测（不动用户鼠标）：
  - `.build/debug/TermIsland --selftest`：判定规则 + 状态机场景。
  - `.build/debug/TermIsland --cwd ttys005 …`：打印各 tty 的会话目录。
  - `TI_DEBUG_SECTION=settings|sessions|history|diagnostics`：后台打开主界面，窗口号写入 `/tmp/termisland-debug-window`；`TI_DEBUG_TALL=1` 拉高窗口。
  - `TI_DEBUG_LOG=1`：agent 终端增减时向 stderr 打印带时间戳的日志，用于测延迟。
  - `TI_DEBUG_EXPANDED=1`：灵动岛常驻展开，面板窗口号写入 `/tmp/termisland-debug-panel`；用 `screencapture -l <号>` 截图。
