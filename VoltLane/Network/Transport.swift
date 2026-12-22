import CryptoKit
import Foundation
import Security

struct SessionToken: Codable, Equatable {
    var provider: Provider
    var access: String
    var refresh: String
    var expires: Date
    var clientID: String
    var region: String = ""
    var vin: String = ""
    var location: Bool = false
    var retainStand: Bool? = nil
    var stand: OfflineStand? = nil
    var domain: String? = nil
    var personalReturn: String? = nil
    var scopeCommands: Bool? = nil
    var keyFingerprint: String? = nil
    var selectionName: String? = nil
    var identity: String? = nil
    var autoCache: Bool? = nil
}

enum Vault {
    static let service = "org.example.voltlane.personal"
    #if os(macOS)
    static let mac = MacVault(store: MacKeychainItems(service: service), defaults: .standard)
    #endif
    static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false,
        ]
    }
    static func load<T: Decodable>(_ type: T.Type, account: String) -> T? {
        #if os(macOS)
        guard let d = mac.read(account) else { return nil }
        #else
        var q = query(account)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else {
            return nil
        }
        #endif
        return try? JSONDecoder().decode(type, from: d)
    }
    static func put<T: Encodable>(_ content: T, account: String) throws {
        #if os(macOS)
        let status = mac.put(try JSONEncoder().encode(content), account: account)
        #else
        let q = query(account)
        let fields: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(content),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        #endif
        guard status == errSecSuccess else {
            throw SnowError(L("Speichern im Schlüsselbund nicht möglich. Die Sitzung gilt nur bis zum Schließen."))
        }
    }
    @discardableResult static func delete(_ account: String) -> Bool {
        #if os(macOS)
        return mac.remove(account)
        #else
        let code = SecItemDelete(query(account) as CFDictionary)
        return code == errSecSuccess || code == errSecItemNotFound
        #endif
    }
}

final class RedirectBlock: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
enum Transport {
    #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
    // Exercise the real request builder and decoder with only in-process data.
    @MainActor static var fixtureResponse: ((URLRequest) throws -> Fields)?
    #endif
    static let europe = "https://fleet-api.prd.eu.vn.cloud.tesla.com"
    static let usa = "https://fleet-api.prd.na.vn.cloud.tesla.com"
    static let teslaAuth = "https://auth.tesla.com/oauth2/v3/authorize"
    static let teslaTokens = "https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token"
    static let scheme = "org.example.voltlane"
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 35
        return URLSession(configuration: config, delegate: RedirectBlock(), delegateQueue: nil)
    }()
    static func random() throws -> String {
        var data = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, data.count, &data) == errSecSuccess else {
            throw SnowError(L("Die Anmeldung konnte nicht vorbereitet werden."))
        }
        return base64URL(Data(data))
    }
    static func base64URL(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }
    static func form(_ fields: [String: String]) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func clean(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: safe) ?? "" }
        return fields.keys.sorted().map { clean($0) + "=" + clean(fields[$0] ?? "") }.joined(separator: "&")
    }
    static func callback(_ url: URL, state: String) throws -> String {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let states = q.filter { $0.name == "state" }
        let codes = q.filter { $0.name == "code" }
        guard states.count == 1, states.first?.value == state, !state.isEmpty, codes.count == 1,
            !q.contains(where: { $0.name == "error" }), let code = codes.first?.value, !code.isEmpty,
            code.count < 4096
        else {
            throw SnowError(L("Anmeldung abgebrochen oder Rückmeldung ungültig."))
        }
        return code
    }
    static func json(
        _ location: String, token: String? = nil, form fields: [String: String]? = nil, body: Fields? = nil
    ) async throws -> Fields {
        guard let url = URL(string: location), url.scheme == "https", url.user == nil, url.password == nil,
            [europe, usa, teslaTokens].contains(where: { location == $0 || location.hasPrefix($0 + "/") }),
            [europe, usa, teslaTokens].compactMap({ URL(string: $0)?.host }).contains(url.host ?? ""),
            url.port == nil
        else { throw SnowError(L("Unzulässiges Verbindungsziel.")) }
        var request = URLRequest(url: url)
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("VoltLane/1.9", forHTTPHeaderField: "User-Agent")
        if let fields {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Self.form(fields).utf8)
        } else if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        #if LOCAL_VERIFICATION || (VOLTLANE_UI_TEST && targetEnvironment(simulator))
        let built = request
        return try await MainActor.run {
            guard let fixtureResponse else { throw CancellationError() }
            return try fixtureResponse(built)
        }
        #else
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch {
            throw SnowError(L("Verbindung unterbrochen. Prüfe Internet und Server."))
        }
        guard let http = response as? HTTPURLResponse, data.count < 5_000_000 else {
            throw SnowError(L("Unerwartete Antwort."))
        }
        switch http.statusCode {
        case 200...299: break
        case 400, 401: throw SnowError(L("Anmeldung nicht bestätigt. Bitte neu verbinden."), status: http.statusCode)
        case 403: throw SnowError(L("Für diesen Zugriff fehlt die Freigabe."), status: 403)
        case 408: throw SnowError(L("Tesla hat keine Fahrzeugantwort erhalten."), status: 408)
        case 429: throw SnowError(L("Tesla bittet um eine Pause. Bitte später erneut versuchen."), status: 429)
        default: throw SnowError(L("Der Dienst antwortete mit HTTP {0}.", http.statusCode), status: http.statusCode)
        }
        if data.isEmpty { return [:] }
        guard let result = (try? JSONSerialization.jsonObject(with: data)) as? Fields else {
            throw SnowError(L("Das Datenformat hat sich geändert."))
        }
        return result
        #endif
    }
    static func applyTokens(_ result: Fields, previous: SessionToken) throws -> SessionToken {
        guard let access = result["access_token"] as? String, !access.isEmpty,
            let seconds = number(result["expires_in"]), (15...31_536_000).contains(seconds)
        else { throw SnowError(L("Keine gültige Sitzung erhalten.")) }
        var token = previous
        token.access = access
        token.expires = Date().addingTimeInterval(seconds)
        if let refresh = result["refresh_token"] as? String, !refresh.isEmpty { token.refresh = refresh }
        guard !token.refresh.isEmpty else { throw SnowError(L("Die Freigabe für dauerhaften Zugriff fehlt.")) }
        return token
    }
    static func renewed(_ session: SessionToken) async throws -> SessionToken {
        guard session.expires.timeIntervalSinceNow < 90 else { return session }
        guard session.provider == .tesla, !session.refresh.isEmpty else {
            throw SnowError(L("Bitte erneut verbinden."))
        }
        let location = teslaTokens
        let post = ["grant_type": "refresh_token", "client_id": session.clientID, "refresh_token": session.refresh]
        return try applyTokens(await json(location, form: post), previous: session)
    }
}
