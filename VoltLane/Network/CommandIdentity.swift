import CryptoKit
import Foundation
import Security

// Per-installation private key. Only the public SPKI and a static callback may
// go on the web. Access tokens and client secrets never enter either export.
struct CommandIdentity {
    private static let original = "fleet-command.v1"
    private static let alternate = "fleet-command.imported.v1"
    private static let selection = "sf.fleet.imported-key.v1"
    private static var account: String {
        UserDefaults.standard.bool(forKey: selection) ? alternate : original
    }
    private let key: P256.KeyAgreement.PrivateKey
    init() { key = P256.KeyAgreement.PrivateKey() }
    init(raw: Data) throws { key = try P256.KeyAgreement.PrivateKey(rawRepresentation: raw) }
    var raw: Data { key.rawRepresentation }
    var publicPEM: Data { Data((key.publicKey.pemRepresentation + "\n").utf8) }
    static func fingerprint(_ publicKey: P256.KeyAgreement.PublicKey) -> String {
        SHA256.hash(data: publicKey.x963Representation).map { String(format: "%02X", $0) }.joined()
    }
    var fingerprint: String { Self.fingerprint(key.publicKey) }
    static func localFingerprint() -> String? { (try? load())?.fingerprint }
    static func load(expected: String? = nil) throws -> Self {
        guard let data = Vault.load(Data.self, account: account), let identity = try? Self(raw: data),
            expected == nil || expected == identity.fingerprint
        else {
            throw SnowError(L("Der passende Fahrzeugschlüssel fehlt auf diesem Gerät."))
        }
        return identity
    }
    func install() throws { try install(in: Self.account) }

    // Only after a successful Tesla sign-in and vehicle selection. Keep the
    // previously generated developer key in its original keychain slot.
    func adoptRegisteredKey() throws {
        if Self.localFingerprint() == fingerprint { return }
        try install(in: Self.alternate)
        UserDefaults.standard.set(true, forKey: Self.selection)
    }
    private func install(in slot: String) throws {
        // Never replace an existing key, including an inaccessible keychain item.
        #if os(macOS)
        let result = Vault.mac.put(try JSONEncoder().encode(raw), account: slot, insertOnly: true)
        #else
        let fields: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(raw),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let q = Vault.query(slot).merging(fields) { _, new in new }
        let result = SecItemAdd(q as CFDictionary, nil)
        #endif
        if result == errSecDuplicateItem, let existing = Vault.load(Data.self, account: slot),
            (try? Self(raw: existing))?.fingerprint == fingerprint { return }
        guard result == errSecSuccess else {
            throw SnowError(
                result == errSecDuplicateItem
                    ? L("Hier liegt schon ein anderer Fahrzeugschlüssel. Er wurde nicht überschrieben.")
                    : L("Der Schlüssel konnte nicht im Schlüsselbund angelegt werden."))
        }
    }
    static func remove() throws {
        guard Vault.delete(account) else { throw SnowError(L("Der Schlüssel konnte nicht entfernt werden.")) }
        UserDefaults.standard.removeObject(forKey: selection)
    }
}

struct DeviceTransfer {
    let sealed: Data
    let passcode: String
    private static let prefix = Data("Snowflake-Key-1\n".utf8)
    private struct Bag: Codable {
        let scalar: Data
        let client: String
        let domain: String
        let us: Bool
        let personalReturn: String?
    }
    static func seal(_ identity: CommandIdentity, client: String, domain: String, us: Bool,
                     personalReturn: String? = nil) throws -> Self {
        if let route = personalReturn, !PersonalSetup.allowsReturn(route) {
            throw SnowError(L("Ungültige Adresse."))
        }
        var random = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else {
            throw SnowError(L("Es konnte kein Übertragungscode erstellt werden."))
        }
        let key = SymmetricKey(data: random)
        let passcode = stride(from: 0, to: random.count, by: 2).map {
            String(format: "%02X%02X", random[$0], random[$0 + 1])
        }.joined(separator: "-")
        let bytes = try JSONEncoder().encode(Bag(
            scalar: identity.raw, client: client, domain: domain, us: us, personalReturn: personalReturn))
        guard bytes.count < 3000, let result = try AES.GCM.seal(bytes, using: key, authenticating: prefix).combined
        else { throw SnowError(L("Die Übertragung konnte nicht vorbereitet werden.")) }
        return Self(sealed: prefix + result, passcode: passcode)
    }
    static func open(_ input: Data, passcode: String) throws -> (CommandIdentity, String, String, Bool, String?) {
        let wrong = SnowError(L("Die Datei oder der Übertragungscode passt nicht."))
        guard input.count < 4096, input.starts(with: prefix), passcode.utf8.count <= 80 else { throw wrong }
        let text = passcode.filter { !$0.isWhitespace && $0 != "-" }
        guard text.count == 32, text.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw wrong }
        let chars = Array(text)
        let bytes = stride(from: 0, to: 32, by: 2).compactMap { UInt8(String(chars[$0...$0 + 1]), radix: 16) }
        guard bytes.count == 16,
            let container = try? AES.GCM.SealedBox(combined: input.dropFirst(prefix.count)),
            let clear = try? AES.GCM.open(container, using: SymmetricKey(data: bytes), authenticating: prefix),
            let bag = try? JSONDecoder().decode(Bag.self, from: clear),
            let identity = try? CommandIdentity(raw: bag.scalar),
            bag.client.utf8.count <= 256, bag.domain.utf8.count <= 240,
            bag.personalReturn.map(PersonalSetup.allowsReturn) ?? true
        else { throw wrong }
        return (identity, bag.client, bag.domain, bag.us, bag.personalReturn)
    }
}

// Small, deterministic ZIP with exactly two known public entries. No paths or
// content supplied by a user, no private-key archive extraction in the app.
enum PublicSite {
    static let path = ".well-known/appspecific/com.tesla.3p.public-key.pem"
    static let callback = "snowflake/return.html"
    static func page() throws -> Data {
        guard let url = Bundle.main.url(forResource: "return", withExtension: "html"),
            let page = try? Data(contentsOf: url), !page.isEmpty
        else {
            throw SnowError(L("Die Rückgabeseite fehlt im App-Paket."))
        }
        return page
    }
    static func make(publicKey: Data, page: Data) throws -> Data {
        guard publicKey.count < 2048,
            (try? P256.KeyAgreement.PublicKey(pemRepresentation: String(decoding: publicKey, as: UTF8.self))) != nil,
            !String(decoding: publicKey, as: UTF8.self).contains("PRIVATE"), !page.isEmpty, page.count < 65536
        else { throw SnowError(L("Die öffentlichen Dateien sind ungültig.")) }
        func le<T: FixedWidthInteger>(_ n: T) -> Data { withUnsafeBytes(of: n.littleEndian) { Data($0) } }
        func word(_ n: Int) -> Data { le(UInt16(n)) }
        func size(_ n: Int) -> Data { le(UInt32(n)) }
        var local = Data()
        var index = Data()
        for (path, contents) in [(Self.path, publicKey), (Self.callback, page)] {
            let filename = Data(path.utf8)
            var crc = UInt32.max
            for b in contents {
                crc ^= UInt32(b)
                for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xedb8_8320 : 0) }
            }
            var meta = word(20) + word(0x0800) + word(0) + word(0) + word(0x0021)
            meta += le(~crc) + size(contents.count) + size(contents.count) + word(filename.count) + word(0)
            index += size(0x0201_4b50) + word(20) + meta
            index += word(0) + word(0) + word(0) + size(0) + size(local.count) + filename
            local += size(0x0403_4b50) + meta + filename + contents
        }
        var end = size(0x0605_4b50) + word(0) + word(0) + word(2) + word(2)
        end += size(index.count) + size(local.count) + word(0)
        return local + index + end
    }
}
