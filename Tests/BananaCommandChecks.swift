// Compile with Sources/BananaCommand.swift. Never touches the keychain.
import Foundation

@main
struct BananaCommandChecks {
    static func failure(_ arguments: String...) -> String? {
        do { _ = try BananaCommand.parse(arguments, directory: "/work"); return nil }
        catch { return error.localizedDescription }
    }

    static func check(_ condition: @autoclosure () throws -> Bool, line: UInt = #line) rethrows {
        let passed = try condition()
        precondition(passed, "Check on line \(line) failed")
    }

    /// Runs this check again as `banana keys run …`, the way a terminal does, and returns its output.
    static func runAsBanana(_ arguments: [String], socket: String) throws -> (Int32, String) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        process.arguments = [BananaCommand.argument, socket] + arguments
        process.environment = ["PATH": "/usr/bin:/bin", "BANANA_CHECK_KEEP": "kept"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }

    static func main() throws {
        BananaCommand.runIfRequested()
        func parse(_ arguments: String...) throws -> BananaCommand.Request? { try BananaCommand.parse(arguments, directory: "/work") }
        try check(parse() == nil && parse("help") == nil && parse("keys") == nil)
        try check(parse("keys", "list") == .listKeys)
        try check(parse("keys", "add") == .addKey(name: "", service: "", link: "", file: nil, variable: nil))
        try check(parse("keys", "add", "--name", "My key", "--service=OpenAI", "--from", "sub/../.env", "--var", "A")
            == .addKey(name: "My key", service: "OpenAI", link: "", file: "/work/.env", variable: "A"))
        try check(parse("keys", "run", "OpenAI", "--env", "KEY", "--", "npm", "run", "--env", "x")
            == .useKey(name: "OpenAI", variable: "KEY", command: ["npm", "run", "--env", "x"]))
        for bad in [failure("keys", "run", "OpenAI", "--env", "KEY"), failure("keys", "run", "--env", "KEY", "--", "ls"),
                    failure("keys", "run", "A", "--", "ls"), failure("keys", "run", "A", "--env", "B=C", "--", "ls"),
                    failure("keys", "add", "--var", "A"), failure("keys", "add", "--name"), failure("keys", "delete", "A"), failure("theme")] {
            precondition(bad != nil)
        }
        // A key typed into the command by mistake is not repeated in the error.
        precondition(failure("keys", "add", "secret-value")?.contains("secret-value") == false)

        let values = BananaCommand.variables(in: """
        # OLD=1
        PLAIN=abc # note
        export QUOTED="a b#c" # note
        SINGLE='x\\ny'
        LINES="a\\nb"
        URL=https://x.test/#top
        EMPTY=
        PLAIN = def
        not a line
        """)
        precondition(values == ["PLAIN": "def", "QUOTED": "a b#c", "SINGLE": "x\\ny", "LINES": "a\nb", "URL": "https://x.test/#top", "EMPTY": ""], "\(values)")

        precondition(BananaCommand.display(["/bin/echo", "a b", "it's", ""]) == "/bin/echo 'a b' 'it'\\''s' ''")
        let disguised = BananaCommand.display(["ok\n\u{1b}[2K\u{202e}x"])
        precondition(disguised == "$'ok\\n\\U0000001b[2K\\U0000202ex'", disguised)
        precondition(BananaCommand.executable("ls", directory: "/", path: "/nowhere:/bin") == "/bin/ls")
        precondition(BananaCommand.executable("bin", directory: "/", path: "/") == nil)

        // The socket: a reply, a refused process, and a command that goes away.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bc-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("s").path
        let own = getpid()
        let cancelled = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
        let server = BananaCommandServer(path: path, accepts: { $0 == own }) { envelope in
            if case .useKey = envelope.request { return .secret(String(repeating: "k", count: 20_000)) }
            if case .addKey = envelope.request {
                started.signal()
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 10_000_000) }
                cancelled.signal()
            }
            return .done(envelope.directory)
        }
        try server.start()
        func envelope(_ request: BananaCommand.Request) -> BananaCommand.Envelope { .init(request: request, directory: "/한글", terminal: nil) }
        try check(BananaCommand.send(envelope(.listKeys), to: path) == .done("/한글"))
        try check(BananaCommand.send(envelope(.useKey(name: "a", variable: "b", command: [])), to: path) == .secret(String(repeating: "k", count: 20_000)))
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        precondition(mode == 0o600, "Only the user may connect")

        let message = String(decoding: try JSONEncoder().encode(envelope(.addKey(name: "", service: "", link: "", file: nil, variable: nil))), as: UTF8.self)
        let script = "import socket,sys,time\ns=socket.socket(socket.AF_UNIX)\ns.connect(sys.argv[1])\ns.sendall((sys.argv[2]+'\\n').encode())\n"
        func python(_ code: String) throws -> Process {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = ["-c", script + code, path, message]
            try process.run()
            return process
        }
        // Another program gets no answer.
        let stranger = try python("sys.exit(0 if s.recv(1)==b'' else 1)")
        stranger.waitUntilExit()
        precondition(stranger.terminationStatus == 0 && started.wait(timeout: .now()) == .timedOut, "Another program must be refused")

        let open = BananaCommandServer(path: path, accepts: { _ in true }) { envelope in
            started.signal()
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 10_000_000) }
            cancelled.signal()
            return .done("")
        }
        try open.start()
        server.stop()
        precondition(FileManager.default.fileExists(atPath: path), "An older copy must leave a newer one's socket")
        let leaving = try python("time.sleep(60)")
        precondition(started.wait(timeout: .now() + 20) == .success)
        leaving.terminate()
        precondition(cancelled.wait(timeout: .now() + 5) == .success, "A closed command must cancel its request")
        open.stop()
        precondition(!FileManager.default.fileExists(atPath: path))
        do { _ = try BananaCommand.send(envelope(.listKeys), to: path); preconditionFailure() } catch {}
        // Running with a key: the value reaches only the command, as the chosen variable,
        // and the command replaces the banana process with its own exit status.
        let runFolder = FileManager.default.temporaryDirectory.appendingPathComponent("bcr-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: runFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: runFolder) }
        let runSocket = runFolder.appendingPathComponent("s").path
        let asked = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var askedFor: BananaCommand.Request?
        let runner = BananaCommandServer(path: runSocket, accepts: { _ in true }) { envelope in
            askedFor = envelope.request
            asked.signal()
            if case .useKey(let name, _, _) = envelope.request, name == "Missing" { return .failed("No saved key.") }
            return .secret("value with 'quotes' and spaces")
        }
        try runner.start()
        let probe = "import os,sys; print(os.environ.get('MY_KEY', ''), os.environ.get('BANANA_CHECK_KEEP', ''), os.getpid()); sys.exit(7)"
        let (status, output) = try runAsBanana(["keys", "run", "OpenAI", "--env", "MY_KEY", "--", "/usr/bin/python3", "-c", probe], socket: runSocket)
        precondition(status == 7, "The command's exit status was lost: \(status) \(output)")
        let lines = output.split(separator: "\n")
        precondition(lines.count == 1 && lines[0].hasPrefix("value with 'quotes' and spaces kept "), "\(output)")
        precondition(asked.wait(timeout: .now()) == .success
                     && askedFor == .useKey(name: "OpenAI", variable: "MY_KEY", command: ["/usr/bin/python3", "-c", probe]), "\(String(describing: askedFor))")
        let (missing, refusal) = try runAsBanana(["keys", "run", "Missing", "--env", "MY_KEY", "--", "/bin/echo", "ran"], socket: runSocket)
        precondition(missing == 1 && refusal.contains("No saved key.") && !refusal.contains("ran"), "\(refusal)")
        let (unknown, notFound) = try runAsBanana(["keys", "run", "OpenAI", "--env", "MY_KEY", "--", "no-such-program-banana"], socket: runSocket)
        precondition(unknown == 1 && notFound.contains("was not found"), "\(notFound)")
        runner.stop()
        print("Banana command checks passed: arguments, environment files, display, socket access, cancellation and running with a key.")
    }
}
