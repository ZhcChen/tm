# TermIsland

macOS 刘海「灵动岛」：只读监控 Terminal.app 中各标签页 agent（Claude Code / Codex / OpenCode）的运行状态，点击跳转到对应窗口；不管理终端本身。

- 技术栈：Swift Package（SwiftUI + AppKit），无端口占用。
- 构建：`./scripts/build-app.sh` → `build/TermIsland.app`（ad-hoc 签名，重建后可能需重新授权「自动化 → 终端」）。
- 状态来源：`osascript -l JavaScript` 每 1.5s 读取窗口/标签页的进程、custom title、屏幕末尾 10 行。
- 运行判定：底部 8 行含 `esc to interrupt` / `esc interrupt`，或 Claude 标题前缀为转圈字符（◐◓◑◒/盲文点阵；`✳` 为空闲）。运行→空闲需连续两次判定。
