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

    @MainActor
    static func run() -> Bool {
        var ok = true
        for c in cases {
            let (got, why) = StatusModel.judge(agent: c.agent, title: c.title, tail: c.tail)
            let pass = got == c.expect
            ok = ok && pass
            print("\(pass ? "PASS" : "FAIL")  \(c.name)  → \(got)（\(why)）")
        }
        return ok
    }
}
