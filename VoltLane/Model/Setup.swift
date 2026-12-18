import CryptoKit
import Foundation

// A bookmark for the wizard only. No private key, secret, token, Tesla
// credentials or callback parameters belong in these preferences.
enum SetupProgress {
    static let siteKey = "sf.fleet.checked-site.v1"
    static let partnerKey = "sf.fleet.registration.v1"

    // Let people paste the origin, the exact file path or a bare hostname.
    // Unknown paths, HTTP, usernames, query strings and ports stay invalid.
    static func domain(_ text: String) -> String? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = input.lowercased().hasPrefix("https://") ? String(input.dropFirst(8)) : input
        let split = value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = split.first?.lowercased(), (try? SignIn.partnerRedirect(name)) != nil,
            split.count < 2 || ["", PublicSite.path, PublicSite.callback].contains(String(split[1]))
        else { return nil }
        return name
    }

    static func clientID(_ candidate: String) -> String? {
        let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (5...256).contains(clean.utf8.count),
            clean.range(of: #"^[a-zA-Z0-9._-]+$"#, options: .regularExpression) != nil
        else { return nil }
        return clean
    }

    private static func digest(_ fields: [String]) -> String {
        Data(SHA256.hash(data: Data(fields.joined(separator: "\n").utf8))).base64EncodedString()
    }
    static func site(_ input: String, key: String?) -> String? {
        guard let name = domain(input), let key, !key.isEmpty else { return nil }
        return digest(["site", name, key])
    }
    static func partner(_ input: String, client: String, key: String?, us: Bool) -> String? {
        guard let site = site(input, key: key), let id = clientID(client) else { return nil }
        return digest([site, id, us ? "US" : "EU"])
    }
    static func stage(
        _ defaults: UserDefaults, domain: String, client: String, key: String?, us: Bool, signedIn: Bool
    ) -> Int {
        if signedIn { return 3 }
        guard key?.isEmpty == false else { return 0 }
        if let registered = partner(domain, client: client, key: key, us: us),
            registered == defaults.string(forKey: partnerKey)
        {
            return 3
        }
        if let checked = site(domain, key: key), checked == defaults.string(forKey: siteKey) { return 2 }
        return 1
    }
}

@MainActor extension Garage {
    var setupStage: Int {
        SetupProgress.stage(
            defaults, domain: storedDomain, client: storedClient, key: signingID, us: regionUS, signedIn: fleetSaved)
    }
    var setupButton: String {
        if fleetSaved { return L("Zugang neu einrichten") }
        if hasPersonalLogin { return L("Bei Tesla anmelden") }
        if setupStage == 3 { return L("Bei Tesla anmelden") }
        return setupStage > 0 ? L("Einrichtung fortsetzen") : L("Mit Tesla anmelden")
    }
    func beginSetup() {
        guard !networkBusy else { return }
        authError = ""
        setupState = ""
        overlay = .direct
    }
}
