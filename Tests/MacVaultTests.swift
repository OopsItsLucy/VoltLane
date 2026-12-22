#if os(macOS)
import Foundation
import Security

// Deterministic isolated storage. No access to Keychain or real credentials.
private final class SimulatedItems: MacSecureItems {
    var values: [String: Data] = [:]
    var blocked = Set<String>()
    var approvals = [String]()
    var reject: String?
    var writeError = false
    var readError = false
    var missingPermission = false
    var writes = 0

    func contains(_ account: String) -> OSStatus {
        if readError { return errSecNotAvailable }
        return values[account] == nil ? errSecItemNotFound : errSecSuccess
    }
    func read(_ account: String, interactive: Bool) -> (OSStatus, Data?) {
        if interactive {
            approvals.append(account)
            if account == reject { return (errSecUserCanceled, nil) }
            blocked.remove(account)
        }
        if blocked.contains(account) { return (errSecInteractionNotAllowed, nil) }
        return (contains(account), values[account])
    }
    func write(_ data: Data, account: String, creating: Bool) -> OSStatus {
        guard !writeError else { return errSecNotAvailable }
        guard !creating || values[account] == nil else { return errSecDuplicateItem }
        guard creating || values[account] != nil else { return errSecItemNotFound }
        writes += 1
        values[account] = data
        return errSecSuccess
    }
    func remove(_ account: String) -> OSStatus {
        if missingPermission { return errSecAuthFailed }
        return values.removeValue(forKey: account) == nil ? errSecItemNotFound : errSecSuccess
    }
}

extension Check {
    static func macVault() {
        let suite = "test.voltlane." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SimulatedItems()
        let names = MacVault.legacy
        let item = MacVault.account
        let a = MacVault(store: store, defaults: defaults)
        let data = Data("fixture".utf8)
        check(a.put(data, account: names[0]) != 0, "locked by default")
        check(a.open() == .ready && store.writes == 0 && store.approvals.isEmpty, "no keychain item for demo")
        check(a.put(data, account: "unexpected") != 0, "no unregistered slots")
        for (index, name) in names.enumerated() {
            store.values[name] = Data([UInt8(index)])
            store.blocked.insert(name)
        }
        let originals = store.values
        check(a.open() == .needsImport(5) && store.approvals.isEmpty, "detect legacy without UI")
        check(!a.remove(names[0]) && a.read(names[1]) == nil, "no access during migration")
        check(a.open(allowing: .needsImport(3)) == .needsImport(5) && store.approvals.isEmpty, "stale confirmation")
        store.reject = names[1]
        check(a.open(allowing: .needsImport(5)) == .paused(4), "stop on first cancellation")
        check(store.approvals == Array(names.prefix(2)) && store.writes == 1, "no further prompts")
        let b = MacVault(store: store, defaults: defaults)
        check(b.open() == .needsImport(4) && store.approvals.count == 2, "resume silently after restart")
        store.reject = nil
        store.writeError = true
        check(b.open(allowing: .needsImport(4)) == .unavailable, "write failure reported")
        store.writeError = false
        check(b.open() == .needsImport(4), "partial import preserved")
        check(b.open(allowing: .needsImport(4)) == .ready, "finish transfer")
        check(store.approvals.filter { $0 == names[0] }.count == 1, "approved entries not requested twice")
        check(names.allSatisfy { b.read($0) == originals[$0] && store.values[$0] == originals[$0] }, "verified copy")
        check(b.put(data, account: names[1], insertOnly: true) == errSecDuplicateItem, "never replace signing key")
        let total = store.approvals.count
        for _ in 0..<4 {
            let next = MacVault(store: store, defaults: defaults)
            check(next.open() == .ready && next.read(names[0]) == originals[names[0]], "quiet restart")
        }
        check(store.approvals.count == total, "no startup approvals")
        store.blocked.insert(item)
        check(b.put(data, account: names[0]) != 0 && !b.remove(names[0]), "running app cannot overwrite locked storage")
        check(b.open() == .locked && store.approvals.count == total, "no automatic authorization")
        store.reject = item
        check(b.open(allowing: .locked) == .locked && store.approvals.count == total + 1, "one denied request")
        store.reject = nil
        check(b.open(allowing: .locked) == .ready && store.approvals.count == total + 2, "one approval after update")
        check(b.put(data, account: names[0]) == 0 && b.read(names[0]) == data, "refresh token saved")
        check(b.read(names[1]) == originals[names[1]], "refresh preserves other records")
        store.missingPermission = true
        check(!b.remove(names[0]) && b.read(names[0]) == nil, "cannot claim full deletion if old copy protected")
        check(b.open() == .ready && b.read(names[0]) == nil, "old token never resurrected")
        store.missingPermission = false
        for name in names { check(b.remove(name), "explicit removal") }
        check(store.values.count == 1 && b.open() == .ready && b.read(names[1]) == nil, "empty envelope")
        store.values[item] = Data([1, 2, 3])
        check(b.open() == .unavailable && b.put(data, account: names[0]) != 0, "corruption fails closed")
        store.values = originals
        check(b.open() == .unavailable, "no older account recovery after external deletion")
        store.readError = true
        check(MacVault(store: store).open() == .unavailable, "locked keychain is not empty")
        let fresh = MacVault(store: SimulatedItems())
        check(fresh.open() == .ready && fresh.put(data, account: names[1], insertOnly: true) == 0, "first use")
        check(fresh.read(names[1]) == data, "first use readback")
    }
}
#endif
