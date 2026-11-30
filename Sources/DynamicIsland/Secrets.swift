import Foundation
import Security

/// The few secrets the app has to keep (EcoFlow API keys), never in `UserDefaults` and never in
/// the repository.
///
/// They live in `~/Library/Application Support/DynamicIsland/secrets.json` (dir 0700, file 0600).
/// Not in the login keychain: the app is self-signed without a Team ID, so macOS ties keychain
/// access to the build's cdhash, and every update asked for the keychain password again.
/// Secrets left in the keychain by older builds are moved to the file on first read.
enum Secrets {
    /// Keychain service of older builds; read once for migration, then deleted.
    private static let legacyService = "app.dynamicisland.secrets"
    private static let legacyVault = "secrets"
    private static let legacyAccounts = [
        AppSettings.ecoFlowAccessKeyAccount,
        AppSettings.ecoFlowSecretKeyAccount,
    ]

    private static let lock = NSLock()
    private static var cache: [String: String]?

    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DynamicIsland", isDirectory: true)
    }

    private static var file: URL { directory.appendingPathComponent("secrets.json") }

    static func string(_ account: String) -> String? {
        guard let value = secrets()[account], !value.isEmpty else { return nil }
        return value
    }

    static func has(_ account: String) -> Bool { string(account) != nil }

    /// An empty value removes the secret.
    static func set(_ value: String, account: String) {
        lock.lock()
        defer { lock.unlock() }

        var secrets = load()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            secrets.removeValue(forKey: account)
        } else {
            secrets[account] = trimmed
        }
        store(secrets)
    }

    // MARK: - Storage

    private static func secrets() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return load()
    }

    /// Caller holds `lock`.
    private static func load() -> [String: String] {
        if let cache { return cache }

        if FileManager.default.fileExists(atPath: file.path) {
            let secrets = (try? Data(contentsOf: file))
                .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            cache = secrets
            return secrets
        }

        // No file yet: one last keychain read (and prompt) for secrets of older builds.
        let secrets = legacyKeychainSecrets()
        store(secrets)
        if !secrets.isEmpty {
            for account in [legacyVault] + legacyAccounts {
                SecItemDelete(legacyQuery(account) as CFDictionary)
            }
        }
        return secrets
    }

    /// Caller holds `lock`. Writes an empty object too, so the keychain is never asked again.
    private static func store(_ secrets: [String: String]) {
        cache = secrets

        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        guard let blob = try? JSONEncoder().encode(secrets) else { return }
        let tmp = directory.appendingPathComponent(".secrets.json.tmp")
        fm.createFile(atPath: tmp.path, contents: blob, attributes: [.posixPermissions: 0o600])
        if fm.fileExists(atPath: file.path) {
            _ = try? fm.replaceItemAt(file, withItemAt: tmp)
        } else {
            try? fm.moveItem(at: tmp, to: file)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: - Legacy keychain

    private static func legacyKeychainSecrets() -> [String: String] {
        var secrets = legacyData(legacyVault)
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        for account in legacyAccounts where secrets[account] == nil {
            guard let raw = legacyData(account),
                  let text = String(data: raw, encoding: .utf8)?
                      .trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else { continue }
            secrets[account] = text
        }
        return secrets
    }

    private static func legacyData(_ account: String) -> Data? {
        var query = legacyQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func legacyQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account,
        ]
    }
}
