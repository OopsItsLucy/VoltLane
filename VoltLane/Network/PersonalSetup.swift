import CryptoKit
import Foundation

// Optional, explicitly requested migration into the user's own development
// build. No URL opens the inbox. The launcher supplies only the fingerprint
// of the expected vehicle public key. An in-memory recipient key is unique
// to this installation, process and attempt. Never store it with the file.
struct PersonalSetup {
    static let marker = Data("VoltLane-Device-1\n".utf8)
    static let lifetime: TimeInterval = 1800
    static let nativeReturn = Transport.scheme + "://tesla/voltlane"
    static let inputLimit = 4096
    static func allowsReturn(_ address: String) -> Bool { address == nativeReturn }
    let expected: String
    private let recipient: P256.KeyAgreement.PrivateKey
    let created: Date
    var request: Data { recipient.publicKey.x963Representation }
    static func validFingerprint(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }
    init?(fingerprint: String, now: Date = Date()) {
        guard Self.validFingerprint(fingerprint) else { return nil }
        expected = fingerprint
        created = now
        recipient = P256.KeyAgreement.PrivateKey()
    }
    struct Registration: Decodable {
        let client: String
        let secret: String
        let region: String
        let key: Data
        let redirect: String
        let issued: Int
    }
    enum Invalid: Error { case file, expired, identity, registration }
    func open(_ input: Data, now: Date = Date()) throws -> Registration {
        guard (0..<Self.lifetime).contains(now.timeIntervalSince(created)) else { throw Invalid.expired }
        let offset = Self.marker.count
        guard input.count > offset + 65 + 28, input.count < Self.inputLimit,
            input.starts(with: Self.marker)
        else { throw Invalid.file }
        let header = Data(input.prefix(offset + 65))
        let peer = try P256.KeyAgreement.PublicKey(x963Representation: header.dropFirst(offset))
        let shared = try recipient.sharedSecretFromKeyAgreement(with: peer)
        let key = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: request, sharedInfo: header, outputByteCount: 32)
        let box = try AES.GCM.SealedBox(combined: input.dropFirst(header.count))
        let clear = try AES.GCM.open(box, using: key, authenticating: header + request)
        let data = try JSONDecoder().decode(Registration.self, from: clear)
        let age = now.timeIntervalSince1970 - Double(data.issued)
        guard (-90..<Self.lifetime).contains(age) else { throw Invalid.expired }
        guard try CommandIdentity(raw: data.key).fingerprint == expected else { throw Invalid.identity }
        guard SetupProgress.clientID(data.client) == data.client, data.region == "eu" || data.region == "na",
            Self.allowsReturn(data.redirect), (6...512).contains(data.secret.utf8.count),
            !data.secret.contains(where: { $0.isWhitespace })
        else { throw Invalid.registration }
        return data
    }
}

// Xcode transfers only the public request and its encrypted, single-device
// response. Nothing from this folder is published, backed up or opened via a link.
struct SetupInbox {
    let directory: URL
    let setup: PersonalSetup
    var requestURL: URL { directory.appendingPathComponent("request.bin") }
    var replyURL: URL { directory.appendingPathComponent("registration.vlsetup") }
    var stateURL: URL { directory.appendingPathComponent("phase.txt") }

    enum Phase: String {
        case waiting, ready, login, choose, connected, sessionOnly, retry, expired, cancelled
        case device, opening, browser, webSession, exchange, vehicles
        case deviceRetry, openingRetry, browserRetry, webSessionRetry, exchangeRetry, vehiclesRetry
    }
    static func start(arguments: [String] = CommandLine.arguments) throws -> Self? {
        let flag = "--voltlane-prepare="
        guard let arg = arguments.first(where: { $0.hasPrefix(flag) }),
            let setup = PersonalSetup(fingerprint: String(arg.dropFirst(flag.count)))
        else { return nil }
        let cache = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var folder = cache.appendingPathComponent("VoltLaneSetup", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw PersonalSetup.Invalid.file }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let inbox = Self(directory: folder, setup: setup)
        inbox.clean()
        inbox.phase(.waiting)
        try setup.request.write(to: inbox.requestURL, options: .withoutOverwriting)
        return inbox
    }
    func phase(_ p: Phase) {
        try? Data(p.rawValue.utf8).write(to: stateURL, options: .atomic)
    }
    func takeReply() throws -> Data? {
        guard FileManager.default.fileExists(atPath: replyURL.path) else { return nil }
        let fields = try replyURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard fields.isRegularFile == true, fields.isSymbolicLink != true, let size = fields.fileSize,
            size < PersonalSetup.inputLimit
        else { throw PersonalSetup.Invalid.file }
        let stream = try FileHandle(forReadingFrom: replyURL)
        defer { try? stream.close() }
        guard let bytes = try stream.read(upToCount: PersonalSetup.inputLimit), bytes.count == size else { return nil }
        _ = try setup.open(bytes)
        clean()
        return bytes
    }
    func clean() {
        for file in [requestURL, replyURL] {
            if let attrs = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                attrs.isRegularFile == true, attrs.isSymbolicLink != true
            { try? FileManager.default.removeItem(at: file) }
        }
    }
}
