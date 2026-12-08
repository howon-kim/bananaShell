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
        print("Foreground program checks passed: Grok agent paths resolve to the cursor icon.")
    }
}
