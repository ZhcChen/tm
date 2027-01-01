# AGENTS.md

项目背景、模块约定与调试参数见 [CLAUDE.md](CLAUDE.md)。

## 本机安装与重启规范

改完代码需要在本机重启 `NotchDeck`（原 `TermIsland`，可执行文件仍为 `Contents/MacOS/TermIsland`，Bundle ID 仍为 `local.chen.termisland`）时，必须走 **LaunchServices / `launchd` 独立托管重启**，不要直接运行可执行文件常驻：

1. 构建：`./scripts/build-app.sh`（产物为 `build/NotchDeck.app`）。
2. 先退出旧实例，再安装到 `/Applications/NotchDeck.app`（同时清理旧名 `/Applications/TermIsland.app`）：
   ```bash
   osascript -e 'tell application "NotchDeck" to quit' 2>/dev/null || osascript -e 'tell application "TermIsland" to quit' 2>/dev/null || pkill -x TermIsland 2>/dev/null || true
   rm -rf /Applications/TermIsland.app /Applications/NotchDeck.app && cp -R build/NotchDeck.app /Applications/NotchDeck.app
   ```
3. 通过 `open -a` 立即返回地独立拉起（**不要**直接执行 `.app/Contents/MacOS/TermIsland` 或 `.build/.../TermIsland` 常驻，**不要**加 `-W` 等待，也**不要**把启动命令放进 agent 会话的后台托管任务里）：
   ```bash
   open -a /Applications/NotchDeck.app
   ```
4. 验证已由 `launchd` 独立托管（确认 `PPID=1`、`PGID=PID`，且出现在 `launchctl list`）：
   ```bash
   ps -A -o pid,ppid,pgid,args | grep -E "NotchDeck\.app/Contents/MacOS/TermIsland" | grep -v grep
   launchctl list | grep -i termisland
   ```

> 背景：2026-12-23 排查确认，先前的 `TermIsland[67300]` 即使挂在 `gui/501/application.local.chen.termisland...` 下，仍在 `opencode[54579]`（`bun`）退出前 51ms 收到它发出的 `SIGKILL`；`SIGKILL` 无法被进程自身拦截，因此不能让 agent 会话跟踪/托管 `TermIsland` 进程。
> 另注意：`scripts/build-app.sh` 会优先使用本机钥匙串里的 `NotchDeck Local` 自签名证书（`SIGN_IDENTITY` 可覆盖），以固定 `designated requirement` 避免重编后 TCC 反复掉授权；无该证书时（如 CI/Release）自动回退 ad-hoc 签名。

## 版本升级与 GitHub Actions 发布规范

后续每次有功能或修复更新并推送到 `main` 时，要同步升级版本并打 `v*` tag（触发 `.github/workflows/release.yml` 构建并发布分架构 `dmg` + `zip`），避免更新无法在 Releases 中直观看到：

1. 按 SemVer 决定新版本号（兼容修复升 patch，新功能升 minor，如 `v0.1.1` → `v0.2.0`）。
2. 本机打包安装时显式传入 `VERSION=<x.y.z>`（`scripts/build-app.sh` 默认取最新 `v*` tag，打新 tag 前需显式指定新版本）：
   ```bash
   VERSION=<x.y.z> ./scripts/build-app.sh
   ```
3. 推送 `main` 后，经用户确认再创建并推送 `v<x.y.z>` tag，然后跟踪 `release.yml` 构建结果（注意 `macos-26` arm64 runner 偶发排队超时被取消，失败时先看 job 是否只是 runner 未分配）。
   ```bash
   git tag -a v<x.y.z> -m "NotchDeck v<x.y.z>"
   git push origin v<x.y.z>
   ```
