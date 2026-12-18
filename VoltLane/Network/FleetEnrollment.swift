import CryptoKit
import Foundation

enum FleetEnrollment {
    static func dataScopes(location: Bool, commands: Bool) -> String {
        "vehicle_device_data" + (location ? " vehicle_location" : "")
            + (commands ? " vehicle_cmds vehicle_charging_cmds" : "")
    }
    static func userScopes(location: Bool, commands: Bool) -> String {
        "openid offline_access " + dataScopes(location: location, commands: commands)
    }
    static func verifyKey(_ bytes: Data, expected: String) throws {
        guard bytes.count <= 2048, let pem = String(data: bytes, encoding: .utf8),
            let key = try? P256.KeyAgreement.PublicKey(
                pemRepresentation: pem.trimmingCharacters(in: .whitespacesAndNewlines)),
            CommandIdentity.fingerprint(key) == expected
        else {
            throw SnowError(
                L("Der öffentliche Schlüssel auf der Domain passt nicht zu diesem Gerät. Prüfe die PEM-Datei."))
        }
    }
    static func load(_ path: String) throws -> URLRequest {
        guard let url = URL(string: path), url.scheme == "https", url.user == nil, url.password == nil,
            url.port == nil, url.query == nil
        else { throw SnowError(L("Ungültige Adresse.")) }
        return URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    }
    static func download(_ path: String) async throws -> Data {
        let request = try load(path)
        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do { (bytes, response) = try await Transport.session.bytes(for: request) } catch {
            throw SnowError(L("Die eigene HTTPS-Domain ist gerade nicht erreichbar. Prüfe Domain und Zertifikat."))
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == request.url,
            http.expectedContentLength < 65_536
        else {
            throw SnowError(
                L("Die Datei „{0}“ ist über HTTPS nicht direkt erreichbar.", request.url?.lastPathComponent ?? ""))
        }
        var output = Data()
        for try await b in bytes {
            guard output.count < 65_536 else { throw SnowError(L("Unerwartete Antwort auf der eigenen Domain.")) }
            output.append(b)
        }
        return output
    }
    static func host(_ domain: String) throws -> String {
        let redirect = try SignIn.partnerRedirect(domain)
        guard let host = URL(string: redirect)?.host else { throw SnowError(L("Domain fehlt.")) }
        return host
    }
    static func checkSite(domain: String, expected: String?) async throws {
        let domain = try host(domain)
        let root = "https://" + domain + "/"
        if let expected {
            try verifyKey(try await download(root + PublicSite.path), expected: expected)
        }
        let page = try await download(root + PublicSite.callback)
        guard page == (try PublicSite.page()) else {
            throw SnowError(
                L("Die Rückgabeseite wurde verändert. Lade die beiliegende return.html unverändert hoch."))
        }
    }
    static func validateClient(_ client: String, _ secret: String) throws {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard (5...256).contains(client.utf8.count), client.unicodeScalars.allSatisfy({ allowed.contains($0) }),
            (6...512).contains(secret.utf8.count)
        else { throw SnowError(L("Trage die Client-ID und das Secret deiner eigenen Fleet-App ein.")) }
    }
    static func registrationConfirmed(_ json: Fields, host: String) -> Bool {
        guard json["error"] == nil || json["error"] is NSNull, let response = json["response"] else { return false }
        if let value = response as? Bool { return value }
        guard let fields = response as? Fields, !fields.isEmpty else { return false }
        if let error = fields["error"], !(error is NSNull) { return false }
        for key in ["result", "success"] where fields.keys.contains(key) {
            guard fields[key] as? Bool == true else { return false }
        }
        if let domain = fields["domain"] { return (domain as? String)?.lowercased() == host }
        return fields["account_id"] != nil || fields["id"] != nil
            || fields["result"] as? Bool == true || fields["success"] as? Bool == true
    }
    // Only on explicit registration. A partner token is never saved.
    static func register(
        client: String, domain: String, secret: String, us: Bool, location: Bool, commands: Bool, expected: String
    ) async throws {
        let id = client.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        try validateClient(id, secret)
        let domain = try host(domain)
        try await checkSite(domain: domain, expected: expected)
        let region = us ? Transport.usa : Transport.europe
        try Task.checkCancellation()
        let response = try await Transport.json(
            Transport.teslaTokens,
            form: [
                "grant_type": "client_credentials", "client_id": id, "client_secret": secret, "audience": region,
                "scope": dataScopes(location: location, commands: commands),
            ])
        guard let token = response["access_token"] as? String, !token.isEmpty else {
            throw SnowError(L("Tesla hat keine Partneranmeldung bestätigt."))
        }
        try Task.checkCancellation()
        let result = try await Transport.json(
            region + "/api/1/partner_accounts", token: token, body: ["domain": domain])
        guard registrationConfirmed(result, host: domain) else {
            throw SnowError(L("Die Registrierung ist noch nicht bestätigt. Bitte im Entwicklerkonto prüfen."))
        }
    }
    static func pairingURL(domain: String, vin: String) -> URL? {
        guard Fleet.supportsKey(vin), let name = try? host(domain) else { return nil }
        return URL(string: "https://tesla.com/_ak/" + name + "?vin=" + vin)
    }
}
