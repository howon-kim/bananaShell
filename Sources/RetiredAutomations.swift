import Foundation

/// Versions up to 0.5.0 could schedule recorded terminal sessions with launchd.
/// Those jobs keep running after an update, with nothing left in the app to stop
/// them, so each launch unloads and deletes any that remain.
struct RetiredAutomations {
    static let prefix = "local.bananaShell.job."
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Runs launchctl; returns its exit status and output.
    var launchctl: ([String]) throws -> (status: Int32, output: String) = Self.run

    /// Returns the labels of the jobs it removed.
    @discardableResult
    func remove() -> [String] {
        let agents = home.appendingPathComponent("Library/LaunchAgents")
        let removed = jobLabels(in: agents).filter { label in
            let target = "gui/\(getuid())/" + label
            do {
                // Stopping a run halfway could break what it is doing, such as an
                // upgrade. Leave it whole; the next launch removes it.
                let state = try launchctl(["print", target])
                if state.status == 0 {
                    if state.output.contains("state = running") { return false }
                    let result = try launchctl(["bootout", target])
                    guard result.status == 0 || result.status == 3 else { // 3: already unloaded
                        NSLog("Automation cleanup: %@", result.output)
                        return false
                    }
                }
                try FileManager.default.removeItem(at: agents.appendingPathComponent(label + ".plist"))
                return true
            } catch {
                NSLog("Automation cleanup: %@", error.localizedDescription)
                return false
            }
        }
        // Recordings hold what was typed, and logs what was printed.
        for folder in ["Library/Application Support/bananaShell/Recordings", "Library/Logs/bananaShell"] {
            let folder = home.appendingPathComponent(folder)
            for file in names(in: folder) where removed.contains(where: { file.hasPrefix($0 + ".") }) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }
        return removed
    }

    private func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    /// Only files named exactly as the app named them.
    private func jobLabels(in agents: URL) -> [String] {
        names(in: agents).compactMap { name in
            guard name.hasPrefix(Self.prefix), name.hasSuffix(".plist") else { return nil }
            let label = String(name.dropLast(".plist".count))
            return UUID(uuidString: String(label.dropFirst(Self.prefix.count))) == nil ? nil : label
        }
    }

    private static func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = arguments
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus, String(decoding: output, as: UTF8.self))
    }
}
