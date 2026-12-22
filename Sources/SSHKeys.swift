import CryptoKit
import Darwin
import Foundation

struct PublicIdentity: Identifiable {
    let url: URL
    let algorithm: String
    let addedAt: Date?
    let publicLine: String
    let digest: [UInt8]
    var id: URL { url }
    var fingerprint: String { "SHA256:" + Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "") }
    var filename: String { url.lastPathComponent }

    init(_ url: URL) throws {
        let meta = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .addedToDirectoryDateKey, .creationDateKey])
        let invalid = NSError(domain: "bananaShell.keys", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a single OpenSSH public key (.pub)."])
        guard url.pathExtension.lowercased() == "pub", meta.isRegularFile == true, meta.isSymbolicLink != true,
              (meta.fileSize ?? Int.max) < 512 * 1024 else { throw invalid }
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        guard lines.count == 1 else { throw invalid }
        let parts = lines[0].split(maxSplits: 2, whereSeparator: \.isWhitespace)
        guard parts.count >= 2, ["ssh-", "ecdsa-", "sk-"].contains(where: { parts[0].hasPrefix($0) }),
              let blob = Data(base64Encoded: String(parts[1])), blob.count > 4 else { throw invalid }
        let size = blob.prefix(4).reduce(0) { $0 * 256 + Int($1) }
        guard size == parts[0].utf8.count, blob.count > size + 4,
              blob.dropFirst(4).prefix(size).elementsEqual(parts[0].utf8) else { throw invalid }
        addedAt = meta.addedToDirectoryDate ?? meta.creationDate
        self.url = url
        let type = String(parts[0])
        algorithm = (type.hasPrefix("ssh-") ? String(type.dropFirst(4)) : type).uppercased()
        publicLine = String(lines[0])
        digest = Array(SHA256.hash(data: blob))
    }
}

enum SSHKeyAlgorithm: String, CaseIterable, Identifiable {
    case ed25519, rsa, ecdsa
    var id: Self { self }
    var label: String { self == .ed25519 ? "Ed25519" : rawValue.uppercased() }
    var filename: String { "id_" + rawValue }
    var bitCounts: [Int] {
        switch self {
        case .ed25519: return []
        case .rsa: return [2048, 3072, 4096]
        case .ecdsa: return [256, 384, 521]
        }
    }
    var defaultBitCount: Int? {
        switch self {
        case .ed25519: return nil
        case .rsa: return 4096
        case .ecdsa: return 256
        }
    }
}

enum SSHKeyGenerator {
    enum Failure: LocalizedError {
        case invalidName, invalidComment, invalidPassphrase, invalidKeySize, alreadyExists, generationFailed
        var errorDescription: String? {
            switch self {
            case .invalidName: return "Use a file name starting with a letter or number, followed by letters, numbers, dots, hyphens, or underscores (up to 128 characters). Leave off .pub."
            case .invalidComment: return "Keep the comment on one line, without control characters (up to 255 bytes)."
            case .invalidPassphrase: return "The passphrase must not contain control characters and must be shorter than 1,024 bytes."
            case .invalidKeySize: return "Choose a supported key size for the selected key type."
            case .alreadyExists: return "A key file with this name already exists. Choose a different file name."
            case .generationFailed: return "ssh-keygen could not create the key. Please try again."
            }
        }
    }

    static func suggestedName(in folder: URL, algorithm: SSHKeyAlgorithm = .ed25519) -> String {
        var name = algorithm.filename, suffix = 1
        while exists(folder.appendingPathComponent(name)) || exists(folder.appendingPathComponent(name + ".pub")) {
            suffix += 1
            name = "\(algorithm.filename)_\(suffix)"
        }
        return name
    }

    static func generate(in folder: URL, filename: String, comment: String, passphrase: String,
                         algorithm: SSHKeyAlgorithm = .ed25519, bitCount: Int? = nil) throws -> URL {
        let selectedBits = bitCount ?? algorithm.defaultBitCount
        if let selectedBits {
            guard algorithm.bitCounts.contains(selectedBits) else { throw Failure.invalidKeySize }
        }
        let firstCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let allowed = firstCharacters.union(CharacterSet(charactersIn: "._-"))
        guard filename.utf8.count <= 128, let first = filename.unicodeScalars.first, firstCharacters.contains(first),
              filename.unicodeScalars.allSatisfy(allowed.contains), !filename.lowercased().hasSuffix(".pub") else { throw Failure.invalidName }
        let lineBreaksAndControls = CharacterSet.controlCharacters.union(.newlines)
        guard comment.utf8.count <= 255, comment.rangeOfCharacter(from: lineBreaksAndControls) == nil else { throw Failure.invalidComment }
        guard passphrase.utf8.count < 1024, passphrase.rangeOfCharacter(from: lineBreaksAndControls) == nil else { throw Failure.invalidPassphrase }
        let privateURL = folder.appendingPathComponent(filename), publicURL = folder.appendingPathComponent(filename + ".pub")
        guard !exists(privateURL), !exists(publicURL) else { throw Failure.alreadyExists }

        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Generate privately on the same volume, then publish without replacing existing files.
        let staging = folder.appendingPathComponent(".bananaShell-key-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let stagedPrivate = staging.appendingPathComponent("key"), stagedPublic = staging.appendingPathComponent("key.pub")
        let process = Process(), input = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        var arguments = ["-q", "-t", algorithm.rawValue, "-a", "64", "-C", comment, "-f", stagedPrivate.path]
        if let selectedBits { arguments += ["-b", String(selectedBits)] }
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        process.environment = environment
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        // Keep the passphrase out of process arguments, environment variables, and files.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: Data((passphrase + "\n" + passphrase + "\n").utf8))
            try input.fileHandleForWriting.close()
        } catch {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            throw error
        }
        _ = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw Failure.generationFailed }
        _ = try PublicIdentity(stagedPublic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedPrivate.path)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: stagedPublic.path)

        try publish(stagedPublic, at: publicURL)
        do { try publish(stagedPrivate, at: privateURL) }
        catch {
            // Roll back only the public file we just linked, never a replacement from another writer.
            var source = stat(), destination = stat()
            if lstat(stagedPublic.path, &source) == 0, lstat(publicURL.path, &destination) == 0,
               source.st_dev == destination.st_dev, source.st_ino == destination.st_ino { _ = unlink(publicURL.path) }
            throw error
        }
        return publicURL
    }

    private static func exists(_ url: URL) -> Bool {
        var attributes = stat()
        return lstat(url.path, &attributes) == 0
    }
    private static func publish(_ source: URL, at destination: URL) throws {
        guard link(source.path, destination.path) == 0 else {
            if errno == EEXIST { throw Failure.alreadyExists }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
