import Foundation

/// The branches of the repository a terminal is in, and switching between them.
enum GitBranches {
    struct Branch: Equatable, Sendable {
        /// "feature", or "origin/feature" for one that only a remote has.
        let name: String
        let isRemote: Bool
        let isCurrent: Bool
        /// Checked out in another worktree, so Git does not switch to it here.
        let isElsewhere: Bool
        /// When its last commit was made, such as "3 days ago".
        let age: String
    }

    /// Latest commit first; the ones only a remote has come after the local ones.
    static func list(in directory: String) throws -> [Branch] {
        let format = ["%(refname)", "%(HEAD)", "%(worktreepath)", "%(symref)", "%(committerdate:relative)"].joined(separator: "%00")
        let output = try run(["for-each-ref", "--sort=-committerdate", "--format=" + format, "refs/heads", "refs/remotes"], in: directory)
        var local: [Branch] = [], remote: [Branch] = []
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
            // A symbolic one, such as origin/HEAD, names another branch of the list.
            guard fields.count == 5, fields[3].isEmpty else { continue }
            if fields[0].hasPrefix("refs/heads/") {
                let current = fields[1] == "*"
                local.append(Branch(name: String(fields[0].dropFirst(11)), isRemote: false, isCurrent: current,
                                    isElsewhere: !current && !fields[2].isEmpty, age: fields[4]))
            } else if fields[0].hasPrefix("refs/remotes/") {
                remote.append(Branch(name: String(fields[0].dropFirst(13)), isRemote: true, isCurrent: false, isElsewhere: false, age: fields[4]))
            }
        }
        let names = Set(local.map(\.name))
        return local + remote.filter { branch in
            guard let slash = branch.name.firstIndex(of: "/") else { return false }
            return !names.contains(String(branch.name[branch.name.index(after: slash)...]))
        }
    }

    /// Never forces: Git refuses when uncommitted changes would be lost, and the error says why.
    /// A remote's branch gets a local one that tracks it.
    static func change(to branch: Branch, in directory: String) throws {
        try run(["switch"] + (branch.isRemote ? ["--track", branch.name] : ["--no-guess", branch.name]), in: directory)
    }

    @discardableResult
    private static func run(_ arguments: [String], in directory: String) throws -> String {
        let task = Process(), output = Pipe(), errors = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = ["-C", directory] + arguments
        // Without Xcode's debugging libraries or a repository named by whoever launched the app.
        var environment = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.hasPrefix("DYLD_") && !key.hasPrefix("__XPC_DYLD_") && !key.hasPrefix("GIT_")
        }
        // The app's own path lacks Homebrew, where hooks find tools such as git-lfs.
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        environment["GIT_TERMINAL_PROMPT"] = "0"
        task.environment = environment
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = output
        task.standardError = errors
        try task.run()
        // Both at once, so neither pipe fills up while the other is read.
        var message = Data()
        let reading = DispatchGroup()
        DispatchQueue.global().async(group: reading) { message = errors.fileHandleForReading.readDataToEndOfFile() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        reading.wait()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let detail = String(decoding: message.suffix(1600), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "bananaShell.git", code: Int(task.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: detail.isEmpty ? "Git stopped with exit code \(task.terminationStatus)." : detail])
        }
        return String(decoding: data, as: UTF8.self)
    }
}
