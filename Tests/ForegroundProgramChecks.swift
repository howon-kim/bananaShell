// swiftc -parse-as-library Sources/ForegroundProgram.swift Tests/ForegroundProgramChecks.swift -o /tmp/banana-foreground-checks
import Foundation

@main
enum ForegroundProgramChecks {
    static func main() throws {
        precondition(ForegroundProgram.pathIcon("/Users/x/.grok/downloads/agent-host-2.0.13-macos-aarch64") == "cursor")
        precondition(ForegroundProgram.pathIcon("/Users/x/.grok/bin/agent") == "cursor")
        precondition(ForegroundProgram.pathIcon("/Users/x/.grok/bin/grok") == "cursor")
        precondition(ForegroundProgram.pathIcon("/Users/x/.grok/bin/cursor-agent") == "cursor")
        precondition(ForegroundProgram.pathIcon("/usr/local/bin/agent") == nil)
        precondition(ForegroundProgram.pathIcon("/tmp/.grok-extra/agent") == nil)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("banana-cursor-\(UUID().uuidString)")
        let target = root.appendingPathComponent(".grok/downloads/agent-host-test")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: target)
        let link = root.appendingPathComponent("agent")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        precondition(ForegroundProgram.pathIcon(link.path) == "cursor")
        try FileManager.default.removeItem(at: root)

        // The standalone check has no app bundle, so the command list is empty here;
        // versioned Python names are recognized without it.
        precondition(ForegroundProgram.nameIcon("python3.13") == "python" && ForegroundProgram.nameIcon("python2") == "python")
        precondition(ForegroundProgram.nameIcon("python") == nil && ForegroundProgram.nameIcon("my-python3") == nil)

        // Only the launcher and its first two arguments are read, never the environment.
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30", "second argument", "third argument"]
        child.environment = ["PATH": "/usr/bin:/bin", "BANANA_CHECK_SECRET": "not-an-argument"]
        try child.run()
        defer { child.terminate() }
        let arguments = ForegroundProgram.arguments(child.processIdentifier)
        precondition(arguments.count == 3 && arguments[0].hasSuffix("sleep") && arguments[1] == "30" && arguments[2] == "second argument", "\(arguments)")
        precondition(!arguments.contains("third argument") && !arguments.contains { $0.contains("not-an-argument") })
        precondition(ForegroundProgram.arguments(pid_t(Int32.max - 1)).isEmpty, "A missing process has no arguments")
        print("Foreground program checks passed: Grok agent paths resolve to the cursor icon, versioned Python names resolve, and process arguments stop before the environment.")
    }
}
