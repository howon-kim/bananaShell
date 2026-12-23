import Foundation

/// The `banana` command: a program in a terminal asks the running app, over a socket only this
/// user can open. The app decides what to show and what to allow; key values are never printed.
enum BananaCommand {
    static let argument = "--banana-command"

    enum Request: Codable, Equatable, Sendable {
        case listKeys
        /// `file` is absolute. `variable` names the line to take from an environment file.
        case addKey(name: String, service: String, link: String, file: String?, variable: String?)
        /// `command` starts with the program's full path.
        case useKey(name: String, variable: String, command: [String])
    }

    struct Envelope: Codable, Sendable {
        let request: Request
        let directory: String
        /// The terminal the command was typed in, as far as its environment tells.
        let terminal: UUID?
    }

    struct Key: Codable, Equatable, Sendable {
        let name: String
        let service: String
        let kind: String
    }

    enum Reply: Codable, Equatable, Sendable {
        case keys([Key])
        case done(String)
        case secret(String)
        case failed(String)
    }

    struct Failure: LocalizedError, Equatable {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static let help = """
    Usage:
      banana keys list
          Show the names of saved API keys. Values are never shown.
      banana keys add [--name NAME] [--service SERVICE] [--link URL] [--from FILE [--var VARIABLE]]
          Open a window to save an API key. Enter the value there, or take it from
          a variable in an environment file or from a .p8 file.
      banana keys run NAME --env VARIABLE -- COMMAND [ARGUMENTS...]
          Run a command with a saved key in its environment, after you allow it.
    """

    // MARK: Arguments

    /// Nil asks for the help text.
    static func parse(_ arguments: [String], directory: String) throws -> Request? {
        guard let area = arguments.first, !["help", "--help", "-h"].contains(area) else { return nil }
        guard area == "keys" else { throw Failure("Unknown command “\(area)”. Run “banana help”.") }
        guard arguments.count > 1, !["help", "--help", "-h"].contains(arguments[1]) else { return nil }
        var rest = Array(arguments.dropFirst(2))
        switch arguments[1] {
        case "list":
            guard rest.isEmpty else { throw Failure("“keys list” takes no options.") }
            return .listKeys
        case "add":
            let options = try self.options(&rest, allowed: ["--name", "--service", "--link", "--from", "--var"])
            guard rest.isEmpty else {
                throw Failure("Unexpected “\(rest[0].hasPrefix("-") ? rest[0] : "…")”. Leave the key out of the command: bananaShell asks for it in a window.")
            }
            guard options["--var"] == nil || options["--from"] != nil else { throw Failure("--var needs --from FILE.") }
            return .addKey(name: options["--name"] ?? "", service: options["--service"] ?? "", link: options["--link"] ?? "",
                           file: options["--from"].map { absolute($0, in: directory) }, variable: options["--var"])
        case "run":
            guard let split = rest.firstIndex(of: "--"), split + 1 < rest.count else {
                throw Failure("Put the command after “--”: banana keys run NAME --env VARIABLE -- COMMAND")
            }
            let command = Array(rest[(split + 1)...])
            rest = Array(rest[..<split])
            let options = try self.options(&rest, allowed: ["--env"])
            guard rest.count == 1 else { throw Failure("Name one saved key. Run “banana keys list” to see them.") }
            guard let variable = options["--env"] else { throw Failure("Add --env VARIABLE, the variable the command reads the key from.") }
            guard variable.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
                throw Failure("“\(variable)” is not a valid variable name.")
            }
            return .useKey(name: rest[0], variable: variable, command: command)
        default:
            throw Failure("Unknown command “keys \(arguments[1])”. Run “banana help”.")
        }
    }

    /// Takes `--name value` and `--name=value` out of `arguments`, leaving the rest.
    private static func options(_ arguments: inout [String], allowed: Set<String>) throws -> [String: String] {
        var values: [String: String] = [:], rest: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard allowed.contains(parts[0]) else { rest.append(argument); continue }
            if parts.count == 2 { values[parts[0]] = parts[1]; continue }
            guard index < arguments.count else { throw Failure("\(argument) needs a value.") }
            values[argument] = arguments[index]
            index += 1
        }
        arguments = rest
        return values
    }

    private static func absolute(_ path: String, in directory: String) -> String {
        let path = (path as NSString).expandingTildeInPath
        return ((path.hasPrefix("/") ? path : directory + "/" + path) as NSString).standardizingPath
    }

    static func executable(_ name: String, directory: String, path: String) -> String? {
        let candidates = name.contains("/") ? [absolute(name, in: directory)]
            : path.split(separator: ":").map { absolute(String($0) + "/" + name, in: directory) }
        return candidates.first {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    /// The command as it could be typed in a shell. Characters that could disguise it are spelled out.
    static func display(_ command: [String]) -> String {
        command.map { argument in
            let hidden = argument.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.properties.isDefaultIgnorableCodePoint }
            if hidden {
                return "$'" + argument.unicodeScalars.map { scalar -> String in
                    switch scalar {
                    case "\n": return "\\n"
                    case "\t": return "\\t"
                    case "'", "\\": return "\\" + String(scalar)
                    default:
                        let hide = CharacterSet.controlCharacters.contains(scalar) || scalar.properties.isDefaultIgnorableCodePoint
                        return hide ? "\\U" + String(format: "%08x", scalar.value) : String(scalar)
                    }
                }.joined() + "'"
            }
            let plain = argument.range(of: "^[A-Za-z0-9_@%+=:,./~-]+$", options: .regularExpression) != nil
            return plain ? argument : "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")
    }

    // MARK: Environment files

    /// The variables of a `.env` file. A later line replaces an earlier one, as in a shell.
    static func variables(in text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            var line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let name = line[..<equals].trimmingCharacters(in: .whitespaces)
            guard name.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else { continue }
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let quote = value.first, quote == "\"" || quote == "'",
               let end = value.dropFirst().firstIndex(of: quote) {
                let inner = String(value[value.index(after: value.startIndex)..<end])
                values[name] = quote == "\"" ? inner.replacingOccurrences(of: "\\n", with: "\n") : inner
            } else {
                let comment = value.range(of: "\\s#", options: .regularExpression)?.lowerBound ?? value.endIndex
                values[name] = value[..<comment].trimmingCharacters(in: .whitespaces)
            }
        }
        return values
    }

    // MARK: Client

    /// Handles `bananaShell --banana-command SOCKET …` without starting the app.
    static func runIfRequested() {
        let arguments = CommandLine.arguments
        guard arguments.count > 2, arguments[1] == argument else { return }
        let environment = ProcessInfo.processInfo.environment
        let directory = FileManager.default.currentDirectoryPath
        do {
            guard var request = try parse(Array(arguments.dropFirst(3)), directory: directory) else { print(help); exit(0) }
            if case .useKey(let name, let variable, var command) = request {
                guard let program = executable(command[0], directory: directory, path: environment["PATH"] ?? "") else {
                    throw Failure("“\(command[0])” was not found, so nothing was run.")
                }
                command[0] = program
                request = .useKey(name: name, variable: variable, command: command)
            }
            let terminal = environment["BANANA_LIMITS_BASE"]?.components(separatedBy: "/limits-").last.flatMap(UUID.init(uuidString:))
            switch try send(Envelope(request: request, directory: directory, terminal: terminal), to: arguments[2]) {
            case .keys(let keys):
                if keys.isEmpty { print("No API keys are saved.") }
                for key in keys { print([key.name, key.service, key.kind].filter { !$0.isEmpty }.joined(separator: "\t")) }
            case .done(let message): print(message)
            case .failed(let message): throw Failure(message)
            case .secret(let value):
                guard case .useKey(_, let variable, let command) = request else { exit(70) }
                setenv(variable, value, 1)
                var pointers: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) }
                pointers.append(nil)
                execv(command[0], pointers)
                throw Failure("“\(command[0])” could not be run: \(String(cString: strerror(errno))).")
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data(("banana: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    static func send(_ envelope: Envelope, to path: String) throws -> Reply {
        let descriptor = try socket()
        defer { close(descriptor) }
        guard try withAddress(path, { connect(descriptor, $0, $1) }) == 0 else {
            throw Failure("bananaShell is not running. Open it and try again.")
        }
        var message = try JSONEncoder().encode(envelope)
        message.append(10)
        guard write(message, to: descriptor), let reply = readLine(from: descriptor) else {
            throw Failure("bananaShell closed before answering.")
        }
        return try JSONDecoder().decode(Reply.self, from: reply)
    }

    // MARK: Socket

    fileprivate static func socket() throws -> Int32 {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure(String(cString: strerror(errno))) }
        prepare(descriptor)
        return descriptor
    }

    /// Commands started later must not inherit the connection, and a closed peer must not end the app.
    fileprivate static func prepare(_ descriptor: Int32) {
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    fileprivate static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure("The path of the command socket is too long.") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    fileprivate static func write(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + sent, buffer.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    fileprivate static func readLine(from descriptor: Int32) -> Data? {
        var line = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while line.count < 1_048_576 {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            if let end = buffer[..<count].firstIndex(of: 10) { return line + buffer[..<end] }
            line.append(contentsOf: buffer[..<count])
        }
        return nil
    }
}

/// Answers `banana` commands. A request whose command goes away is cancelled.
final class BananaCommandServer: @unchecked Sendable {
    typealias Handler = @Sendable (BananaCommand.Envelope) async -> BananaCommand.Reply
    private let path: String
    private let accepts: @Sendable (pid_t) -> Bool
    private let handler: Handler
    private var source: DispatchSourceRead?
    private var inode: ino_t = 0

    /// `accepts` decides by the process on the other end of the connection.
    init(path: String, accepts: @escaping @Sendable (pid_t) -> Bool = BananaCommandServer.isThisApp, handler: @escaping Handler) {
        self.path = path; self.accepts = accepts; self.handler = handler
    }

    /// Only the app's own `banana` client may ask, since it alone keeps values out of the terminal.
    static let isThisApp: @Sendable (pid_t) -> Bool = { pid in
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0, let own = Bundle.main.executableURL else { return false }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath() == own.resolvingSymlinksInPath()
    }

    func start() throws {
        var status = stat()
        if lstat(path, &status) == 0 {
            guard status.st_mode & S_IFMT == S_IFSOCK else { throw BananaCommand.Failure("\(path) is not a socket.") }
            unlink(path)
        }
        let descriptor = try BananaCommand.socket()
        guard try BananaCommand.withAddress(path, { bind(descriptor, $0, $1) }) == 0,
              chmod(path, 0o600) == 0, listen(descriptor, 8) == 0, stat(path, &status) == 0 else {
            let message = String(cString: strerror(errno))
            close(descriptor)
            throw BananaCommand.Failure(message)
        }
        inode = status.st_ino
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            let connection = accept(descriptor, nil, nil)
            guard connection >= 0 else { return }
            BananaCommand.prepare(connection)
            DispatchQueue.global(qos: .userInitiated).async { self?.serve(connection) ?? { _ = close(connection) }() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
        // Another copy of the app may have taken over the path since.
        var status = stat()
        if stat(path, &status) == 0, status.st_ino == inode { unlink(path) }
    }

    private func serve(_ connection: Int32) {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        var patience = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        guard getsockopt(connection, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, accepts(pid),
              let line = BananaCommand.readLine(from: connection),
              let envelope = try? JSONDecoder().decode(BananaCommand.Envelope.self, from: line) else {
            close(connection)
            return
        }
        let handler = handler
        let task = Task { await handler(envelope) }
        // The client sends nothing more, so anything readable means it has gone.
        let ended = DispatchSource.makeReadSource(fileDescriptor: connection, queue: .global(qos: .userInitiated))
        ended.setEventHandler { ended.cancel(); task.cancel() }
        let closing = DispatchGroup()
        closing.enter()
        ended.setCancelHandler { closing.leave() }
        ended.resume()
        Task {
            let reply = await task.value
            if var message = try? JSONEncoder().encode(reply) {
                message.append(10)
                _ = BananaCommand.write(message, to: connection)
            }
            ended.cancel()
            closing.notify(queue: .global()) { close(connection) }
        }
    }
}
