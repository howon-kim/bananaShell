// swiftc -parse-as-library Sources/ProcessResources.swift Tests/ProcessResourcesChecks.swift -o /tmp/banana-resource-checks
import Foundation

@main
enum ProcessResourcesChecks {
    static func main() throws {
        // The tree walk follows every descendant once, even through a cycle.
        let tree = ProcessResourceSampler.tree(from: 1, children: [1: [2, 3], 2: [4], 4: [1], 9: [10]])
        precondition(Set(tree) == [1, 2, 3, 4] && tree.count == 4)

        precondition(ProcessResources(cpuPercent: 142.4, memoryBytes: 1_288_490_189, processCount: 3).summary == "CPU 142% · 1.2 GB")
        precondition(ProcessResources(cpuPercent: 0.2, memoryBytes: 52_428_800, processCount: 1).detail == "CPU 0% · 50 MB · 1 process")
        precondition(!ProcessResources(cpuPercent: 4.9, memoryBytes: 0, processCount: 1).isNotable)
        precondition(ProcessResources(cpuPercent: 80, memoryBytes: 0, processCount: 1).isHot)

        // A group's total adds up its terminals.
        let parts = [ProcessResources(cpuPercent: 60.4, memoryBytes: 1_073_741_824, processCount: 3),
                     ProcessResources(cpuPercent: 40.2, memoryBytes: 536_870_912, processCount: 1)]
        precondition(ProcessResources.total(parts)?.detail == "CPU 101% · 1.5 GB · 4 processes")
        precondition(ProcessResources.total(parts)?.compact == "101% · 1.5 GB" && ProcessResources.total([]) == nil)

        // A child that spins counts toward the shell that started it.
        let spinner = Process()
        spinner.executableURL = URL(fileURLWithPath: "/bin/sh")
        spinner.arguments = ["-c", "while :; do :; done"]
        try spinner.run()
        defer { spinner.terminate() }
        let me = getpid(), id = UUID(), sampler = ProcessResourceSampler()
        precondition(ProcessResourceSampler.children()[me]?.contains(spinner.processIdentifier) == true)
        // Measure the spinner's own CPU time over the same window: on a loaded machine it
        // may get far less than a full core, so compare with that rather than a fixed figure.
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let spinnerStart = ProcessResourceSampler.usage(spinner.processIdentifier)!.cpu
        let first = sampler.sample([(id, me)], now: start)[id]
        precondition(first?.cpuPercent == 0 && (first?.processCount ?? 0) >= 2 && (first?.memoryBytes ?? 0) > 0)
        Thread.sleep(forTimeInterval: 1)
        let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let spinnerUsed = Double(ProcessResourceSampler.usage(spinner.processIdentifier)!.cpu - spinnerStart) / Double(end - start) * 100
        let second = sampler.sample([(id, me)], now: end)[id]!
        // The tree holds the spinner plus this mostly idle check, and never counts a core twice.
        precondition(spinnerUsed > 0.5, "spinner got no CPU time")
        precondition(second.cpuPercent >= spinnerUsed * 0.9 && second.cpuPercent < spinnerUsed + 30 && second.cpuPercent < 250,
                     "tree measured \(second.cpuPercent)% while the spinner used \(spinnerUsed)%")
        // The list puts the spinner first, with the CPU use it has on its own.
        let listed = sampler.processes(from: me)
        precondition(listed.first?.pid == spinner.processIdentifier && listed.contains { $0.pid == me })
        precondition(abs((listed.first?.cpu ?? 0) - spinnerUsed) < 10)
        print("Process resource checks passed: a busy child measured \(second.summary).")
    }
}
