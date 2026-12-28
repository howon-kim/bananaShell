import Darwin
import Foundation

/// CPU and memory used by everything a terminal runs: its shell and all of
/// the shell's descendants, so a build's compiler jobs count toward its tab.
struct ProcessResources: Sendable, Equatable {
    /// 100 means one full core.
    let cpuPercent: Double
    /// Physical footprint, the figure Activity Monitor shows as Memory.
    let memoryBytes: UInt64
    let processCount: Int

    /// CPU use worth showing on a terminal that is not running a foreground task.
    static let notableCPU = 5.0
    /// CPU use that earns a badge on the terminal's tab.
    static let hotCPU = 80.0

    var isNotable: Bool { cpuPercent >= Self.notableCPU }
    var isHot: Bool { cpuPercent >= Self.hotCPU }

    var cpuLabel: String { Self.cpuLabel(cpuPercent) }

    static func cpuLabel(_ percent: Double) -> String { String(Int(percent.rounded())) + "%" }

    var memoryLabel: String { Self.memoryLabel(memoryBytes) }

    static func memoryLabel(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb < 1024 { return String(Int(mb.rounded())) + " MB" }
        return String(format: "%.1f GB", mb / 1024)
    }

    var summary: String { "CPU " + cpuLabel + " · " + memoryLabel }

    var detail: String {
        summary + " · " + (processCount == 1 ? "1 process" : "\(processCount) processes")
    }

    /// Short enough to fit under a group's name.
    var compact: String { cpuLabel + " · " + memoryLabel }

    /// Several terminals together, such as a group's. Nil when none is measured.
    static func total(_ parts: [Self]) -> Self? {
        guard !parts.isEmpty else { return nil }
        return Self(cpuPercent: parts.reduce(0) { $0 + $1.cpuPercent },
                    memoryBytes: parts.reduce(0) { $0 + $1.memoryBytes },
                    processCount: parts.reduce(0) { $0 + $1.processCount })
    }

    // Compare what is shown, so the tabs only redraw when a label changes.
    static func == (a: Self, b: Self) -> Bool { a.detail == b.detail }
}

final class ProcessResourceSampler: @unchecked Sendable {
    static let shared = ProcessResourceSampler()

    private struct Reading { let root: pid_t; let cpu: UInt64; let time: UInt64 }
    private let lock = NSLock()
    private var previous: [UUID: Reading] = [:]
    /// Each process's own CPU time and use, as of the last sample.
    private var processes: [pid_t: (cpu: UInt64, time: UInt64, percent: Double)] = [:]

    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(max(info.numer, 1)), UInt64(max(info.denom, 1)))
    }()

    /// Measure each terminal's process tree. CPU use is the change since the
    /// previous call, so the first reading for a terminal reports 0%.
    func sample(_ roots: [(id: UUID, pid: pid_t)], now: UInt64 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) -> [UUID: ProcessResources] {
        guard !roots.isEmpty else { return [:] }
        let children = Self.children()
        lock.lock(); defer { lock.unlock() }
        var result: [UUID: ProcessResources] = [:]
        var next: [UUID: Reading] = [:]
        var measured: [pid_t: (cpu: UInt64, time: UInt64, percent: Double)] = [:]
        for (id, root) in roots where root > 0 {
            let tree = Self.tree(from: root, children: children)
            var cpu: UInt64 = 0, memory: UInt64 = 0, counted = 0
            for pid in tree {
                guard let usage = Self.usage(pid) else { continue }
                cpu &+= usage.cpu
                memory &+= usage.memory
                counted += 1
                var percent = 0.0
                if let last = processes[pid], now > last.time, usage.own >= last.cpu {
                    percent = Double(usage.own - last.cpu) / Double(now - last.time) * 100
                }
                measured[pid] = (usage.own, now, percent)
            }
            guard counted > 0 else { continue }
            result[id] = ProcessResources(cpuPercent: Self.percent(from: previous[id], root: root, cpu: cpu, now: now),
                                          memoryBytes: memory, processCount: counted)
            next[id] = Reading(root: root, cpu: cpu, time: now)
        }
        previous = next
        processes = measured
        return result
    }

    /// CPU nanoseconds per elapsed nanosecond. The total includes the time of
    /// children that already exited and were reaped, so it only shrinks when a
    /// process leaves the tree, such as a daemon reparented to launchd.
    private static func percent(from last: Reading?, root: pid_t, cpu: UInt64, now: UInt64) -> Double {
        guard let last, last.root == root, now > last.time, cpu >= last.cpu else { return 0 }
        return Double(cpu - last.cpu) / Double(now - last.time) * 100
    }

    /// The processes a terminal runs now, its shell included, busiest first and then by memory.
    /// `cpu` is nil for one that no sample has measured.
    func processes(from root: pid_t) -> [(pid: pid_t, name: String, cpu: Double?, memory: UInt64)] {
        lock.lock()
        let measured = processes
        lock.unlock()
        return Self.tree(from: root, children: Self.children()).compactMap { pid in
            guard let usage = Self.usage(pid) else { return nil }
            var buffer = [CChar](repeating: 0, count: 1024)
            let name = proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "Process \(pid)"
            return (pid, name, measured[pid]?.percent, usage.memory)
        }.sorted { a, b in
            // By the CPU use shown, so idle processes stay in order of memory.
            let (first, second) = ((a.cpu ?? 0).rounded(), (b.cpu ?? 0).rounded())
            if first != second { return first > second }
            return a.memory == b.memory ? a.pid < b.pid : a.memory > b.memory
        }
    }

    static func tree(from root: pid_t, children: [pid_t: [pid_t]]) -> [pid_t] {
        var stack = [root], seen = Set<pid_t>(), order: [pid_t] = []
        while let pid = stack.popLast() {
            guard seen.insert(pid).inserted else { continue }
            order.append(pid)
            stack += children[pid] ?? []
        }
        return order
    }

    /// Every visible process, grouped under its parent.
    static func children() -> [pid_t: [pid_t]] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 128)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        var map: [pid_t: [pid_t]] = [:]
        for pid in pids.prefix(max(0, min(Int(count), pids.count))) where pid > 0 {
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { continue }
            map[pid_t(bitPattern: info.pbsi_ppid), default: []].append(pid)
        }
        return map
    }

    /// Cumulative CPU nanoseconds, with its reaped children and on its `own`, and physical footprint.
    static func usage(_ pid: pid_t) -> (cpu: UInt64, own: UInt64, memory: UInt64)? {
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        guard status == 0 else { return nil }
        // On Apple silicon these times are in Mach ticks, not nanoseconds.
        func nanoseconds(_ ticks: UInt64) -> UInt64 {
            let time = ticks.multipliedReportingOverflow(by: timebase.numer)
            return time.overflow ? UInt64.max / 2 : time.partialValue / timebase.denom
        }
        let own = info.ri_user_time &+ info.ri_system_time
        return (nanoseconds(own &+ info.ri_child_user_time &+ info.ri_child_system_time), nanoseconds(own), info.ri_phys_footprint)
    }
}

/// Built-in readouts on terminal and group tabs and cards, turned on and off under Extensions.
enum TerminalReadouts {
    static let usageKey = "showAIUsage"
    static let resourcesKey = "showResourceUsage"
    static let groupResourcesKey = "showGroupResourceUsage"
    /// Plan limits that coding agents (Claude, Cursor, Grok) report, shown on the terminal's card.
    static var showsUsage: Bool { UserDefaults.standard.object(forKey: usageKey) as? Bool ?? true }
    /// CPU and memory of each terminal's processes, shown on tabs and cards.
    static var showsResources: Bool { UserDefaults.standard.object(forKey: resourcesKey) as? Bool ?? true }
    /// Each group's total CPU and memory, shown under its name.
    static var showsGroupResources: Bool { UserDefaults.standard.object(forKey: groupResourcesKey) as? Bool ?? true }
}
