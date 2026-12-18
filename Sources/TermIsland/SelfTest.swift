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
    ]

    // MARK: 状态机场景

    static func snap(_ tail: [String], title: String = "✳ t") -> [TabSnapshot] {
        [TabSnapshot(wid: 1, widx: 2, wname: "proj — x", mini: false, ti: 1, tty: "/dev/ttysT",
                     title: title, procs: ["login", "-zsh", "claude"], selected: true, tail: tail)]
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
        // E：排序——先按状态分组，组内按模式排
        do {
            func item(_ name: String, _ st: AgentState, ago: TimeInterval) -> TermItem {
                TermItem(id: "/dev/\(name)", windowID: 1, tabIndex: 1, project: name, title: "", agent: .claude,
                         state: st, since: Date(timeIntervalSinceNow: -ago), runStart: nil, turnEndedAt: nil,
                         bgDetail: nil, unseen: false, isFront: false, reason: "", processes: [])
            }
            let list = [item("zeta", .idle, ago: 5), item("Alpha", .idle, ago: 50), item("item10", .running, ago: 1),
                        item("item2", .running, ago: 100), item("beta", .doneUnseen, ago: 30), item("mid", .background, ago: 9)]
            let byName = list.sorted { StatusModel.order($0, $1, mode: .name) }.map(\.project)
            check("E 名称：完成→运行→后台→空闲，组内 A→Z 且数字按数值",
                  byName == ["beta", "item2", "item10", "mid", "Alpha", "zeta"])
            let byRecent = list.sorted { StatusModel.order($0, $1, mode: .recent) }.map(\.project)
            check("E 最近变化在前", byRecent == ["beta", "item10", "item2", "mid", "zeta", "Alpha"])
            let byLongest = list.sorted { StatusModel.order($0, $1, mode: .longest) }.map(\.project)
            check("E 持续最久在前", byLongest == ["beta", "item2", "item10", "mid", "Alpha", "zeta"])
        }
        return ok
    }

    @MainActor
    static func run() -> Bool {
        var ok = scenarios()
        for c in cases {
            let (got, why) = StatusModel.judge(agent: c.agent, title: c.title, tail: c.tail)
            let pass = got == c.expect
            ok = ok && pass
            print("\(pass ? "PASS" : "FAIL")  \(c.name)  → \(got)（\(why)）")
        }
        return ok
    }
}
