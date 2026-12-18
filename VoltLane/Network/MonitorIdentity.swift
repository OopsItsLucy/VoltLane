#if os(iOS) || LOCAL_VERIFICATION
import CryptoKit
import Foundation
import Security

/// Device-only key. It is never a CommandIdentity, never sent to Tesla's
/// cloud and never included in the exported Fleet setup or LAN preferences.
struct MonitorIdentity {
    private let key: P256.KeyAgreement.PrivateKey
    let role: NearbyRole

    private init(_ key: P256.KeyAgreement.PrivateKey, role: NearbyRole) { self.key = key; self.role = role }

    // Login tokens rotate, so scope the local key to the Fleet registration
    // and vehicle. Access still requires an active matching app session.
    static func account(for token: SessionToken, role: NearbyRole = .monitor) -> String? {
        guard token.provider == .tesla, Fleet.supportsKey(token.vin),
              let fleet = token.keyFingerprint, !fleet.isEmpty, !token.clientID.isEmpty else { return nil }
        let binding = [token.vin, token.clientID, fleet].joined(separator: "\u{0}")
        return "ble." + role.rawValue + ".v1." + Data(SHA256.hash(data: Data(binding.utf8))).base64EncodedString()
    }

    static func load(for token: SessionToken, role: NearbyRole = .monitor) throws -> Self? {
        guard let slot = account(for: token, role: role) else { throw Failure.unavailable }
        var q = Vault.query(slot)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let d = result as? Data,
              let key = try? P256.KeyAgreement.PrivateKey(rawRepresentation: d),
              CommandIdentity.fingerprint(key.publicKey) != token.keyFingerprint else { throw Failure.unavailable }
        return Self(key, role: role)
    }

    enum Failure: Error { case unavailable }

    // Called only after the user approves an offer. Always reuse this key
    // on retry, even if the previous vehicle confirmation arrived late.
    static func prepare(for token: SessionToken, role: NearbyRole = .monitor) throws -> Self {
        if let saved = try load(for: token, role: role) { return saved }
        guard let slot = account(for: token, role: role) else { throw Failure.unavailable }
        let generated = P256.KeyAgreement.PrivateKey()
        var entry = Vault.query(slot)
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        entry[kSecValueData as String] = generated.rawRepresentation
        let status = SecItemAdd(entry as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem,
              let stored = try load(for: token, role: role) else { throw Failure.unavailable }
        return stored
    }

    func reader(vin: String) -> NearbyReader? { NearbyReader(vin: vin, raw: key.rawRepresentation) }
    var fingerprint: String { CommandIdentity.fingerprint(key.publicKey) }

    func transaction(vin: String, job: TeslaJob) -> RadioAction? {
        guard role == .driver, job.plan == nil, job.latitude == 0, job.longitude == 0 else { return nil }
        let handle = key.rawRepresentation.withUnsafeBytes { bytes in
            LaneActionOpen(vin, job.name, job.value, job.passenger ?? 0,
                           bytes.bindMemory(to: UInt8.self).baseAddress, Int32(bytes.count))
        }
        return RadioAction(handle)
    }

    func offer() -> Data? {
        var data = [UInt8](repeating: 0, count: 256)
        let count = key.publicKey.x963Representation.withUnsafeBytes { bytes in
            let ptr = bytes.bindMemory(to: UInt8.self).baseAddress
            switch role {
            case .monitor: return Int(LaneMonitorOffer(ptr, Int32(bytes.count), &data, 256))
            case .driver: return Int(LaneDriverOffer(ptr, Int32(bytes.count), &data, 256))
            }
        }
        guard (1...data.count).contains(count) else { return nil }
        return Data(data.prefix(count))
    }

    static func issue(_ frame: Data) -> MonitorPairing? {
        guard (1...1024).contains(frame.count) else { return nil }
        let code = frame.withUnsafeBytes { LaneMonitorIssue($0.bindMemory(to: UInt8.self).baseAddress, Int32($0.count)) }
        switch code {
        case 1: return .full
        case 2: return .timedOut
        case 3: return .declined
        default: return nil
        }
    }

    #if LOCAL_VERIFICATION
    static func disposable(_ role: NearbyRole = .monitor) -> Self { Self(P256.KeyAgreement.PrivateKey(), role: role) }
    #endif
}
#endif
