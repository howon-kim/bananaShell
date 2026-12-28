// swiftc -parse-as-library Sources/GitBranches.swift Tests/GitBranchesChecks.swift -o /tmp/banana-branch-checks
import Foundation

@main
enum GitBranchesChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("banana-branches-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let script = """
        set -e
        export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
        export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
        commit() { echo "$1" > file; git add file; GIT_COMMITTER_DATE="$2" git commit -qm "$1"; }
        git init -q -b main origin; cd origin; commit one 2020-01-01T00:00:00Z
        git switch -qc feat/remote; commit two 2021-01-01T00:00:00Z; git switch -q main
        cd ..; git clone -q origin 'my 한글 repo'; cd 'my 한글 repo'
        git switch -qc older; git switch -qc newer; commit three 2022-01-01T00:00:00Z; git switch -q main
        git branch elsewhere older; git worktree add -q ../tree elsewhere; mkdir sub
        """
        let setup = Process()
        setup.executableURL = URL(fileURLWithPath: "/bin/bash")
        setup.arguments = ["-c", script]
        setup.currentDirectoryURL = root
        try setup.run()
        setup.waitUntilExit()
        precondition(setup.terminationStatus == 0)
        let repo = root.appendingPathComponent("my 한글 repo"), file = repo.appendingPathComponent("file")
        // From a folder inside the repository, as a terminal may be.
        let folder = repo.appendingPathComponent("sub").path

        let branches = try GitBranches.list(in: folder)
        func branch(_ name: String) throws -> GitBranches.Branch { try GitBranches.list(in: folder).first { $0.name == name }! }
        func check(_ passed: Bool, line: UInt = #line) { precondition(passed, line: line) }
        // Newest first, the remote's own last, without origin/HEAD or origin/main.
        precondition(branches.first?.name == "newer" && branches.last?.name == "origin/feat/remote" && branches.last?.isRemote == true)
        precondition(Set(branches.map(\.name)) == ["newer", "main", "older", "elsewhere", "origin/feat/remote"])
        precondition(branches.filter(\.isCurrent).map(\.name) == ["main"] && branches.filter(\.isElsewhere).map(\.name) == ["elsewhere"])
        precondition(branches.allSatisfy { !$0.age.isEmpty })

        try GitBranches.change(to: branch("newer"), in: folder)
        try check(branch("newer").isCurrent)

        // Changes that would be lost stop the switch and stay as they are.
        try "unsaved".write(to: file, atomically: true, encoding: .utf8)
        do {
            try GitBranches.change(to: branch("main"), in: folder)
            preconditionFailure("switched over uncommitted changes")
        } catch { precondition(error.localizedDescription.contains("file"), error.localizedDescription) }
        try check(branch("newer").isCurrent && String(contentsOf: file, encoding: .utf8) == "unsaved")
        try "three\n".write(to: file, atomically: true, encoding: .utf8)

        // A remote's branch becomes a local one, and is then listed once.
        try GitBranches.change(to: branch("origin/feat/remote"), in: folder)
        try check(branch("feat/remote").isCurrent && !GitBranches.list(in: folder).contains(where: \.isRemote))

        do { _ = try GitBranches.list(in: root.path); preconditionFailure("listed a folder without a repository") } catch {}
        print("Branch checks passed: order, remotes, worktrees, switching and uncommitted changes.")
    }
}
