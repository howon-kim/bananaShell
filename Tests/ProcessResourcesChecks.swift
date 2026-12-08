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

        // A child that spins counts toward the shell that started it.
        let spinner = Process()
        spinner.executableURL = URL(fileURLWithPath: "/bin/sh")
        spinner.arguments = ["-c", "while :; do :; done"]
        try spinner.run()
        defer { spinner.terminate() }
        let me = getpid(), id = UUID(), sampler = ProcessResourceSampler()
        precondition(ProcessResourceSampler.children()[me]?.contains(spinner.processIdentifier) == true)
        let first = sampler.sample([(id, me)])[id]
        precondition(first?.cpuPercent == 0 && (first?.processCount ?? 0) >= 2 && (first?.memoryBytes ?? 0) > 0)
        Thread.sleep(forTimeInterval: 0.5)
        let second = sampler.sample([(id, me)])[id]!
        precondition(second.cpuPercent > 50 && second.cpuPercent < 250, "spinner measured \(second.cpuPercent)%")
        print("Process resource checks passed: a busy child measured \(second.summary).")
    }
}
