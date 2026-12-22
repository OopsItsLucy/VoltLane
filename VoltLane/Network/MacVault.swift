#if os(macOS)
import Foundation
import Security

// File-based macOS keychain. Authentication UI is opt-in and only available
// on an explicit recovery read. Do not change the user's keychain settings.
protocol MacSecureItems {
    func read(_ account: String, interactive: Bool) -> (OSStatus, Data?)
    func contains(_ account: String) -> OSStatus
    func write(_ data: Data, account: String, creating: Bool) -> OSStatus
    func remove(_ account: String) -> OSStatus
}

struct MacKeychainItems: MacSecureItems {
    let service: String
    private static let policyLock = NSLock()

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }

    // LAContext alone does not silence ACL prompts on the file-based
    // keychain. Keep this synchronous scope small and restore the old flag
    // even on denial. Never turn on UI if the caller already disabled it.
    private func access(interactive: Bool = false, _ perform: () -> OSStatus) -> OSStatus {
        Self.policyLock.lock()
        defer { Self.policyLock.unlock() }
        if interactive { return perform() }
        var allowed: DarwinBoolean = false
        let status = SecKeychainGetUserInteractionAllowed(&allowed)
        guard status == errSecSuccess else { return status }
        if !allowed.boolValue { return perform() }
        let quiet = SecKeychainSetUserInteractionAllowed(false)
        guard quiet == errSecSuccess else { return quiet }
        defer { SecKeychainSetUserInteractionAllowed(allowed.boolValue) }
        return perform()
    }

    func read(_ account: String, interactive: Bool) -> (OSStatus, Data?) {
        var q = query(account)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = access(interactive: interactive) { SecItemCopyMatching(q as CFDictionary, &item) }
        return (status, item as? Data)
    }
    func contains(_ account: String) -> OSStatus {
        var q = query(account)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnAttributes as String] = true
        var item: CFTypeRef?
        return access { SecItemCopyMatching(q as CFDictionary, &item) }
    }
    func write(_ data: Data, account: String, creating: Bool) -> OSStatus {
        let q = query(account)
        let fields: [String: Any] = [kSecValueData as String: data]
        if creating {
            var entry = q.merging(fields) { _, value in value }
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            entry[kSecAttrLabel as String] = "VoltLane · Zugänge"
            return access { SecItemAdd(entry as CFDictionary, nil) }
        }
        return access { SecItemUpdate(q as CFDictionary, fields as CFDictionary) }
    }
    func remove(_ account: String) -> OSStatus {
        access { SecItemDelete(query(account) as CFDictionary) }
    }
}

// One ACL for this app's device-local accounts. No password, session, paired
// device secret or signing key leaves Keychain for a settings file or LAN.
final class MacVault: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case ready, needsImport(Int), paused(Int), locked, unavailable
    }
    static let account = "voltlane.accounts.v2"
    static let legacy = ["store.tesla", "fleet-command.imported.v1", "fleet-command.v1", "last.Report", "prefs.trust.v1"]
    private struct Contents: Codable, Equatable {
        var version = 2
        var records: [String: Data] = [:]
        var pending: [String] = []
        var valid: Bool {
            version == 2 && Set(pending).count == pending.count && Set(pending).isDisjoint(with: records.keys)
                && Set(pending + Array(records.keys)).isSubset(of: MacVault.legacy)
        }
    }

    private let store: MacSecureItems
    private let lock = NSLock()
    // A non-secret marker prevents restoring obsolete credentials after an
    // external deletion of the consolidated item.
    private let defaults: UserDefaults?
    private static let migrated = "vl.mac.keychain.v2.created"
    private var opened = false
    init(store: MacSecureItems, defaults: UserDefaults? = nil) {
        self.store = store
        self.defaults = defaults
    }

    private func snapshot(interactive: Bool = false) -> (OSStatus, Contents?) {
        let (status, data) = store.read(Self.account, interactive: interactive)
        guard status == errSecSuccess else { return (status, nil) }
        guard let data, let contents = try? PropertyListDecoder().decode(Contents.self, from: data),
              contents.valid else { return (errSecDecode, nil) }
        return (errSecSuccess, contents)
    }
    private func save(_ value: Contents, creating: Bool) -> OSStatus {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard value.valid, let bytes = try? encoder.encode(value) else { return errSecParam }
        let status = store.write(bytes, account: Self.account, creating: creating)
        guard status == errSecSuccess else { return status }
        guard snapshot().1 == value else { return errSecVerifyFailed }
        if creating { defaults?.set(true, forKey: Self.migrated) }
        return errSecSuccess
    }
    // A user action to unlock a newer build cannot trigger a legacy import,
    // or vice versa. A cancelled import resumes at the first unread account.
    func open(allowing request: State? = nil) -> State {
        lock.lock()
        defer { lock.unlock() }
        opened = false
        let (status, current) = snapshot(interactive: request == .locked)
        var contents: Contents
        var creating = false
        switch status {
        case errSecSuccess:
            guard let current else { return .unavailable }
            if request == .locked, snapshot().1 != current { return .locked }
            contents = current
            defaults?.set(true, forKey: Self.migrated)
        case errSecItemNotFound:
            guard defaults?.bool(forKey: Self.migrated) != true else { return .unavailable }
            contents = Contents()
            creating = true
            for name in Self.legacy {
                switch store.contains(name) {
                case errSecSuccess: contents.pending.append(name)
                case errSecItemNotFound: break
                default: return .unavailable
                }
            }
        case errSecAuthFailed, errSecInteractionNotAllowed, errSecUserCanceled: return .locked
        default: return .unavailable
        }
        if !contents.pending.isEmpty {
            let count = contents.pending.count
            guard request == .needsImport(count) || request == .paused(count) else { return .needsImport(count) }
            while let name = contents.pending.first {
                let (code, data) = store.read(name, interactive: true)
                guard code == errSecSuccess, let data else { return .paused(contents.pending.count) }
                contents.records[name] = data
                contents.pending.removeFirst()
                // Save and verify each approved record. Leave the source
                // intact for rollback. Never replace a competing vault.
                guard save(contents, creating: creating) == errSecSuccess else { return .unavailable }
                creating = false
            }
        }
        opened = true
        return .ready
    }

    func read(_ name: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard opened, let value = snapshot().1, value.pending.isEmpty else { return nil }
        return value.records[name]
    }
    func put(_ data: Data, account name: String, insertOnly: Bool = false) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard opened, Self.legacy.contains(name) else { return errSecInteractionNotAllowed }
        let (status, existing) = snapshot()
        let creating = status == errSecItemNotFound && defaults?.bool(forKey: Self.migrated) != true
        guard creating || existing?.pending.isEmpty == true else { return status == errSecSuccess ? errSecNotAvailable : status }
        var value = existing ?? Contents()
        if insertOnly && value.records[name] != nil { return errSecDuplicateItem }
        if value.records[name] == data { return errSecSuccess }
        value.records[name] = data
        return save(value, creating: creating)
    }
    func remove(_ name: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard opened, Self.legacy.contains(name) else { return false }
        let (status, existing) = snapshot()
        if status == errSecItemNotFound && defaults?.bool(forKey: Self.migrated) != true { return true }
        guard var value = existing, value.pending.isEmpty else { return false }
        // Only an explicit sign-out or "remove key" can remove a legacy
        // copy. Retain the empty envelope as a tombstone after sign-out.
        if value.records.removeValue(forKey: name) != nil && save(value, creating: false) != errSecSuccess { return false }
        let deleted = store.remove(name)
        return deleted == errSecSuccess || deleted == errSecItemNotFound
    }
}
#endif
