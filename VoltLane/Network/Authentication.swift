import AuthenticationServices
import Foundation

#if os(iOS)
import UIKit
#else
import AppKit
#endif

// The web browser only hands a one-time authorization code to this app.
@MainActor final class SignIn: NSObject {
    @MainActor private final class Presenter: NSObject, ASWebAuthenticationPresentationContextProviding {
        let window: ASPresentationAnchor
        init(_ window: ASPresentationAnchor) { self.window = window }
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
    }
    private var browser: ASWebAuthenticationSession?
    private var browserWait: CheckedContinuation<URL, Error>?
    private var deadline: Task<Void, Never>?
    private var flow: UUID?
    private var presenter: Presenter?
    private var externalState: String?
    private var expires: ContinuousClock.Instant?

    enum Step: String {
        case device, opening, browser, webSession, exchange, vehicles
        var hint: String {
            switch self {
            case .device: return L("Bestätige deine Identität auf diesem Gerät.")
            case .opening: return L("Das Tesla-Fenster wird geöffnet …")
            case .browser: return L("Melde dich im Browser bei Tesla an. Erlaube danach die Rückkehr zu VoltLane.")
            case .webSession: return L("Bei Tesla anmelden")
            case .exchange: return L("Tesla prüft die Anmeldung …")
            case .vehicles: return L("Fahrzeugliste wird geladen …")
            }
        }
    }

    private func activeAnchor() -> ASPresentationAnchor? {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            if let window = scene.windows.first(where: {
                $0.isKeyWindow && !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil
            }) { return window }
        }
        return nil
        #else
        guard NSApp.isActive, let window = NSApp.keyWindow ?? NSApp.mainWindow, window.isVisible else { return nil }
        return window.attachedSheet ?? window
        #endif
    }

    // Face ID and LocalAuthentication can complete before the scene is active.
    // Wait for the real, stable presentation window instead of creating a detached one.
    private func readyWindow() async throws -> ASPresentationAnchor {
        var previous: ASPresentationAnchor?
        var stable = 0
        for _ in 0..<65 {
            try Task.checkCancellation()
            if let window = activeAnchor() {
                stable = window === previous ? stable + 1 : 0
                if stable >= 3 { return window }
                previous = window
            } else {
                previous = nil
                stable = 0
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw SnowError(Self.windowMessage)
    }

    private static var windowMessage: String {
        L("Kein aktives App-Fenster. Öffne VoltLane und versuche es erneut.")
    }
    private static var browserMessage: String {
        L("Der Browser konnte nicht starten. Versuche das private Anmeldefenster.")
    }
    private static var privateMessage: String {
        L("Das private Fenster konnte nicht starten. Versuche es im Browser.")
    }
    private static var timeoutMessage: String {
        L("Die Anmeldung ist nach 10 Minuten abgelaufen. Bitte starte sie erneut.")
    }
    static func failureMessage(_ error: Error?) -> String {
        if let problem = error as? ASWebAuthenticationSessionError {
            switch problem.code {
            case .canceledLogin: return L("Das Anmeldefenster wurde geschlossen.")
            case .presentationContextInvalid, .presentationContextNotProvided: return windowMessage
            default: break
            }
        }
        return privateMessage
    }

    // URL events are untrusted. Only a live, external flow can consume a
    // callback. Ignore other URLs without terminating the genuine sign-in.
    static func matchesReturn(_ url: URL, state: String?) -> Bool {
        guard let state, !state.isEmpty, url.absoluteString.utf8.count <= 16_384,
            checkDestination(url, host: "tesla", native: true),
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return false }
        let states = items.filter { $0.name == "state" }
        guard states.count == 1, states[0].value == state else { return false }
        let codes = items.filter { $0.name == "code" }
        let errors = items.filter { $0.name == "error" }
        if errors.count == 1 && codes.isEmpty { return !(errors[0].value ?? "").isEmpty }
        return errors.isEmpty && (try? Transport.callback(url, state: state)) != nil
    }
    func receive(_ url: URL) {
        guard flow != nil, Self.matchesReturn(url, state: externalState) else { return }
        finish(url)
    }

    private func register(_ pending: CheckedContinuation<URL, Error>, state: String?,
                          lifetime: Duration = .seconds(600)) -> UUID {
        let id = UUID()
        flow = id
        browserWait = pending
        expires = .now.advanced(by: lifetime)
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: lifetime) } catch { return }
            guard let self, self.flow == id else { return }
            self.finish(nil, failure: Self.timeoutMessage)
        }
        externalState = state
        return id
    }

    #if LOCAL_VERIFICATION
    func simulatedReturn(state: String, lifetime: Duration = .seconds(2), events: [URL]) async throws -> URL {
        try await withCheckedThrowingContinuation { pending in
            _ = register(pending, state: state, lifetime: lifetime)
            for url in events { receive(url) }
        }
    }
    #endif

    private func open(_ target: URL, external: String?, report: @escaping (Step) -> Void) async throws -> URL {
        guard flow == nil else { throw SnowError(L("Eine Anmeldung läuft bereits.")) }
        report(.opening)
        let window = try await readyWindow()
        try Task.checkCancellation()
        guard flow == nil else { throw SnowError(L("Eine Anmeldung läuft bereits.")) }
        return try await withCheckedThrowingContinuation { pending in
            let id = register(pending, state: external)
            if external != nil {
                report(.browser)
                #if os(iOS)
                UIApplication.shared.open(target, options: [:]) { [weak self] opened in
                    guard !opened, let self, self.flow == id else { return }
                    self.finish(nil, failure: Self.browserMessage)
                }
                #else
                if !NSWorkspace.shared.open(target), flow == id { finish(nil, failure: Self.browserMessage) }
                #endif
                return
            }
            presenter = Presenter(window)
            let callback: (URL?, Error?) -> Void = { [weak self] url, error in
                Task { @MainActor in
                    guard let self, self.flow == id else { return }
                    self.finish(url, failure: url == nil ? Self.failureMessage(error) : nil)
                }
            }
            let session: ASWebAuthenticationSession
            if #available(iOS 17.4, macOS 14.4, *) {
                session = ASWebAuthenticationSession(
                    url: target, callback: .customScheme(Transport.scheme), completionHandler: callback)
            } else {
                session = ASWebAuthenticationSession(
                    url: target, callbackURLScheme: Transport.scheme, completionHandler: callback)
            }
            browser = session
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = true
            report(.webSession)
            if !session.start() { finish(nil, failure: Self.privateMessage) }
        }
    }
    private func finish(_ url: URL?, failure: String? = nil) {
        guard let waiting = browserWait else { return }
        let expired = expires.map { ContinuousClock.now >= $0 } ?? true
        browserWait = nil
        flow = nil
        externalState = nil
        expires = nil
        let session = browser
        browser = nil
        session?.presentationContextProvider = nil
        if url == nil || expired { session?.cancel() }
        presenter = nil
        deadline?.cancel()
        deadline = nil
        if let url, !expired {
            waiting.resume(returning: url)
        } else {
            waiting.resume(throwing: SnowError(expired ? Self.timeoutMessage : failure ?? L("Das Anmeldefenster wurde geschlossen.")))
        }
    }
    func cancel() { finish(nil) }
    static func checkDestination(_ url: URL, host: String, native: Bool = false) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let path = parts.percentEncodedPath
        return url.scheme == Transport.scheme && url.host == host && url.port == nil
            && (native ? path == "/voltlane" : path.isEmpty || path == "/")
            && url.user == nil && url.password == nil && url.fragment == nil
    }
    nonisolated static func partnerRedirect(_ domain: String) throws -> String {
        let host = domain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:[a-z0-9](?:[a-z0-9\-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"#
        guard host.count < 240, host.range(of: pattern, options: .regularExpression) != nil else {
            throw SnowError(L("Gib nur deine bei Tesla registrierte Domain ein."))
        }
        return "https://" + host + "/snowflake/return.html"
    }
    func tesla(
        client: String, partner: String, secret: String, us: Bool, location: Bool, commands: Bool, keyID: String?,
        personalReturn: String? = nil, useBrowser: Bool = false, report: @escaping (Step) -> Void = { _ in }
    ) async throws -> SessionToken {
        let client = client.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (5...256).contains(client.count), (6...512).contains(secret.count) else {
            throw SnowError(L("Die Daten deiner privaten Fleet-App fehlen."))
        }
        let uri: String
        if let personalReturn {
            guard PersonalSetup.allowsReturn(personalReturn) else { throw SnowError(L("Ungültige Adresse.")) }
            uri = personalReturn
        } else {
            uri = try Self.partnerRedirect(partner)
        }
        let native = uri == PersonalSetup.nativeReturn
        let verifier = native ? try Transport.random() : nil
        let audience = us ? Transport.usa : Transport.europe
        let scope = FleetEnrollment.userScopes(location: location, commands: commands)
        let state = try Transport.random()
        var parameters = [
            "client_id": client, "redirect_uri": uri, "response_type": "code",
            "scope": scope, "state": state, "nonce": try Transport.random(), "prompt": "login",
            "locale": Strings.shared.active.localeTag, "require_requested_scopes": "true",
        ]
        if let verifier {
            parameters["code_challenge"] = Transport.challenge(verifier)
            parameters["code_challenge_method"] = "S256"
        }
        let query = Transport.form(parameters)
        try Task.checkCancellation()
        guard let url = URL(string: Transport.teslaAuth + "?" + query) else {
            throw SnowError(L("Ungültige Adresse."))
        }
        let reply = try await open(url, external: native && useBrowser ? state : nil, report: report)
        try Task.checkCancellation()
        guard Self.checkDestination(reply, host: "tesla", native: native) else {
            throw SnowError(L("Die Rückmeldung stammt nicht aus der Tesla-Anmeldung."))
        }
        let code = try Transport.callback(reply, state: state)
        report(.exchange)
        var initial = SessionToken(
            provider: .tesla, access: "", refresh: "", expires: .distantPast, clientID: client, region: audience,
            location: location)
        // The authorization return address is independent of the vehicle's
        // existing signing domain. Never offer an unrelated pairing URL.
        initial.domain = personalReturn == nil ? URL(string: uri)?.host : nil
        initial.personalReturn = personalReturn
        initial.identity = UUID().uuidString
        initial.scopeCommands = commands
        initial.keyFingerprint = commands ? keyID : nil
        var fields = [
            "grant_type": "authorization_code", "audience": audience, "client_id": client, "client_secret": secret,
            "code": code, "redirect_uri": uri,
        ]
        if let verifier { fields["code_verifier"] = verifier }
        try Task.checkCancellation()
        return try Transport.applyTokens(await Transport.json(Transport.teslaTokens, form: fields), previous: initial)
    }
}
