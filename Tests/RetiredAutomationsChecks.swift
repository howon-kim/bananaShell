import Foundation

@main
struct RetiredAutomationsChecks {
    static func main() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("retired-" + UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let agents = home.appendingPathComponent("Library/LaunchAgents")
        let recordings = home.appendingPathComponent("Library/Application Support/bananaShell/Recordings")
        let logs = home.appendingPathComponent("Library/Logs/bananaShell")

        // A Mac that never had automations.
        precondition(RetiredAutomations(home: home, launchctl: { _ in preconditionFailure("Nothing to unload") }).remove().isEmpty)

        for folder in [agents, recordings, logs] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        let labels = (0..<4).map { _ in RetiredAutomations.prefix + UUID().uuidString }
        let (idle, unloaded, running, stuck) = (labels[0], labels[1], labels[2], labels[3])
        for label in labels {
            try Data().write(to: agents.appendingPathComponent(label + ".plist"))
            for suffix in [".exp", ".exp.policy"] { try Data().write(to: recordings.appendingPathComponent(label + suffix)) }
            try Data().write(to: logs.appendingPathComponent(label + ".log"))
        }
        let others = ["com.example.agent.plist", RetiredAutomations.prefix + "mine.plist", "local.bananaShell.other.plist"]
        for name in others { try Data().write(to: agents.appendingPathComponent(name)) }

        var unloadedLabels: [String] = []
        let cleanup = RetiredAutomations(home: home, launchctl: { arguments in
            let label = arguments[1].components(separatedBy: "/").last!
            precondition(arguments[1] == "gui/\(getuid())/" + label)
            if arguments[0] == "print" {
                return label == unloaded ? (113, "Could not find service") : (0, label == running ? "\tstate = running" : "\tstate = not running")
            }
            precondition(arguments[0] == "bootout")
            unloadedLabels.append(label)
            return label == stuck ? (5, "Input/output error") : (0, "")
        })
        precondition(Set(cleanup.remove()) == [idle, unloaded])
        precondition(Set(unloadedLabels) == [idle, stuck], "A running job must not be stopped")
        func files(_ folder: URL) -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []) }
        let kept = [running, stuck]
        precondition(files(agents) == Set(others + kept.map { $0 + ".plist" }))
        precondition(files(recordings) == Set(kept.flatMap { [$0 + ".exp", $0 + ".exp.policy"] }))
        precondition(files(logs) == Set(kept.map { $0 + ".log" }))
        print("Retired automation checks passed: idle and unloaded jobs go with their files; running, stuck and unrelated ones stay.")
    }
}
