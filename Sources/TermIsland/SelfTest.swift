import AppKit
import Foundation

/// 判定规则自测：`TermIsland --selftest`。样本取自真实终端底部文字。
enum SelfTest {
    struct Case {
        let name: String
        let agent: AgentKind
        let title: String
        let tail: [String]
        let expect: StatusModel.Activity
    }

    static let cases: [Case] = [
        Case(name: "Claude 前台运行 + 后台 shell", agent: .claude, title: "◑ 终端 Agent",
             tail: ["❯ ", "  ⏵⏵ bypass permissions on · 1 shell · esc to interrupt · ↓ to manage"], expect: .running),
        Case(name: "Claude 回合结束、后台 shell 仍在跑", agent: .claude, title: "✳ 终端 Agent",
             tail: ["❯ ", "  ⏵⏵ bypass permissions on · 1 shell · ↓ to manage"], expect: .background),
        Case(name: "Claude 回合结束、后台 2 个 agent", agent: .claude, title: "✳ x",
             tail: ["❯ ", "  ⏵⏵ bypass permissions on · 2 agents · ↓ to manage"], expect: .background),
        Case(name: "Claude 空闲", agent: .claude, title: "✳ 轻量 SSH 部署平台",
             tail: ["❯ ", "  ⏵⏵ bypass permissions on (shift+tab to cycle)"], expect: .idle),
        Case(name: "Claude 空闲但正文提到 task", agent: .claude, title: "✳ x",
             tail: ["  ※ recap: 3 tasks 已完成", "❯ ", "  ⏵⏵ bypass permissions on (shift+tab to cycle)"], expect: .idle),
        Case(name: "Claude 空闲，倒数第二行以数字 + tasks 开头", agent: .claude, title: "✳ x",
             tail: ["2 tasks remaining in plan", "  ⏵⏵ bypass permissions on (shift+tab to cycle)"], expect: .idle),
        Case(name: "Codex 前台运行", agent: .codex, title: "",
             tail: ["• Working (12s • esc to interrupt)", "› Ask Codex to do anything"], expect: .running),
        Case(name: "Codex 后台 terminal", agent: .codex, title: "",
             tail: ["1 background terminal running · /ps to view · /stop to close", "› Ask Codex to do anything",
                    "Qwen4 · main", "← for agents · ? for shortcuts"], expect: .background),
        Case(name: "Codex 空闲", agent: .codex, title: "",
             tail: ["› Ask Codex to do anything", "Qwen4 · main", "← for agents · ? for shortcuts"], expect: .idle),
        Case(name: "OpenCode 空闲", agent: .opencode, title: "OC | x",
             tail: ["┃  Build · DeepSeek", "~/apps/ds"], expect: .idle),
        Case(name: "OpenCode 回合结束、后台 shell 仍在跑", agent: .opencode, title: "OC | x",
             tail: ["┃  Build · GLM-5.3-Flash OpenCode Go · max",
                    "  ~/code/ixxx:main   ↓ 1 shell · 265.3K (27%)  ctrl+p commands"], expect: .background),
        Case(name: "OpenCode 后台计数为 0 或正文提及不误判", agent: .opencode, title: "OC | x",
             tail: ["示例：↓ 1 shell", "┃  Build · DeepSeek",
                    "  ~/apps/ds   ↓ 0 shell · ctrl+p commands"], expect: .idle),
        Case(name: "Oh My Pi 前台运行（居中盲文）", agent: .omp, title: "π ⠙ 重构解析器",
             tail: ["π ⠙ 重构解析器"], expect: .running),
        Case(name: "Oh My Pi 前台运行（脉冲）", agent: .omp, title: "π ◔ 重构解析器",
             tail: [], expect: .running),
        Case(name: "Oh My Pi 前台运行（ASCII）", agent: .omp, title: "π / 重构解析器",
             tail: [], expect: .running),
        Case(name: "Oh My Pi 前台运行（静帧）", agent: .omp, title: "π : 重构解析器",
             tail: [], expect: .running),
        Case(name: "Oh My Pi 带标题前缀运行", agent: .omp, title: "🔵 π ⠋ 重构解析器",
             tail: [], expect: .running),
        Case(name: "Oh My Pi 等待用户", agent: .omp, title: "π ! 需要授权",
             tail: ["Subagents · 1 running"], expect: .waiting),
        Case(name: "Oh My Pi 空闲", agent: .omp, title: "π > 重构解析器",
             tail: ["π > 重构解析器"], expect: .idle),
        Case(name: "Oh My Pi 回合结束、子代理仍在跑", agent: .omp, title: "π > 重构解析器",
             tail: ["Subagents · 2 running", "π > 重构解析器"], expect: .background),
        Case(name: "Oh My Pi 回合结束、后台 job 仍在跑", agent: .omp, title: "π > 重构解析器",
             tail: ["⚙ 1", "π > 重构解析器"], expect: .background),
        Case(name: "Oh My Pi 徽标为 0 不误判后台", agent: .omp, title: "π > 重构解析器",
             tail: ["Subagents · 0 running", "AG 0 bg 0"], expect: .idle),
        Case(name: "Oh My Pi 正文提到 bg/AG 不误判后台", agent: .omp, title: "π > 重构解析器",
             tail: ["日志 bg 1 AG 2", "正常输出行", "π > 重构解析器"], expect: .idle),
        Case(name: "Oh My Pi 状态栏 bg 1", agent: .omp, title: "π > 重构解析器",
             tail: ["bg 1"], expect: .background),
        Case(name: "Oh My Pi 关闭标题状态时用尾部兜底", agent: .omp, title: "π: 重构解析器",
             tail: ["⎋ Working…"], expect: .running),
        Case(name: "Antigravity 前台运行", agent: .agy, title: "终端",
             tail: ["● Running (sleep 60) (ctrl+o to expand)", "⡿  Running command...",
                    "────────", "> Auto mode: edits & safe commands auto-approved (shift+tab to cycle)",
                    "────────", "esc to cancel    auto · Gemini Neon · high"], expect: .running),
        Case(name: "Antigravity 等待用户选择（⚑ 1 needs you）", agent: .agy, title: "终端",
             tail: ["  ↑/↓ Navigate · enter Select · esc Skip · ctrl+r Review",
                    "────────",
                    "esc to cancel   auto · Gemini Helium · xhigh · ⚑ 1 needs you · alt+[ agents"],
             expect: .waiting),
        Case(name: "Antigravity 回合结束、后台任务仍在跑", agent: .agy, title: "终端",
             tail: ["  ● [17:02:03] sleep 60 running", "────────", ">", "────────",
                    "? for shortcuts   auto · Gemini Neon · high · 1 task(s) · /tasks"],
             expect: .background),
        Case(name: "Antigravity 回合结束、多个 subagent 仍在跑", agent: .agy, title: "终端",
             tail: ["  ● Agent(self: 开发者) · Gemini Helium  Reading file · 2m12s", "────────",
                    "? for shortcuts   auto · Gemini Helium · xhigh · 4 subagents · /agents"],
             expect: .background),
        Case(name: "Antigravity 回合结束、1 个 subagent 与 1 个后台任务并存", agent: .agy, title: "终端",
             tail: ["────────", ">", "────────",
                    "? for shortcuts   auto · Gemini Helium · xhigh · 1 task(s) · /tasks · 1 subagent · /agents"],
             expect: .background),
        Case(name: "Antigravity 正文提到 subagents/esc 不误判", agent: .agy, title: "终端",
             tail: ["示例：4 subagents · /agents 与 esc to cancel", "────────", ">", "────────",
                    "? for shortcuts   auto · Gemini Helium · xhigh"],
             expect: .idle),
        Case(name: "Antigravity 空闲", agent: .agy, title: "终端",
             tail: ["────────", ">", "────────", "? for shortcuts   auto · Gemini Neon · high"],
             expect: .idle),
    ]

    // MARK: 状态机场景

    static func snap(_ tail: [String], title: String = "✳ t") -> [TabSnapshot] {
        [TabSnapshot(wid: 1, widx: 2, wname: "proj — x", mini: false, ti: 1, tty: "/dev/ttysT",
                     title: title, procs: ["login", "-zsh", "claude"], selected: true, tail: tail)]
    }
    static func ompSnap(_ title: String, tail: [String] = []) -> [TabSnapshot] {
        [TabSnapshot(wid: 1, widx: 2, wname: "proj — x", mini: false, ti: 1, tty: "/dev/ttysT",
                     title: title, procs: ["login", "zsh", "bun", "omp"], selected: true, tail: tail)]
    }
    static let fgRun = ["❯ ", "  ⏵⏵ bypass permissions on · esc to interrupt"]
    static let bgRun = ["❯ ", "  ⏵⏵ bypass permissions on · 1 shell · ↓ to manage"]
    static let idle = ["❯ ", "  ⏵⏵ bypass permissions on (shift+tab to cycle)"]

    @MainActor
    static func scenarios() -> Bool {
        var ok = true
        func check(_ name: String, _ cond: Bool) {
            ok = ok && cond
            print("\(cond ? "PASS" : "FAIL")  \(name)")
        }

        // A：运行 → 回合结束(后台) 未看 → 全部结束 → 完成提醒
        do {
            let m = StatusModel(); m.muted = true
            m.apply(snap(idle))                       // 首轮
            m.apply(snap(fgRun, title: "◐ t"))
            check("A 运行中", m.items[0].state == .running)
            m.apply(snap(bgRun))
            check("A 回合结束 → 后台运行且未看", m.items[0].state == .background && m.items[0].unseen)
            check("A 回合结束提醒（turnEnded）", m.flash?.kind == .turnEnded)
            check("A 后台摘要为 1 shell", m.items[0].bgDetail == "1 shell")
            m.apply(snap(idle))
            check("A 空闲一次仍保持后台（防抖）", m.items[0].state == .background)
            m.apply(snap(idle))
            check("A 全部结束 → 完成未看", m.items[0].state == .doneUnseen)
            check("A 完成提醒（completed）", m.flash?.kind == .completed)
            check("A 记录含回合结束时间与后台时长",
                  m.history.count == 1 && m.history[0].turnEndedAt != nil && m.history[0].backgroundDuration != nil)
        }
        // B：回合结束后已看过 → 后台结束时安静收尾
        do {
            let m = StatusModel(); m.muted = true
            m.apply(snap(idle))
            m.apply(snap(fgRun, title: "◐ t"))
            m.apply(snap(bgRun))
            m.markSeen("/dev/ttysT")
            check("B 看过后不再未看", m.items[0].unseen == false && m.items[0].state == .background)
            m.apply(snap(bgRun))
            check("B 下一轮仍保持已看", m.items[0].unseen == false)
            let flashBefore = m.flash?.id
            m.apply(snap(idle)); m.apply(snap(idle))
            check("B 全部结束 → 空闲（不再标未看）", m.items[0].state == .idle)
            check("B 不弹新的完成提醒", m.flash?.id == flashBefore)
            check("B 仍记入完成记录", m.history.count == 1)
        }
        // C：没有后台任务的普通完成
        do {
            let m = StatusModel(); m.muted = true
            m.apply(snap(idle))
            m.apply(snap(fgRun, title: "◐ t"))
            m.apply(snap(idle)); m.apply(snap(idle))
            check("C 完成未看", m.items[0].state == .doneUnseen)
            check("C 记录无回合结束时间", m.history.count == 1 && m.history[0].turnEndedAt == nil)
        }
        // D：启动时就处于后台运行，不应提醒
        do {
            let m = StatusModel(); m.muted = true
            m.apply(snap(bgRun))
            check("D 启动即后台运行：不标未看、不提醒", m.items[0].state == .background && !m.items[0].unseen && m.flash == nil)
        }
        // F：OMP 进程识别、标题状态与普通完成
        do {
            let m = StatusModel(); m.muted = true
            m.apply(ompSnap("π > 重构解析器"))
            check("F OMP 识别与空闲", m.items[0].agent == .omp && m.items[0].state == .idle)
            m.apply(ompSnap("π ⠙ 重构解析器"))
            check("F OMP 标题运行", m.items[0].state == .running)
            m.apply(ompSnap("π > 重构解析器"))
            m.apply(ompSnap("π > 重构解析器"))
            check("F OMP 完成未看", m.items[0].state == .doneUnseen)
            check("F OMP 会话标题去掉 π 与状态符", m.items[0].title == "重构解析器")
        }
        // E：排序——先按状态分组，组内按模式排
        do {
            func item(_ name: String, _ st: AgentState, ago: TimeInterval) -> TermItem {
                TermItem(id: "/dev/\(name)", windowID: 1, tabIndex: 1, project: name, title: "", agent: .claude,
                         state: st, since: Date(timeIntervalSinceNow: -ago), runStart: nil, turnEndedAt: nil,
                         bgDetail: nil, unseen: false, isFront: false, reason: "", processes: [])
            }
            let list = [item("zeta", .idle, ago: 5), item("Alpha", .idle, ago: 50), item("item10", .running, ago: 1),
                        item("item2", .running, ago: 100), item("beta", .doneUnseen, ago: 30), item("mid", .background, ago: 9),
                        item("ask", .waiting, ago: 3)]
            let byName = list.sorted { StatusModel.order($0, $1, mode: .name) }.map(\.project)
            check("E 名称：等你→完成→运行→后台→空闲，组内 A→Z 且数字按数值",
                  byName == ["ask", "beta", "item2", "item10", "mid", "Alpha", "zeta"])
            let byRecent = list.sorted { StatusModel.order($0, $1, mode: .recent) }.map(\.project)
            check("E 最近变化在前", byRecent == ["ask", "beta", "item10", "item2", "mid", "zeta", "Alpha"])
            let byLongest = list.sorted { StatusModel.order($0, $1, mode: .longest) }.map(\.project)
            check("E 持续最久在前", byLongest == ["ask", "beta", "item2", "item10", "mid", "Alpha", "zeta"])
        }
        // G：Antigravity 运行 → 等你处理（提醒但不记完成）→ 继续运行 → 空闲完成
        do {
            let m = StatusModel(); m.muted = true
            let agySnap: ([String]) -> [TabSnapshot] = { tail in
                [TabSnapshot(wid: 2, widx: 2, wname: "dpg — agy", mini: false, ti: 1, tty: "/dev/ttysA",
                             title: "终端", procs: ["login", "-zsh", "agy"], selected: true, tail: tail)]
            }
            m.apply(agySnap(["────────", "? for shortcuts   auto · Gemini Helium · xhigh"]))
            m.apply(agySnap(["────────", "esc to cancel   auto · Gemini Helium · xhigh"]))
            check("G agy 运行中", m.items[0].state == .running)
            m.apply(agySnap(["────────", "esc to cancel   auto · Gemini Helium · xhigh · ⚑ 1 needs you · alt+[ agents"]))
            check("G agy 进入等你处理并弹出 waiting 提醒",
                  m.items[0].state == .waiting && m.waitingCount == 1 && m.flash?.kind == .waiting)
            check("G 等你处理不计入完成记录", m.history.isEmpty)
            m.apply(agySnap(["────────", "esc to cancel   auto · Gemini Helium · xhigh"]))
            check("G 用户回应后回到运行中", m.items[0].state == .running && m.waitingCount == 0)
            m.apply(agySnap(["────────", "? for shortcuts   auto · Gemini Helium · xhigh"]))
            m.apply(agySnap(["────────", "? for shortcuts   auto · Gemini Helium · xhigh"]))
            check("G 最终完成未看并记入历史", m.items[0].state == .doneUnseen && m.history.count == 1)
        }
        return ok
    }

    @MainActor
    static func run() -> Bool {
        var ok = scenarios()
        func check(_ name: String, _ cond: Bool) {
            ok = ok && cond
            print("\(cond ? "PASS" : "FAIL")  \(name)")
        }

        check("进程识别：OMP 原生进程名",
              AgentProcessProbe.isOMP(comm: "omp", args: "/usr/local/bin/omp --offline"))
        check("进程识别：Bun 执行 omp 入口",
              AgentProcessProbe.isOMP(comm: "bun", args: "bun /Users/chen/.bun/bin/omp --offline"))
        check("进程识别：Bun 执行 pi-coding-agent",
              AgentProcessProbe.isOMP(comm: "bun",
                                      args: "bun /Users/chen/.bun/install/global/node_modules/@oh-my-pi/pi-coding-agent/dist/cli.js"))
        check("进程识别：普通 bun 脚本不算 OMP",
              !AgentProcessProbe.isOMP(comm: "bun", args: "bun /tmp/dev-server.js"))
        check("进程识别：普通脚本参数里的 /omp 不算 OMP",
              !AgentProcessProbe.isOMP(comm: "bun", args: "bun /tmp/tool.js /usr/local/bin/omp"))
        check("进程识别：bun run omp 不误判为 OMP",
              !AgentProcessProbe.isOMP(comm: "bun", args: "bun run omp"))
        check("进程识别：bunx omp",
              AgentProcessProbe.isOMP(comm: "bunx", args: "bunx omp --offline"))
        check("进程识别：agy（Antigravity CLI）",
              AgentProcessProbe.isKnownAgent(comm: "agy", args: "/Users/chen/.local/bin/agy")
                && StatusModel.detectAgent(["login", "-zsh", "agy"]) == .agy)
        check("Antigravity 默认/残留 OMP 标题视为空，自定义标题保留",
              StatusModel.cleanTitle("终端", agent: .agy) == ""
                && StatusModel.cleanTitle("Terminal", agent: .agy) == ""
                && StatusModel.cleanTitle("π > 📊 ANALYZ: Analyze project structure", agent: .agy) == ""
                && StatusModel.cleanTitle("部署排查", agent: .agy) == "部署排查")
        let agySubReason = StatusModel.judge(
            agent: .agy, title: "终端",
            tail: ["────────", "? for shortcuts   auto · Gemini Helium · xhigh · 4 subagents · /agents"]).1
        let agyBothReason = StatusModel.judge(
            agent: .agy, title: "终端",
            tail: ["────────", "? for shortcuts   auto · Gemini Helium · xhigh · 1 task(s) · /tasks · 1 subagent · /agents"]).1
        let agyNeedsYou = StatusModel.judge(
            agent: .agy, title: "终端",
            tail: ["────────", "esc to cancel   auto · Gemini Helium · xhigh · ⚑ 1 needs you · alt+[ agents"]).0
        check("Antigravity 后台摘要：4 subagents / 1 task + 1 subagent；needs you 为 waiting",
              StatusModel.bgDetail(from: agySubReason) == "4 subagents"
                && StatusModel.bgDetail(from: agyBothReason) == "1 task / 1 subagent"
                && agyNeedsYou == .waiting)
        let parsed = AgentProcessProbe.parse(
            "123 ttys001 bun            bun /Users/chen/.bun/bin/omp --offline\n")
        check("进程识别：解析 ps 的 ucomm 与 args",
              parsed.count == 1 && parsed[0].tty == "ttys001" && parsed[0].isOMP)
        check("进程识别：只有 omp 或已解析的 bun 才算 agent",
              StatusModel.detectAgent(["login", "zsh", "omp"]) == .omp
                && StatusModel.detectAgent(["login", "zsh", "bun"]) == .none)
        check("编辑器识别：RSCode 预设",
              EditorLauncher.name(for: "com.rokartur.rscode") == "RSCode")
        do {
            let def = ShortcutSpec.defaultScreenshot
            let encoded = try? JSONEncoder().encode(def)
            let decoded = encoded.flatMap { try? JSONDecoder().decode(ShortcutSpec.self, from: $0) }
            let invalid = ShortcutSpec(keyCode: def.keyCode, modifiers: 0)
            check("截图快捷键：默认 ⇧⌘X、编解码与修饰键校验",
                  def.displayString == "⇧⌘X" && def.isValid && decoded == def && !invalid.isValid)
        }
        do {
            let r = AnnotationGeometry.normalizedRect(from: CGPoint(x: 80, y: 60), to: CGPoint(x: 20, y: 10))
            let sq = AnnotationGeometry.normalizedRect(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 50, y: 25), square: true)
            let snap = AnnotationGeometry.snappedEnd(from: .zero, to: CGPoint(x: 100, y: 8), snap45: true)
            let session = AnnotationSession()
            let a = AnnotationItem.ellipse(rect: CGRect(x: 10, y: 10, width: 40, height: 30), color: .defaultColor, lineWidth: 4)
            let b = AnnotationItem.text(origin: CGPoint(x: 20, y: 50), text: "标注测试", color: .defaultColor, fontSize: 18)
            session.append(a); session.append(b)
            session.undo()
            let afterUndo = session.items == [a] && session.canRedo
            session.redo()
            let afterRedo = session.items == [a, b] && !session.canRedo
            session.undo()
            session.append(.rect(rect: CGRect(x: 5, y: 5, width: 20, height: 20), color: .defaultColor, lineWidth: 3))
            let clearedRedo = !session.canRedo

            // 生成 200x120 纯黑原图并叠加全部 6 种标注导出 PNG 验证像素与尺寸
            let cs = CGColorSpaceCreateDeviceRGB()
            let baseCtx = CGContext(data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            baseCtx.setFillColor(CGColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 1))
            baseCtx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
            let baseImg = baseCtx.makeImage()!
            let allItems: [AnnotationItem] = [
                .rect(rect: CGRect(x: 10, y: 10, width: 40, height: 30), color: .defaultColor, lineWidth: 3),
                .ellipse(rect: CGRect(x: 60, y: 10, width: 40, height: 30), color: AnnotationColor.presets[1], lineWidth: 3),
                .arrow(start: CGPoint(x: 10, y: 60), end: CGPoint(x: 90, y: 60), color: AnnotationColor.presets[3], lineWidth: 4),
                .freehand(points: [CGPoint(x: 10, y: 90), CGPoint(x: 40, y: 80), CGPoint(x: 80, y: 100)],
                          color: AnnotationColor.presets[4], lineWidth: 3),
                .mosaic(rect: CGRect(x: 110, y: 10, width: 60, height: 40), blockSize: 10),
                .text(origin: CGPoint(x: 110, y: 65), text: "OK 圈注", color: AnnotationColor.presets[5], fontSize: 16),
            ]
            let rawPNG = NSBitmapImageRep(cgImage: baseImg).representation(using: .png, properties: [:])
            let rendered = ScreenshotRenderer.renderPNG(baseImage: baseImg, canvasSize: CGSize(width: 100, height: 60), items: allItems)
            let outImg = rendered.flatMap { NSImage(data: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            check("截图标注：几何/撤销重做/6 类标注高清合成",
                  r == CGRect(x: 20, y: 10, width: 60, height: 50)
                    && sq == CGRect(x: 10, y: 10, width: 40, height: 40)
                    && abs(snap.y) < 0.01
                    && afterUndo && afterRedo && clearedRedo
                    && outImg?.width == 200 && outImg?.height == 120
                    && rendered != nil && rendered != rawPNG)
            let full = ScreenshotCropper.crop(cgImage: baseImg, logicalSize: CGSize(width: 100, height: 60), selection: nil)
            let part = ScreenshotCropper.crop(cgImage: baseImg, logicalSize: CGSize(width: 100, height: 60),
                                              selection: CGRect(x: 10, y: 15, width: 40, height: 25))
            check("截图选区：单击判全屏、拖拽按 2x 精确裁剪",
                  ScreenshotCropper.isClick(from: .zero, to: CGPoint(x: 3, y: 4))
                    && !ScreenshotCropper.isClick(from: .zero, to: CGPoint(x: 10, y: 0))
                    && full?.cgImage.width == 200 && full?.cgImage.height == 120
                    && part?.cgImage.width == 80 && part?.cgImage.height == 50
                    && part?.logicalSize == CGSize(width: 40, height: 25))

            // 翻译 OCR 同行合并、段落合并、目标语言/代码过滤、去重缓存、流式 TSV / VLM 解析与覆盖合成测试
            let sameLineBlocks = [
                OCRTextBlock(rect: CGRect(x: 10, y: 10, width: 42, height: 14), text: "Click"),
                OCRTextBlock(rect: CGRect(x: 56, y: 10, width: 60, height: 14), text: "Settings"),
                OCRTextBlock(rect: CGRect(x: 240, y: 10, width: 80, height: 14), text: "Sidebar"),
            ]
            let lineMerged = ScreenshotOCR.mergeSameLine(sameLineBlocks)
            let paraBlocks = [
                OCRTextBlock(rect: CGRect(x: 10, y: 10, width: 100, height: 14), text: "Hello"),
                OCRTextBlock(rect: CGRect(x: 10, y: 27, width: 92, height: 14), text: "world"),
                OCRTextBlock(rect: CGRect(x: 240, y: 10, width: 80, height: 14), text: "Sidebar"),
            ]
            let merged = ScreenshotOCR.mergeParagraphs(paraBlocks)

            // 本地整理器：过滤已有中文/路径/命令/短缩写 + 去重 + 缓存分流
            let testCache = TranslationCache()
            testCache.set(target: .zhCN, text: "Cancel", translation: "取消")
            let bg = AnnotationColor(id: "bg", r: 0.1, g: 0.1, b: 0.1)
            let fg = AnnotationColor(id: "fg", r: 0.95, g: 0.95, b: 0.95)
            let preparedSamples: [PreparedOCRBlock] = [
                PreparedOCRBlock(rect: CGRect(x: 0, y: 0, width: 80, height: 16), text: "已安装并重启 NotchDeck", lineCount: 1, backgroundColor: bg, textColor: fg),
                PreparedOCRBlock(rect: CGRect(x: 0, y: 20, width: 80, height: 16), text: "/Users/chen/apps/tm/Sources/Foo.swift", lineCount: 1, backgroundColor: bg, textColor: fg),
                PreparedOCRBlock(rect: CGRect(x: 0, y: 40, width: 80, height: 16), text: "git push origin v0.3.0", lineCount: 1, backgroundColor: bg, textColor: fg),
                PreparedOCRBlock(rect: CGRect(x: 0, y: 60, width: 80, height: 16), text: "Cancel", lineCount: 1, backgroundColor: bg, textColor: fg),
                PreparedOCRBlock(rect: CGRect(x: 0, y: 80, width: 80, height: 16), text: "Save changes", lineCount: 1, backgroundColor: bg, textColor: fg),
                PreparedOCRBlock(rect: CGRect(x: 0, y: 100, width: 80, height: 16), text: "Save changes", lineCount: 1, backgroundColor: bg, textColor: fg),
            ]
            let plan = TranslationOrganizer.buildPlan(from: preparedSamples, target: .zhCN, cache: testCache)

            // 流式 TSV 解析（跨 chunk <think> + tab/冒号 + 尾部无换行）
            var tsvParser = StreamingTSVLineParser(expectedCount: 3)
            let r1 = tsvParser.feed("<thi")
            let r2 = tsvParser.feed("nk>draft</think>\n0\t保存更改\n1: 侧")
            let r3 = tsvParser.feed("边栏\n2\t完成")
            let r4 = tsvParser.finish()
            let tsvAll = r1 + r2 + r3 + r4

            // VLM NDJSON 解析
            let vlmLine = TranslationClient.parseVLMJSONLine("{\"box\":[100,200,500,300],\"dst\":\"连接失败\"}")
            let vlmArr = TranslationClient.parseVLMJSONArray("[{\"box\":[0,0,1000,500],\"dst\":\"测试\"}]")

            let pDict = TranslationClient.parseTranslations(
                "<think>ok</think>\n```json\n{\"0\": \"你好，世界\", \"1\": \"侧边栏\"}\n```",
                expectedCount: 2, fallbacks: ["a", "b"]
            )
            let pArr = TranslationClient.parseTranslations(
                "```json\n[\"保存\", \"取消\"]\n```",
                expectedCount: 2, fallbacks: ["Save", "Cancel"]
            )
            let sampler = BitmapColorSampler(cgImage: baseImg, canvasSize: CGSize(width: 100, height: 60))
            let sampled = sampler?.sampleColors(for: CGRect(x: 10, y: 10, width: 40, height: 20))
            let overlay = TranslationOverlay(
                rect: CGRect(x: 10, y: 10, width: 80, height: 24),
                originalText: "Save changes",
                translatedText: "保存更改",
                lineCount: 1,
                backgroundColor: AnnotationColor(id: "bg", r: 0.9, g: 0.9, b: 0.9),
                textColor: AnnotationColor(id: "fg", r: 0.1, g: 0.1, b: 0.1)
            )
            let translatedPNG = ScreenshotRenderer.renderPNG(
                baseImage: baseImg,
                canvasSize: CGSize(width: 100, height: 60),
                items: [],
                translationOverlays: [overlay]
            )
            check("截图翻译：同行/段落合并、语言噪声过滤、去重缓存、流式TSV/VLM解析与覆盖合成",
                  lineMerged.count == 2 && lineMerged[0].text == "Click Settings" && lineMerged[1].text == "Sidebar"
                    && merged.count == 2 && merged[0].text == "Hello world" && merged[0].lineCount == 2
                    && !ScreenshotOCR.needsTranslation("12:34", target: .zhCN)
                    && !ScreenshotOCR.needsTranslation("已安装并重启 NotchDeck", target: .zhCN)
                    && !ScreenshotOCR.needsTranslation("https://github.com/chen/tm", target: .zhCN)
                    && !ScreenshotOCR.needsTranslation("handleTranslateAction", target: .zhCN)
                    && ScreenshotOCR.needsTranslation("Save changes", target: .zhCN)
                    && ScreenshotOCR.needsTranslation("Settings", target: .zhCN)
                    && !ScreenshotOCR.needsTranslation("Save changes", target: .en)
                    && ScreenshotOCR.needsTranslation("保存更改", target: .en)
                    && plan.skippedCount == 3 && plan.cachedOverlays.count == 1
                    && plan.uniqueTexts == ["Save changes"] && plan.dedupSavedCount == 1
                    && tsvAll.count == 3 && tsvAll[0].1 == "保存更改" && tsvAll[1].1 == "侧边栏" && tsvAll[2].1 == "完成"
                    && vlmLine?.translatedText == "连接失败" && vlmArr.count == 1
                    && pDict == ["你好，世界", "侧边栏"]
                    && pArr == ["保存", "取消"]
                    && sampled != nil
                    && translatedPNG != nil && translatedPNG != rawPNG)
        }
        let ocBgReason = StatusModel.judge(
            agent: .opencode, title: "OC | x",
            tail: ["  ~/code/ixxx:main   ↓ 1 shell · 265.3K (27%)  ctrl+p commands"]).1
        check("OpenCode 后台摘要：1 shell",
              StatusModel.bgDetail(from: ocBgReason) == "1 shell")
        check("OMP 标题：运行",
              StatusModel.cleanTitle("π ⠙ 重构解析器", agent: .omp) == "重构解析器")
        check("OMP 标题：带前缀",
              StatusModel.cleanTitle("🔵 π > 会话", agent: .omp) == "会话")
        check("OMP 标题：等待用户",
              StatusModel.cleanTitle("π ! 等待授权", agent: .omp) == "等待授权")
        check("OMP 标题：关闭状态分隔符",
              StatusModel.cleanTitle("π: 旧格式", agent: .omp) == "旧格式")

        for c in cases {
            let (got, why) = StatusModel.judge(agent: c.agent, title: c.title, tail: c.tail)
            let pass = got == c.expect
            ok = ok && pass
            print("\(pass ? "PASS" : "FAIL")  \(c.name)  → \(got)（\(why)）")
        }
        return ok
    }
}

/// 真实端到端截图翻译全链路耗时基准测试（`--bench-translate`）。
enum TranslationBenchmark {
    /// 生成逼真的 2560×1600 Retina 混合桌面界面图（含英文设置项、中文状态栏、代码路径、重复按钮）。
    @MainActor
    static func makeMixedDesktopScreenshot() -> (cgImage: CGImage, logicalSize: CGSize)? {
        let w = 2560, h = 1600
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = g

        NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 22, weight: .regular),
            .foregroundColor: NSColor(white: 0.90, alpha: 1),
        ]
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.55, green: 0.78, blue: 0.98, alpha: 1),
        ]

        // 顶部栏（中文 + 混合）
        ("NotchDeck 设置 · 终端状态监控与截图工具" as NSString).draw(at: NSPoint(x: 60, y: h - 75), withAttributes: titleAttrs)

        // 左栏：20 条中文导航与状态（中文目标下应被全部跳过！）
        let leftChinese = [
            "会话总览", "终端状态诊断", "快捷键设置", "外观与主题",
            "已安装并重启 NotchDeck", "当前有 3 个终端正在运行", "后台任务已独立托管",
            "屏幕录制权限已开启", "自动检测本地模型服务", "仅复制到剪贴板",
            "按回车完成并复制", "轻点一下直接截全屏", "拖拽框选局部区域",
            "支持矩形圆圈箭头画笔", "服务离线自动置灰提示", "无需手动输入密钥",
            "最近读取耗时 180 ms", "正在监听 14 个进程", "未发现异常终端", "登录时自动启动",
        ]
        for (i, line) in leftChinese.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 60, y: h - 160 - i * 64), withAttributes: textAttrs)
        }

        // 中栏：20 条英文设置与文档说明（真正需要翻译！）
        let midEnglish = [
            "Enable automatic background synchronization",
            "Unable to connect to the remote host",
            "Check for updates automatically on startup",
            "Configure global keyboard shortcuts for capture",
            "Show line numbers and git diff indicators",
            "Authentication failed: please verify your token",
            "Click anywhere to capture full screen",
            "Drag to select a specific window or region",
            "Export annotated screenshot as high-res PNG",
            "Switch between original and translated text",
            "Hold Shift to constrain straight lines",
            "Automatically save changes when leaving editor",
            "Clear local translation cache and history",
            "Hardware acceleration improves rendering speed",
            "Network proxy settings and timeout limits",
            "Privacy and Screen Recording permissions",
            "Review pending changes before creating a tag",
            "Background processes run independently",
            "No warnings or errors found in workspace",
            "Reset all preferences to default values",
        ]
        for (i, line) in midEnglish.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 680, y: h - 160 - i * 64), withAttributes: textAttrs)
        }

        // 右栏：12 条技术路径/命令/版本号 + 8 个重复 UI 按钮（技术噪声应跳过，重复按钮应去重！）
        let rightTech = [
            "/Users/chen/apps/tm/Sources/TermIsland/ScreenshotTranslator.swift",
            "http://127.0.0.1:28180/v1/chat/completions",
            "git push origin v0.3.0",
            "codesign --verify --strict build/NotchDeck.app",
            "PID=82762 PPID=1 PGID=82762",
            "com.apple.Terminal",
            "2560 × 1600",
            "142 MB",
            "v0.3.0",
            "0x7ff81234abcd",
            "handleTranslateAction",
            "2027-01-01 14:20:52",
        ]
        for (i, line) in rightTech.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 1620, y: h - 160 - i * 64), withAttributes: subAttrs)
        }
        let repeatButtons = ["Cancel", "Save", "Settings", "Open", "Cancel", "Save", "Settings", "Open"]
        for (i, line) in repeatButtons.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 1620, y: h - 160 - (rightTech.count + i) * 64), withAttributes: textAttrs)
        }

        guard let cg = rep.cgImage else { return nil }
        return (cg, CGSize(width: 1280, height: 800))
    }

    static func run(cgImage: CGImage, logicalSize: CGSize) async -> Bool {
        let config = TranslationConfig(
            baseURL: "http://127.0.0.1:28180/v1",
            model: "qwen4-35b-a3b",
            keychainService: "inkling-api-key",
            customAPIKey: "",
            target: .zhCN,
            engine: .fastOCR
        )

        print("=== NotchDeck 截图翻译端到端耗时测试（2560×1600 Retina 混合桌面图）===")
        let tProbe = CFAbsoluteTimeGetCurrent()
        let avail = await TranslationClient.checkAvailability(config: config)
        let probeMs = Int(((CFAbsoluteTimeGetCurrent() - tProbe) * 1000).rounded())
        guard case .available(let activeModel) = avail else {
            print("FAIL  模型服务不可用：\(avail)（探活 \(probeMs)ms）")
            return false
        }
        print("服务探活: \(probeMs)ms | 在线模型: \(activeModel)")

        // --- 场景 1：冷启动（清缓存，包含 OCR + 过滤整理 + 单次 SSE 流式翻译 + PNG 合成）---
        TranslationCache.shared.clear()
        let tCold0 = CFAbsoluteTimeGetCurrent()
        let prepared: PreparedOCRResult
        do {
            prepared = try await ScreenshotOCR.prepare(cgImage: cgImage, canvasSize: logicalSize, target: config.target)
        } catch {
            print("FAIL  OCR 失败：\(error.localizedDescription)")
            return false
        }
        let tAfterOCR = CFAbsoluteTimeGetCurrent()
        let plan = TranslationOrganizer.buildPlan(from: prepared.blocks, target: config.target)
        let organizeMs = Int(((CFAbsoluteTimeGetCurrent() - tAfterOCR) * 1000).rounded())

        print(String(
            format: "OCR 识别: %dms | 合并+色盘采样: %dms | 本地整理: %dms | 原始框 %d → 合并 %d → 过滤后 %d（跳过 %d 条中文/噪声，去重省 %d 条）→ 实发 AI %d 条",
            prepared.ocrMs, prepared.postProcessMs, organizeMs,
            prepared.rawObservationCount, prepared.blocks.count,
            plan.candidateBlocks.count, plan.skippedCount, plan.dedupSavedCount, plan.uniqueTexts.count
        ))

        actor BenchCollector {
            var firstMs = -1
            var count = 0
            var overlays: [TranslationOverlay] = []

            init(initialOverlays: [TranslationOverlay] = []) {
                self.overlays = initialOverlays
            }

            func record(startTime: CFAbsoluteTime, added: [TranslationOverlay] = [], increment: Int = 1) {
                if firstMs < 0 {
                    firstMs = Int(((CFAbsoluteTimeGetCurrent() - startTime) * 1000).rounded())
                }
                count += increment
                if !added.isEmpty { overlays.append(contentsOf: added) }
            }
        }

        let tAI0 = CFAbsoluteTimeGetCurrent()
        let coldCol = BenchCollector(initialOverlays: plan.cachedOverlays)
        do {
            _ = try await TranslationClient.translateStreaming(
                texts: plan.uniqueTexts,
                model: activeModel,
                config: config
            ) { idx, dst in
                TranslationCache.shared.set(target: config.target, text: plan.uniqueTexts[idx], translation: dst)
                let added = plan.uniqueToBlocks[idx].map { b in
                    TranslationOverlay(
                        rect: b.rect, originalText: b.text, translatedText: dst,
                        lineCount: b.lineCount, backgroundColor: b.backgroundColor, textColor: b.textColor
                    )
                }
                await coldCol.record(startTime: tAI0, added: added, increment: added.count)
            }
        } catch {
            print("FAIL  流式翻译失败：\(error.localizedDescription)")
            return false
        }
        let aiMs = Int(((CFAbsoluteTimeGetCurrent() - tAI0) * 1000).rounded())
        let firstOverlayMs = await coldCol.firstMs
        let overlays = await coldCol.overlays

        let tRender0 = CFAbsoluteTimeGetCurrent()
        let png = ScreenshotRenderer.renderPNG(
            baseImage: cgImage, canvasSize: logicalSize, items: [], translationOverlays: overlays
        )
        let renderMs = Int(((CFAbsoluteTimeGetCurrent() - tRender0) * 1000).rounded())
        let coldTotalMs = Int(((CFAbsoluteTimeGetCurrent() - tCold0) * 1000).rounded())
        let prewarmTotalMs = organizeMs + aiMs + renderMs

        print("[场景1 极速OCR+流式(冷启动)] 首条译文(点翻译后): \(firstOverlayMs)ms | AI流式总计: \(aiMs)ms | 高清PNG合成: \(renderMs)ms | 含OCR总计: \(coldTotalMs)ms | 预热后点翻译总计: \(prewarmTotalMs)ms | 覆盖数: \(overlays.count) | PNG: \((png?.count ?? 0) / 1024)KB")

        // --- 场景 2：KV 缓存热态 + 模拟无本地缓存的第二次全新截图（测试稳态 AI 耗时）---
        TranslationCache.shared.clear()
        let tWarm0 = CFAbsoluteTimeGetCurrent()
        let warmCol = BenchCollector()
        do {
            _ = try await TranslationClient.translateStreaming(
                texts: plan.uniqueTexts,
                model: activeModel,
                config: config
            ) { idx, dst in
                TranslationCache.shared.set(target: config.target, text: plan.uniqueTexts[idx], translation: dst)
                await warmCol.record(startTime: tWarm0, increment: plan.uniqueToBlocks[idx].count)
            }
        } catch {
            print("FAIL  热态翻译失败：\(error.localizedDescription)")
            return false
        }
        let warmAIMs = Int(((CFAbsoluteTimeGetCurrent() - tWarm0) * 1000).rounded())
        let warmFirstMs = await warmCol.firstMs
        let warmCount = await warmCol.count
        print("[场景2 预热OCR+KV热态(新图)] 首条译文: \(warmFirstMs)ms | AI流式总计: \(warmAIMs)ms | 点翻译→完成: \(organizeMs + warmAIMs + renderMs)ms | 覆盖数: \(warmCount)")

        // --- 场景 3：同会话二次翻译（本地 LRU 缓存全命中）---
        let tCache0 = CFAbsoluteTimeGetCurrent()
        let cachedPlan = TranslationOrganizer.buildPlan(from: prepared.blocks, target: config.target)
        let cacheMs = Int(((CFAbsoluteTimeGetCurrent() - tCache0) * 1000).rounded())
        print("[场景3 本地缓存命中] 命中: \(cachedPlan.cachedOverlays.count)/\(cachedPlan.candidateBlocks.count) | 需发AI: \(cachedPlan.uniqueTexts.count) | 耗时: \(cacheMs)ms")

        // --- 场景 4：1-pass VLM 视觉直出对照 ---
        let tVLM0 = CFAbsoluteTimeGetCurrent()
        let vlmCol = BenchCollector()
        do {
            _ = try await TranslationClient.translateImageWithVLM(
                cgImage: cgImage,
                model: activeModel,
                config: config
            ) { _ in
                await vlmCol.record(startTime: tVLM0)
            }
        } catch {
            print("WARN  VLM 对照失败：\(error.localizedDescription)")
        }
        let vlmMs = Int(((CFAbsoluteTimeGetCurrent() - tVLM0) * 1000).rounded())
        let vlmFirstMs = await vlmCol.firstMs
        let vlmCount = await vlmCol.count
        print("[场景4 1-pass VLM 视觉直出对照] 首条译文: \(vlmFirstMs)ms | 总耗时: \(vlmMs)ms | 识别覆盖数: \(vlmCount)")

        return png != nil && !overlays.isEmpty
    }
}
