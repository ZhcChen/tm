import Foundation

struct AgentProcessInfo {
    let pid: pid_t
    let tty: String
    let comm: String
    let args: String

    var isOMP: Bool { AgentProcessProbe.isOMP(comm: comm, args: args) }
    var isKnownAgent: Bool { AgentProcessProbe.isKnownAgent(comm: comm, args: args) }
}

/// 识别终端里的 agent 进程。Bun 安装的 `omp` 在 macOS 上的进程名仍是 `bun`，
/// 必须结合完整参数判断，不能把所有 Bun 进程都当成 Oh My Pi。
enum AgentProcessProbe {
    static let knownAgentNames = ["claude", "codex", "opencode", "omp", "agy"]
    static let contentTriggerNames = knownAgentNames + ["bun", "bunx"]

    static func isBunRuntime(_ comm: String) -> Bool {
        let name = (comm as NSString).lastPathComponent
        return name == "bun" || name == "bunx"
    }

    static func isOMP(comm: String, args: String) -> Bool {
        let name = (comm as NSString).lastPathComponent
        if name == "omp" { return true }
        guard isBunRuntime(name) else { return false }

        let tokens = args.split(whereSeparator: { $0 == " " || $0 == "\t" })
        var skipValue = false
        for raw in tokens.dropFirst() {
            let token = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if skipValue {
                skipValue = false
                continue
            }
            if token.hasPrefix("-") {
                if ["-r", "--preload", "--require", "--import", "-e", "--eval", "-p", "--print"].contains(token) {
                    skipValue = true
                }
                continue
            }
            if token.contains("@oh-my-pi/pi-coding-agent") { return true }
            // 只看 Bun 的入口脚本，避开 `bun run omp`、普通脚本参数里的 /omp。
            if token.contains("/") && (token as NSString).lastPathComponent == "omp" { return true }
            if name == "bunx" && token == "omp" { return true }
            return false
        }
        return false
    }

    static func isKnownAgent(comm: String, args: String) -> Bool {
        let name = (comm as NSString).lastPathComponent
        return knownAgentNames.contains(name) || isOMP(comm: comm, args: args)
    }

    static func all() -> [AgentProcessInfo] {
        list(["-ww", "-A", "-o", "pid=,tty=,ucomm=,args="])
    }

    static func onTTYs(_ ttys: Set<String>) -> [AgentProcessInfo] {
        guard !ttys.isEmpty else { return [] }
        let names = ttys.map(normalizeTTY).sorted().joined(separator: ",")
        return list(["-ww", "-t", names, "-o", "pid=,tty=,ucomm=,args="])
    }

    static func normalizeTTY(_ tty: String) -> String {
        tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty
    }

    static func parse(_ output: String) -> [AgentProcessInfo] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = pid_t(parts[0]) else { return nil }
            return AgentProcessInfo(pid: pid, tty: String(parts[1]), comm: String(parts[2]), args: String(parts[3]))
        }
    }

    private static func list(_ arguments: [String]) -> [AgentProcessInfo] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = arguments
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }
}
