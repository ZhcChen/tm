import Foundation

/// 监听终端里关键进程（login / shell / agent）的退出，进程一结束就立即触发一次刷新，
/// 不必等下一轮轮询。用 kqueue（DispatchSource.makeProcessSource），无需额外权限。
@MainActor
final class ProcessWatcher {
    private var sources: [pid_t: DispatchSourceProcess] = [:]
    private var pending: DispatchWorkItem?
    private let onExit: () -> Void

    init(onExit: @escaping () -> Void) { self.onExit = onExit }

    /// 按当前的 tty 集合更新监听对象。ps 在后台线程执行。
    func update(ttys: Set<String>) {
        let short = Set(ttys.map { $0.replacingOccurrences(of: "/dev/", with: "") })
        Task.detached(priority: .utility) {
            let pids = Self.interestingPids(ttys: short)
            await MainActor.run { self.apply(pids) }
        }
    }

    private func apply(_ pids: Set<pid_t>) {
        for (pid, src) in sources where !pids.contains(pid) {
            src.cancel()
            sources[pid] = nil
        }
        for pid in pids where sources[pid] == nil {
            let src = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.sources[pid]?.cancel()
                    self?.sources[pid] = nil
                    self?.fire()
                }
            }
            sources[pid] = src
            src.resume()
        }
    }

    /// 合并短时间内的多次退出（关窗口时 login、shell、agent 会接连退出）。
    private func fire() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onExit() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    var watchedCount: Int { sources.count }

    nonisolated private static func interestingPids(ttys: Set<String>) -> Set<pid_t> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-A", "-o", "pid=,tty=,comm="]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var result = Set<pid_t>()
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, ttys.contains(String(parts[1])), let pid = pid_t(parts[0]) else { continue }
            let comm = (String(parts[2]) as NSString).lastPathComponent
            if comm == "login" || comm.hasPrefix("-") || comm.hasSuffix("sh")
                || TerminalProbe.agentNames.contains(comm) {
                result.insert(pid)
            }
        }
        return result
    }
}
