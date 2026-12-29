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
