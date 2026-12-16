import Foundation
import Security

/// Listing and searching use metadata only; the secret is retrieved on demand.
struct APIKeyRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let service: String
    let link: URL?
    /// Set when the secret is a .p8 private key instead of a single-line API key.
    var privateKey: PrivateKeyDetails?
    let createdAt: Date?
    let modifiedAt: Date?
}

/// The identifiers a provider issues along with a .p8 file. Both are optional and not secret.
struct PrivateKeyDetails: Equatable, Sendable {
    var keyID = ""
    var issuerID = ""
}

/// A .p8 file: an unencrypted PKCS #8 private key in PEM form.
enum PrivateKeyFile {
    private static let header = "-----BEGIN PRIVATE KEY-----"
    private static let footer = "-----END PRIVATE KEY-----"

    static func looksLikePEM(_ text: String) -> Bool { text.contains("-----BEGIN ") }

    /// The key in its standard layout, or nil when it is not a complete private key.
    /// Line breaks lost or changed by a paste are restored.
    static func normalized(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard text.hasPrefix(header), text.hasSuffix(footer), text.count > header.count + footer.count else { return nil }
        let body = String(text.dropFirst(header.count).dropLast(footer.count).filter { !$0.isWhitespace })
        guard let der = Data(base64Encoded: body), isPKCS8([UInt8](der)) else { return nil }
        return header + "\n" + der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed]) + "\n" + footer + "\n"
    }

    /// Providers put the ID in the name of the file, as in AuthKey_ABC123DEFG.p8.
    static func keyID(inFilename name: String) -> String? {
        guard let match = name.range(of: "_[A-Z0-9]{10}(?![A-Za-z0-9])", options: .regularExpression) else { return nil }
        return String(name[match].dropFirst())
    }

    static func filename(for record: APIKeyRecord) -> String {
        if let id = record.privateKey?.keyID, id.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil {
            return "AuthKey_" + id + ".p8"
        }
        var name = String(record.name.map { "/:\\".contains($0) ? "-" : $0 })
        while name.hasPrefix(".") { name.removeFirst() }
        if name.lowercased().hasSuffix(".p8") { name.removeLast(3) }
        return (name.isEmpty ? "AuthKey" : name) + ".p8"
    }

    /// Only the owner can read the file from the moment it has contents.
    static func write(_ pem: String, to url: URL) throws {
        let part = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString + ".p8")
        defer { try? FileManager.default.removeItem(at: part) }
        guard FileManager.default.createFile(atPath: part.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let file = try FileHandle(forWritingTo: part)
        defer { try? file.close() }
        try file.write(contentsOf: Data(pem.utf8))
        guard rename(part.path, url.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    /// PrivateKeyInfo: SEQUENCE { INTEGER version, SEQUENCE algorithm, OCTET STRING key, ... }
    private static func isPKCS8(_ bytes: [UInt8]) -> Bool {
        func element(_ tag: UInt8, at start: Int, before end: Int) -> Range<Int>? {
            guard start + 2 <= end, bytes[start] == tag else { return nil }
            var length = Int(bytes[start + 1]), content = start + 2
            if length >= 0x80 {
                let count = length - 0x80
                guard (1...3).contains(count), content + count <= end else { return nil }
                length = bytes[content..<content + count].reduce(0) { $0 << 8 | Int($1) }
                content += count
            }
            guard length > 0, content + length <= end else { return nil }
            return content..<content + length
        }
        guard let whole = element(0x30, at: 0, before: bytes.count), whole.upperBound == bytes.count,
              let version = element(0x02, at: whole.lowerBound, before: whole.upperBound),
              let algorithm = element(0x30, at: version.upperBound, before: whole.upperBound),
              element(0x06, at: algorithm.lowerBound, before: algorithm.upperBound) != nil,
              element(0x04, at: algorithm.upperBound, before: whole.upperBound) != nil else { return false }
        return true
    }
}

struct APIKeyStore: Sendable {
    let namespace: String
    init(namespace: String = "local.bananaShell.api-keys") { self.namespace = namespace }

    enum Failure: LocalizedError, Equatable {
        case invalidName, invalidService, invalidLink, invalidSecret, invalidPrivateKey, invalidKeyDetails, invalidRecord, keychain(OSStatus)
        var errorDescription: String? {
            switch self {
            case .invalidName: return "Enter a name of up to 100 characters without line breaks or control characters."
            case .invalidService: return "Keep the service name within 100 characters, without line breaks or control characters."
            case .invalidLink: return "Enter a full http:// or https:// address without spaces or embedded sign-in details (up to 2,048 bytes)."
            case .invalidSecret: return "Enter a single API key without spaces, line breaks, or control characters (up to 16 KiB)."
            case .invalidPrivateKey: return "This is not a complete .p8 private key. Use the whole file, from BEGIN PRIVATE KEY to END PRIVATE KEY, without a passphrase."
            case .invalidKeyDetails: return "Keep the key ID and issuer ID within 100 characters each, without line breaks or control characters."
            case .invalidRecord: return "The saved API key could not be read."
            case .keychain(let status):
                if status == errSecItemNotFound { return "This API key no longer exists. Refresh the list and try again." }
                if status == errSecUserCanceled { return "Keychain access was cancelled." }
                if status == errSecInteractionNotAllowed { return "Unlock your login keychain and try again." }
                return "Keychain: " + ((SecCopyErrorMessageString(status, nil) as String?) ?? "The operation failed (\(status)).")
            }
        }
    }

    // Use the Mac's local keychain, with its normal application access controls.
    // Do not opt these items into iCloud synchronization or broaden their ACL.
    // https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: namespace,
         kSecAttrSynchronizable as String: false]
    }

    private func query(for id: UUID) -> [String: Any] {
        var result = query
        result[kSecAttrAccount as String] = id.uuidString
        return result
    }

    func list() throws -> [APIKeyRecord] {
        var request = query
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        request[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let attributes = result as? [[String: Any]] else { throw Failure.invalidRecord }
        return try attributes.map { item in
            guard let account = item[kSecAttrAccount as String] as? String, let id = UUID(uuidString: account),
                  let name = item[kSecAttrLabel as String] as? String else { throw Failure.invalidRecord }
            // The file-based Mac keychain omits generic attributes whose data
            // is empty. An omitted optional service is still a valid record.
            let data = item[kSecAttrGeneric as String] as? Data ?? Data()
            guard let text = String(data: data, encoding: .utf8) else { throw Failure.invalidRecord }
            let (service, privateKey) = Self.decode(text)
            let link = try Self.linkURL(item[kSecAttrComment as String] as? String ?? "")
            return APIKeyRecord(id: id, name: name, service: service, link: link, privateKey: privateKey,
                                createdAt: item[kSecAttrCreationDate as String] as? Date,
                                modifiedAt: item[kSecAttrModificationDate as String] as? Date)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    @discardableResult
    func add(id: UUID = UUID(), name: String, service: String, link: String = "", secret: String,
             privateKey: PrivateKeyDetails? = nil) throws -> UUID {
        let value = try secretValue(secret)
        var item = query(for: id)
        item.merge(try metadata(name: name, service: service, link: link,
                                privateKey: value.isPrivateKey ? privateKey ?? .init() : nil)) { _, new in new }
        item[kSecValueData as String] = value.data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        return id
    }

    /// A nil replacement preserves the existing secret without reading it. Nil details
    /// preserve the saved ones; they are ignored unless the secret is a private key.
    func update(id: UUID, name: String, service: String, link: String? = nil, secret: String? = nil,
                privateKey: PrivateKeyDetails? = nil) throws {
        let value = try secret.map(secretValue)
        let saved = try savedPrivateKey(for: id)
        let isPrivateKey = value?.isPrivateKey ?? (saved != nil)
        var values = try metadata(name: name, service: service, link: link,
                                  privateKey: isPrivateKey ? privateKey ?? saved ?? .init() : nil)
        if let value { values[kSecValueData as String] = value.data }
        let status = SecItemUpdate(query(for: id) as CFDictionary, values as CFDictionary)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    func secret(for id: UUID) throws -> String {
        var request = query(for: id)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = result as? Data, let secret = String(data: data, encoding: .utf8) else { throw Failure.invalidRecord }
        return secret
    }

    func delete(id: UUID) throws {
        let status = SecItemDelete(query(for: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }

    private func savedPrivateKey(for id: UUID) throws -> PrivateKeyDetails? {
        var request = query(for: id)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        let data = (result as? [String: Any])?[kSecAttrGeneric as String] as? Data ?? Data()
        return Self.decode(String(decoding: data, as: UTF8.self)).privateKey
    }

    // A service name never contains a line break, so private key details follow it
    // on their own lines and records without them keep their original format.
    private static func encode(service: String, privateKey: PrivateKeyDetails?) -> String {
        guard let privateKey else { return service }
        return [service, "p8", privateKey.keyID, privateKey.issuerID].joined(separator: "\n")
    }

    private static func decode(_ text: String) -> (service: String, privateKey: PrivateKeyDetails?) {
        let lines = text.components(separatedBy: "\n")
        guard lines.count == 4, lines[1] == "p8" else { return (text, nil) }
        return (lines[0], PrivateKeyDetails(keyID: lines[2], issuerID: lines[3]))
    }

    private func metadata(name: String, service: String, link: String?, privateKey: PrivateKeyDetails?) throws -> [String: Any] {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let service = service.trimmingCharacters(in: .whitespacesAndNewlines)
        let controls = CharacterSet.controlCharacters.union(.newlines)
        guard !name.isEmpty, name.count <= 100, name.rangeOfCharacter(from: controls) == nil else { throw Failure.invalidName }
        guard service.count <= 100, service.rangeOfCharacter(from: controls) == nil else { throw Failure.invalidService }
        var details = privateKey
        if let privateKey {
            details = PrivateKeyDetails(keyID: privateKey.keyID.trimmingCharacters(in: .whitespacesAndNewlines),
                                        issuerID: privateKey.issuerID.trimmingCharacters(in: .whitespacesAndNewlines))
            for value in [details?.keyID ?? "", details?.issuerID ?? ""] {
                guard value.count <= 100, value.rangeOfCharacter(from: controls) == nil else { throw Failure.invalidKeyDetails }
            }
        }
        var values: [String: Any] = [kSecAttrLabel as String: name,
                                     kSecAttrGeneric as String: Data(Self.encode(service: service, privateKey: details).utf8),
                                     kSecAttrDescription as String: "bananaShell API key"]
        if let link { values[kSecAttrComment as String] = try Self.linkURL(link)?.absoluteString ?? "" }
        return values
    }

    private static func linkURL(_ text: String) throws -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard text.utf8.count <= 2048,
              text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else { throw Failure.invalidLink }
        return url
    }

    private func secretValue(_ secret: String) throws -> (data: Data, isPrivateKey: Bool) {
        if PrivateKeyFile.looksLikePEM(secret) {
            guard secret.utf8.count <= 16 * 1024, let pem = PrivateKeyFile.normalized(secret) else { throw Failure.invalidPrivateKey }
            return (Data(pem.utf8), true)
        }
        let data = Data(secret.utf8)
        guard !data.isEmpty, data.count <= 16 * 1024,
              secret.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else { throw Failure.invalidSecret }
        return (data, false)
    }
}
