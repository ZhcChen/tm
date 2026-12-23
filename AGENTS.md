# AGENTS.md

项目背景、模块约定与调试参数见 [CLAUDE.md](CLAUDE.md)。

## 本机安装与重启规范

改完代码需要在本机重启 `TermIsland` 时，必须走 **LaunchServices / `launchd` 独立托管重启**，不要直接运行可执行文件常驻：

1. 构建：`./scripts/build-app.sh`（产物为 `build/TermIsland.app`）。
2. 先退出旧实例，再安装到 `/Applications/TermIsland.app`：
   ```bash
   osascript -e 'tell application "TermIsland" to quit' 2>/dev/null || pkill -x TermIsland 2>/dev/null || true
   rm -rf /Applications/TermIsland.app && cp -R build/TermIsland.app /Applications/TermIsland.app
   ```
3. 通过 `open -a` 立即返回地独立拉起（**不要**直接执行 `.app/Contents/MacOS/TermIsland` 或 `.build/.../TermIsland` 常驻，**不要**加 `-W` 等待，也**不要**把启动命令放进 agent 会话的后台托管任务里）：
   ```bash
   open -a /Applications/TermIsland.app
   ```
4. 验证已由 `launchd` 独立托管（确认 `PPID=1`、`PGID=PID`，且出现在 `launchctl list`）：
   ```bash
   ps -A -o pid,ppid,pgid,args | grep -E "TermIsland\.app/Contents/MacOS/TermIsland" | grep -v grep
   launchctl list | grep -i termisland
   ```

> 背景：2026-12-23 排查确认，先前的 `TermIsland[67300]` 即使挂在 `gui/501/application.local.chen.termisland...` 下，仍在 `opencode[54579]`（`bun`）退出前 51ms 收到它发出的 `SIGKILL`；`SIGKILL` 无法被进程自身拦截，因此不能让 agent 会话跟踪/托管 `TermIsland` 进程。
> 另注意：ad-hoc 签名重编替换后，macOS 可能需要重新授权「系统设置 → 隐私与安全性 → 自动化 → 允许控制『终端』」。
