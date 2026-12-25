import BananaUI
import Combine
import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers
import Darwin

struct KeyMark: View {
    let digest: [UInt8]
    init(key: PublicIdentity) { digest = key.digest }
    init(recordID: UUID) { digest = Array(SHA256.hash(data: Data(recordID.uuidString.utf8))) }
    var body: some View {
        let ink = Color(hue: Double(digest[15]) / 255, saturation: 0.46, brightness: 0.9)
        Canvas { context, size in
            let cell = min(size.width, size.height) / 7
            for row in 0..<5 {
                for col in 0..<5 where digest[row * 3 + min(col, 4-col)] & 1 == 1 {
                    let rect = CGRect(x: CGFloat(col + 1) * cell, y: CGFloat(row + 1) * cell, width: cell, height: cell)
                    context.fill(Path(roundedRect: rect, cornerRadius: cell * 0.14), with: .color(ink))
                }
            }
        }.background(ink.opacity(0.12), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile)).accessibilityHidden(true)
    }
}

// App-local access history: persist a timestamp, never key material.
struct KeyDates: View {
    let added: Date?
    @AppStorage private var accessed: Double

    init(added: Date?, historyID: String) {
        self.added = added
        _accessed = AppStorage(wrappedValue: 0, Self.storageKey(historyID))
    }
    static func storageKey(_ id: String) -> String { "keyAccess." + id }
    static func accessed(_ id: String) {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: storageKey(id))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Added: " + (added?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown"))
            Text("Last accessed: " + (accessed > 0 ? Date(timeIntervalSince1970: accessed).formatted(date: .abbreviated, time: .shortened) : "Not recorded"))
                .help("Last access in bananaShell")
        }.bananaTypography(.caption).foregroundStyle(.secondary)
    }
}

struct KeyDetailHeader: View {
    let mark: KeyMark
    let title: String
    let subtitle: String
    let added: Date?
    let historyID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            mark.frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).bananaTypography(.sectionTitle)
                Text(verbatim: subtitle).bananaTypography(.caption).foregroundStyle(.secondary)
                KeyDates(added: added, historyID: historyID).id(historyID).padding(.top, 3)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct KeyValueCard<Actions: View>: View {
    let value: String
    var secret = false
    /// How much of a secret shows; nil shows all of it.
    var lines: Int? = 3
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if secret, let lines {
                    Text(verbatim: value).lineLimit(lines, reservesSpace: true).truncationMode(.middle)
                } else {
                    Text(verbatim: value)
                }
            }
                .font(TabTypography.path(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled).privacySensitive(secret)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions()
        }.padding(16).settingsSurface()
    }
}

struct KeyDestinationLabel: View {
    let symbol: String
    let title: String
    let subtitle: String
    var path = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).bananaTypography(.body, size: 13)
                Text(verbatim: subtitle).font(path ? TabTypography.path(size: 11) : .bananaRole(.caption)).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.middle)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
        }.padding(16).contentShape(Rectangle())
    }
}

// Pins illustrate key-length ordering within one algorithm, not security strength across algorithms.
// https://nvlpubs.nist.gov/nistpubs/specialpublications/nist.sp.800-57pt1r5.pdf
private struct KeyLengthLock: View {
    let pins: Int
    let selected: Bool
    private var ink: Color { selected ? .accentColor : .secondary }

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 11)
                .stroke(ink.opacity(0.8), lineWidth: 3)
                .frame(width: 25, height: 28).padding(.bottom, 18)
            HStack(spacing: 3) {
                ForEach(0..<pins, id: \.self) { _ in
                    VStack(spacing: 3) {
                        Capsule().fill(ink.opacity(0.65)).frame(width: 2, height: 8)
                        Circle().fill(ink).frame(width: 4, height: 4)
                    }
                }
            }.frame(width: CGFloat(pins * 7 + 12), height: 27)
             .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
             .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ink.opacity(0.45), lineWidth: 1))
        }.frame(width: 82, height: 46).accessibilityHidden(true)
    }
}

private struct GenerateSSHKeySheet: View {
    private enum Field: Hashable { case filename, comment, passphrase, confirmation }
    @Environment(\.dismiss) private var dismiss
    let folder: URL
    let created: (URL) -> Void
    @State private var filename = "id_ed25519"
    @State private var suggestedFilename = "id_ed25519"
    @State private var algorithm: SSHKeyAlgorithm = .ed25519
    @State private var bitCount = 0
    @State private var comment = ""
    @State private var passphrase = ""
    @State private var confirmation = ""
    @State private var generating = false
    @State private var errorMessage = ""
    @FocusState private var focusedField: Field?

    private var displayFilename: String { filename.isEmpty ? algorithm.filename : filename }
    private var location: String { (folder.path as NSString).abbreviatingWithTildeInPath }

    var body: some View {
        EditorSheet(icon: "key.horizontal.fill", title: "Create SSH key",
                    subtitle: "Add a new key pair to this Mac.", message: errorMessage) {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    editorSection("01", "Key type") {
                        Picker("Key type", selection: Binding(get: { algorithm }, set: selectAlgorithm)) {
                            ForEach(SSHKeyAlgorithm.allCases) { type in Text(type.label).tag(type) }
                        }.pickerStyle(.segmented).labelsHidden()
                    }
                    editorSection("02", "Key length") { keyLengthSection }
                }.frame(width: 268)
                VStack(spacing: 12) {
                    editorSection("03", "Key files") { fileSection }
                    editorSection("04", "Passphrase", optional: true) { protectionSection }
                }
            }.disabled(generating)
        } actions: {
            if generating {
                ProgressView().controlSize(.small)
                Text("Creating \(algorithm.label) key…").bananaTypography(.secondary).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                .controlSize(.large).disabled(generating)
            Button("Create Key", action: generate).buttonStyle(.borderedProminent)
                .controlSize(.large).keyboardShortcut(.defaultAction)
                .disabled(generating || filename.isEmpty)
        }
        .interactiveDismissDisabled(generating)
         .onAppear {
             suggestedFilename = SSHKeyGenerator.suggestedName(in: folder, algorithm: algorithm)
             filename = suggestedFilename
             focusedField = .filename
         }
         .onDisappear { passphrase = ""; confirmation = "" }
    }

    private var keyLengthSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if algorithm == .ed25519 {
                VStack(spacing: 10) {
                    KeyLengthLock(pins: 4, selected: true).scaleEffect(1.25).frame(height: 64)
                    Text("256 bits").bananaTypography(.sectionTitle, size: 19).monospacedDigit()
                    Text("Fixed by Ed25519").bananaTypography(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).frame(height: 186)
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(algorithm.bitCounts.enumerated()), id: \.element) { index, bits in
                        Button { bitCount = bits } label: {
                            HStack(spacing: 8) {
                                KeyLengthLock(pins: 4 + index * 2, selected: bitCount == bits)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(String(bits)) bits").bananaTypography(.body).monospacedDigit()
                                    Text(bits == algorithm.defaultBitCount ? "Default" : (index == 0 ? "Smaller key" : (index == algorithm.bitCounts.count - 1 ? "Larger key" : "Mid-size key")))
                                        .bananaTypography(.caption, size: 11).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: bitCount == bits ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(bitCount == bits ? Color.accentColor : Color.secondary.opacity(0.5))
                            }.padding(.horizontal, 8).padding(.vertical, 6)
                             .background(bitCount == bits ? Color.accentColor.opacity(0.09) : Color(nsColor: .windowBackgroundColor).opacity(0.5),
                                         in: RoundedRectangle(cornerRadius: 8))
                             .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                                bitCount == bits ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.06), lineWidth: 1))
                             .contentShape(RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(HoverButtonStyle(cornerRadius: 8)).accessibilityLabel("\(algorithm.label) \(bits) bits")
                         .accessibilityAddTraits(bitCount == bits ? .isSelected : [])
                    }
                }
            }
            Text("Compare lengths within one key type. Bit counts use different scales across key types.")
                .bananaTypography(.caption, size: 11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fileSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                editorField("File name") {
                    TextField(algorithm.filename, text: $filename).font(TabTypography.path(size: 13))
                        .accessibilityLabel("File name").focused($focusedField, equals: .filename)
                }
                editorField("Comment", optional: true) {
                    TextField("e.g. Work Mac", text: $comment)
                        .accessibilityLabel("Comment (optional)").focused($focusedField, equals: .comment)
                }
            }
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: location).font(TabTypography.path(size: 12))
                        .lineLimit(1).truncationMode(.middle).help(folder.path)
                    Text(verbatim: displayFilename + "  ·  " + displayFilename + ".pub")
                        .font(TabTypography.path(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .help("Private key: \(displayFilename)\nPublic key: \(displayFilename).pub")
                }
                Spacer(minLength: 0)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
             .background(Color(nsColor: .windowBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: SurfaceRadius.tab))
        }
    }

    private var protectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            editorField("Passphrase") {
                SecureField("Enter passphrase", text: $passphrase)
                    .accessibilityLabel("Passphrase").focused($focusedField, equals: .passphrase)
            }
            editorField("Confirm passphrase") {
                SecureField("Re-enter passphrase", text: $confirmation)
                    .accessibilityLabel("Confirm passphrase").focused($focusedField, equals: .confirmation)
            }
            Text("Protects the private key file. Leave empty to save without a passphrase.")
                .bananaTypography(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func selectAlgorithm(_ next: SSHKeyAlgorithm) {
        let suggestion = SSHKeyGenerator.suggestedName(in: folder, algorithm: next)
        if filename == suggestedFilename { filename = suggestion }
        suggestedFilename = suggestion
        algorithm = next
        bitCount = next.defaultBitCount ?? 0
        errorMessage = ""
    }

    private func generate() {
        guard passphrase == confirmation else {
            errorMessage = "The passphrases do not match."
            focusedField = .confirmation
            return
        }
        let name = filename, note = comment, secret = passphrase
        let type = algorithm, bits = algorithm.bitCounts.isEmpty ? nil : bitCount
        errorMessage = ""; generating = true
        Task {
            do {
                let publicURL = try await Task.detached(priority: .userInitiated) {
                    try SSHKeyGenerator.generate(in: folder, filename: name, comment: note, passphrase: secret,
                                                 algorithm: type, bitCount: bits)
                }.value
                passphrase = ""; confirmation = ""
                created(publicURL)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                generating = false
            }
        }
    }
}

struct PublicKeyPanel: View {
    private enum Selection: Hashable { case ssh(URL), api(UUID) }
    private enum Editor: Identifiable {
        case ssh, api(APIKeyRecord?)
        var id: String {
            switch self { case .ssh: return "ssh"; case .api(let key): return "api:" + (key?.id.uuidString ?? "new") }
        }
    }
    let folder: URL
    let apiKeyStore: APIKeyStore
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh"),
         apiKeyStore: APIKeyStore = .app) {
        self.folder = folder
        self.apiKeyStore = apiKeyStore
    }
    @State private var keys: [PublicIdentity] = []
    @State private var apiKeys: [APIKeyRecord] = []
    @State private var apiLoading = false
    @State private var apiRevision = 0
    @State private var apiRefresh: Task<Void, Never>?
    @State private var apiNotice = ""
    @State private var removingAPIKey: APIKeyRecord?
    @State private var aliases = UserDefaults.standard.dictionary(forKey: "publicKeyAliases") as? [String: String] ?? [:]
    @State private var query = ""
    @State private var selection: Selection?
    @State private var showingDetail = false
    @State private var editing: URL?
    @FocusState private var aliasFocused: Bool
    @State private var alias = ""
    @State private var notice = ""
    @State private var copied: String?
    @State private var editor: Editor?
    private func name(_ key: PublicIdentity) -> String { aliases[key.fingerprint] ?? key.filename }
    private var matches: [PublicIdentity] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? keys : keys.filter { key in
            [name(key), key.filename, key.fingerprint, key.algorithm, "SSH"].contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }
    private var apiMatches: [APIKeyRecord] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? apiKeys : apiKeys.filter { key in
            [key.name, key.service, key.link?.absoluteString ?? "", key.kind, "API key",
             key.privateKey?.keyID ?? "", key.privateKey?.issuerID ?? ""].contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }
    private var currentSelection: Selection? {
        if let selection {
            switch selection {
            case .ssh(let id): if matches.contains(where: { $0.id == id }) { return selection }
            case .api(let id): if apiMatches.contains(where: { $0.id == id }) { return selection }
            }
        }
        if let key = matches.first { return .ssh(key.id) }
        if let key = apiMatches.first { return .api(key.id) }
        return nil
    }
    private var current: PublicIdentity? {
        guard case .ssh(let id) = currentSelection else { return nil }
        return matches.first { $0.id == id }
    }
    private var currentAPI: APIKeyRecord? {
        guard case .api(let id) = currentSelection else { return nil }
        return apiMatches.first { $0.id == id }
    }

    var body: some View {
        GeometryReader { geo in
            let narrow = geo.size.width < 690
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    PageTitle(title: "Keys", subtitle: "SSH public keys · API keys in Keychain")
                    Spacer()
                    ShellMenuButton {
                        [.actions([
                            .init(title: "Generate SSH Key…", symbol: "key") { editor = .ssh },
                            .init(title: "Import SSH Public Key…", symbol: "square.and.arrow.down") { importKey() }
                        ]), .actions([.init(title: "Add API Key or .p8 File…", symbol: "lock.doc") { editor = .api(nil) }])]
                    } label: { Label("Add Key", systemImage: "plus") }
                        .fixedSize()
                }
                if !notice.isEmpty { Text(notice).bananaTypography(.secondary).foregroundStyle(.orange) }
                if !apiNotice.isEmpty { Text(apiNotice).bananaTypography(.secondary).foregroundStyle(.orange) }
                if keys.isEmpty && apiKeys.isEmpty && apiLoading {
                    ProgressView("Loading keys…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if keys.isEmpty && apiKeys.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "key").font(.largeTitle).foregroundStyle(.secondary)
                        Text("No keys yet").bananaTypography(.headline)
                        Text("Choose Add Key to add an SSH or API key.").foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        if !narrow || !showingDetail {
                            VStack(alignment: .leading, spacing: 14) {
                                TextField("Search keys, services, or links", text: $query)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityLabel("Search keys")
                                ScrollView {
                                    VStack(spacing: 4) {
                                        if !matches.isEmpty {
                                            sidebarTitle("SSH Keys")
                                            ForEach(matches) { key in sidebarRow(key) }
                                        }
                                        if !apiMatches.isEmpty {
                                            sidebarTitle("API Keys")
                                            ForEach(apiMatches) { key in apiSidebarRow(key) }
                                        }
                                        if matches.isEmpty && apiMatches.isEmpty { Text("No matching keys").foregroundStyle(.secondary) }
                                    }
                                }
                            }.frame(maxWidth: narrow ? .infinity : 260)
                        }
                        if !narrow { Divider() }
                        if !narrow || showingDetail {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 16) {
                                    if narrow { Button("‹  All Keys") { showingDetail = false } }
                                    if let key = current { detail(key) }
                                    if let key = currentAPI {
                                        APIKeyDetail(record: key, store: apiKeyStore, delete: { removingAPIKey = key })
                                            .id("\(key.id):\(apiRevision)")
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                            }
                        }
                    }
                }
            }.padding(20)
        }.onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: .apiKeysChanged)) { _ in reloadAPIKeys() }
        .onDisappear { apiRefresh?.cancel() }
        .sheet(item: $editor) { item in
            switch item {
            case .ssh:
                GenerateSSHKeySheet(folder: folder) { url in
                    reload(); selection = .ssh(url); query = ""; showingDetail = true
                }
            case .api(let key):
                APIKeyEditor(record: key, store: apiKeyStore) { id in reloadAPIKeys(selecting: id) }
            }
        }
        .alert("Delete API key?", isPresented: Binding(get: { removingAPIKey != nil }, set: { if !$0 { removingAPIKey = nil } }), presenting: removingAPIKey) { key in
            Button("Delete", role: .destructive) { deleteAPIKey(key) }
            Button("Cancel", role: .cancel) {}
        } message: { key in Text("Remove \(key.name) from macOS Keychain? This cannot be undone.") }
    }

    private func sidebarTitle(_ title: String) -> some View {
        Text(title).settingsSectionTitle().frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
    }

    private func apiSidebarRow(_ key: APIKeyRecord) -> some View {
        LibraryRow(selected: currentAPI?.id == key.id, select: {
            editing = nil; selection = .api(key.id); showingDetail = true
        }) {
            HStack {
                KeyMark(recordID: key.id).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: key.name).lineLimit(1)
                    Text(key.service.isEmpty ? key.kind : key.service).bananaTypography(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        } action: {
            PanelActionButton(symbol: "pencil", title: "Edit " + key.name) { editor = .api(key) }
        }
        .shellContextMenu {
            [.actions([
                .init(title: "Edit API Key…", symbol: "pencil") { editor = .api(key) },
                .init(title: "Delete API Key…", symbol: "trash", destructive: true) { removingAPIKey = key }
            ])]
        }
    }

    @ViewBuilder private func sidebarRow(_ key: PublicIdentity) -> some View {
        let selected = current?.id == key.id
        if editing == key.id {
            HStack(spacing: 6) {
                TextField(key.filename, text: $alias)
                    .focused($aliasFocused)
                    .onAppear { aliasFocused = true }
                    .onSubmit { saveAlias(key) }
                    .onExitCommand { editing = nil }
                PanelActionButton(symbol: "checkmark", title: "Save alias") { saveAlias(key) }
                PanelActionButton(symbol: "xmark", title: "Cancel") { editing = nil }
            }.padding(8).frame(minHeight: 50).modifier(LibraryRowSurface(selected: selected))
        } else {
            LibraryRow(selected: selected, select: {
                editing = nil; selection = .ssh(key.id); showingDetail = true
            }) {
                HStack {
                    KeyMark(key: key).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: name(key)).lineLimit(1)
                        Text(key.algorithm).bananaTypography(.caption).foregroundStyle(.secondary)
                    }
                }
            } action: {
                PanelActionButton(symbol: "pencil", title: "Edit alias for " + name(key)) {
                    selection = .ssh(key.id)
                    alias = aliases[key.fingerprint] ?? ""
                    editing = key.id
                }
            }
        }
    }

    private func saveAlias(_ key: PublicIdentity) {
        let value = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        aliases[key.fingerprint] = value.isEmpty ? nil : value
        UserDefaults.standard.set(aliases, forKey: "publicKeyAliases")
        editing = nil
    }

    @ViewBuilder private func detail(_ key: PublicIdentity) -> some View {
        KeyDetailHeader(mark: KeyMark(key: key), title: name(key), subtitle: key.filename + " · " + key.algorithm,
                        added: key.addedAt, historyID: key.fingerprint)
            .task(id: key.id) { KeyDates.accessed(key.fingerprint) }
        Divider()
        copyField("Fingerprint", key.fingerprint, historyID: key.fingerprint)
        copyField("Public Key", key.publicLine, historyID: key.fingerprint)
        VStack(alignment: .leading, spacing: 10) {
            Text("File location").settingsSectionTitle()
            Button { NSWorkspace.shared.activateFileViewerSelecting([key.url]) } label: {
                KeyDestinationLabel(symbol: "folder", title: key.filename,
                                    subtitle: (key.url.path as NSString).abbreviatingWithTildeInPath, path: true)
            }.buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tile)).settingsSurface()
                .help("Show in Finder").accessibilityLabel("Show " + key.filename + " in Finder")
        }
    }

    private func copyField(_ label: String, _ value: String, historyID: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).settingsSectionTitle()
            KeyValueCard(value: value) {
                PanelActionButton(symbol: copied == value ? "checkmark" : "doc.on.doc",
                                  title: "Copy " + label, highlighted: copied == value) { copy(value); copied = value; KeyDates.accessed(historyID) }
            }
        }.task(id: copied) {
            guard copied == value else { return }
            do { try await Task.sleep(nanoseconds: 1_500_000_000); copied = nil } catch {}
        }
    }
    private func copy(_ value: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)
    }
    private func reload() {
        do {
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            keys = files.filter { $0.pathExtension.lowercased() == "pub" }.compactMap { try? PublicIdentity($0) }.sorted { $0.filename < $1.filename }
            notice = ""
        } catch {
            keys = []
            notice = [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains((error as NSError).code) ? "" : error.localizedDescription
        }
        reloadAPIKeys()
    }

    private func reloadAPIKeys(selecting id: UUID? = nil) {
        apiRefresh?.cancel()
        apiLoading = true
        let store = apiKeyStore
        apiRefresh = Task {
            defer { if !Task.isCancelled { apiLoading = false } }
            do {
                let records = try await Task.detached(priority: .userInitiated) { try store.list() }.value
                guard !Task.isCancelled else { return }
                apiKeys = records
                apiRevision += 1
                apiNotice = ""
                if let id { selection = .api(id); query = ""; showingDetail = true }
            } catch { if !Task.isCancelled { apiNotice = error.localizedDescription } }
        }
    }

    private func deleteAPIKey(_ key: APIKeyRecord) {
        let store = apiKeyStore
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try store.delete(id: key.id) }.value
                UserDefaults.standard.removeObject(forKey: KeyDates.storageKey(key.id.uuidString))
                reloadAPIKeys()
            } catch { apiNotice = error.localizedDescription }
        }
    }
    private func importKey() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [UTType(filenameExtension: "pub") ?? .data]
        picker.canChooseDirectories = false
        guard picker.runModal() == .OK, let source = picker.url else { return }
        do {
            let key = try PublicIdentity(source)
            if let existing = keys.first(where: { $0.fingerprint == key.fingerprint }) {
                selection = .ssh(existing.id)
            } else {
                let dest = folder.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try Data((key.publicLine + "\n").utf8).write(to: dest, options: .withoutOverwriting)
                reload(); selection = .ssh(dest)
            }
            query = ""; showingDetail = true
        } catch { notice = error.localizedDescription }
    }
}
