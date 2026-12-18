import Foundation
import SwiftUI
import WebKit

enum Resources {
    static func url(_ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Renderer")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
    }
}
/// Tracks only same-site navigation and change notifications. A candidate
/// triggers verification; it is never proof of a successful sign-in.
@MainActor struct ReportLoginGate {
    private(set) var sawLogin = false
    private(set) var pending = false
    private(set) var quiet = false
    private var lastLanding: String?
    private var formFinished = false
    private var nextProbe = Date.distantPast
    private var scheduledProbe = Date.distantPast
    private var cookieProbes = 0

    static func challenge(_ path: String) -> Bool {
        let segments = path.lowercased().split(separator: "/")
        return segments.contains {
            [
                "login", "signin", "sign-in", "password", "reset", "logout", "register",
                "verify", "verification", "challenge", "two-factor-challenge", "2fa", "mfa", "captcha",
            ].contains($0)
        }
    }
    mutating func submitted(_ url: URL?) {
        guard ReportReader.allowed(url) else { return }
        sawLogin = true
        formFinished = false
        lastLanding = nil
        pending = false
        quiet = false
    }
    mutating func page(_ url: URL?, slot: Int, finished: Bool) {
        guard ReportReader.allowed(url), let url, (1...9999).contains(slot) else {
            pending = false
            return
        }
        let path = url.path
        if Self.challenge(path) {
            sawLogin = true
            formFinished = finished || formFinished
            lastLanding = nil
            if !quiet { pending = false }
            return
        }
        // Some logins redirect to the news page or dashboard. Always
        // read *only* the chosen vehicle, irrespective of that URL.
        guard sawLogin || ReportReader.profileLanding(url, slot: slot) else { return }
        guard path != lastLanding else { return }
        lastLanding = path
        pending = true
        quiet = false
    }
    mutating func sessionChanged(_ url: URL?, now: Date = Date()) {
        // AJAX can leave the URL unchanged. No cookie names or values
        // enter the app. A failed speculative check leaves the form alone.
        guard sawLogin, formFinished, !pending, ReportReader.allowed(url),
            let path = url?.path, Self.challenge(path), cookieProbes < 3
        else { return }
        // The anonymous page can set a cookie just before the actual sign-in.
        // Keep one trailing check during the cooldown. Duplicate signals do not
        // postpone it, and a real navigation can still take priority.
        scheduledProbe = max(now.addingTimeInterval(1.3), nextProbe)
        pending = true
        quiet = true
    }
    func verificationDelay(now: Date = Date()) -> TimeInterval {
        quiet ? min(6, max(0, scheduledProbe.timeIntervalSince(now))) : 0.24
    }
    mutating func consume(now: Date = Date()) {
        if pending && quiet {
            cookieProbes += 1
            nextProbe = now.addingTimeInterval(6)
        }
        pending = false
        quiet = false
    }
}

@MainActor final class ReportReader: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver {
    static let base = "https://www.notateslaapp.com"
    static let sessionID = UUID(uuidString: "8A9EE0BD-47FE-455D-AEB2-7448E7440265")!
    #if LOCAL_VERIFICATION
    private lazy var store = WKWebsiteDataStore.nonPersistent()
    var localReport: ((URL) -> String)?
    #else
    private lazy var store = WKWebsiteDataStore(forIdentifier: Self.sessionID)
    #endif
    private var browser: WKWebView?
    private var operation: UUID?
    private var path = ""
    private var activeProfile: ReportProfile?
    private var first: Fields?
    private var deadline: Task<Void, Never>?
    private var allowNext = Date.distantPast
    private var retryAfter = Date.distantPast
    private var gate = ReportLoginGate()
    private var verification: Task<Void, Never>?
    private var urlObserver: NSKeyValueObservation?
    private var suspended = false
    private var quietRead = false
    var checkingInPlace: Bool { interactive && quietRead }
    private var worker: WKWebView?
    private var parseRetry: Task<Void, Never>?
    private var listening = false
    var onProfilePage: (() -> Void)?
    var nextRead: Date? { allowNext > Date() ? allowNext : nil }
    private var interactive = false
    var onSuccess: ((DriveReport, ReportProfile) -> Void)?
    var onError: ((String, Bool) -> Void)?
    var onLogin: ((String) -> Void)?
    private(set) var busy = false
    private(set) var needsLogin = false
    private var navigation: WKNavigation?
    var page: WKWebView {
        if let browser { return browser }
        let browser = makeBrowser()
        self.browser = browser
        urlObserver = browser.observe(\.url, options: [.new]) { [weak self] page, _ in
            Task { @MainActor [weak self, weak page] in
                guard let self, let page, page === self.browser, !page.isLoading else { return }
                self.landed(on: page.url, finished: false)
            }
        }
        return browser
    }
    private func makeBrowser() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let browser = WKWebView(frame: CGRect(x: 0, y: 0, width: 860, height: 900), configuration: config)
        browser.navigationDelegate = self
        browser.allowsBackForwardNavigationGestures = false
        return browser
    }
    static func allowed(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host == "www.notateslaapp.com" && url.user == nil && url.password == nil
            && url.port == nil
    }
    static func profileLanding(_ url: URL?, slot: Int = 1) -> Bool {
        guard allowed(url), let path = url?.path else { return false }
        guard (1...9999).contains(slot) else { return false }
        let base = "/vehicles/" + String(slot)
        return ["/vehicles", base, base + "/drives", base + "/software-update-history"].contains(
            path)
    }
    private var loginInstruction: String {
        L("Melde dich bei Not a Tesla App an. VoltLane prüft dein Auto und schließt die Seite automatisch.")
    }
    func beginLogin(_ profile: ReportProfile) {
        guard profile.valid else { return }
        stop()
        gate = ReportLoginGate()
        suspended = false
        activeProfile = profile
        interactive = true
        needsLogin = true
        if !listening {
            store.httpCookieStore.add(self)
            listening = true
        }
        onLogin?(loginInstruction)
        // The protected destination lets the site itself decide between
        // sign-in, a possible challenge and an already valid session.
        #if LOCAL_VERIFICATION
        let simulated = URL(string: Self.base + "/login")!
        page.loadHTMLString("<html><body>Offline</body></html>", baseURL: simulated)
        #else
        let url = URL(string: Self.base + profile.path + "/drives")!
        page.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
        #endif
    }
    func endLogin() {
        interactive = false
        if listening { store.httpCookieStore.remove(self) }
        listening = false
        gate = ReportLoginGate()
        verification?.cancel()
        urlObserver?.invalidate()
        urlObserver = nil
        closeBrowser()
        if !busy { activeProfile = nil }
    }
    func loginVisibility(active: Bool) {
        suspended = !active
        if !active { verification?.cancel() } else { scheduleVerification() }
    }
    private func landed(on url: URL?, finished: Bool) {
        guard interactive, !busy || quietRead, let profile = activeProfile else { return }
        gate.page(url, slot: profile.number, finished: finished)
        scheduleVerification()
    }
    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        guard interactive, !busy || quietRead, let browser, !browser.isLoading,
            cookieStore === store.httpCookieStore
        else { return }
        gate.sessionChanged(browser.url)
        scheduleVerification()
    }
    private func scheduleVerification() {
        guard interactive, !busy, !suspended, gate.pending else { return }
        verification?.cancel()
        let wait = UInt64(gate.verificationDelay() * 1_000_000_000)
        verification = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: wait) } catch { return }
            guard let self, self.interactive, !self.busy, !self.suspended, self.gate.pending,
                let browser = self.browser, !browser.isLoading, Self.allowed(browser.url)
            else { return }
            self.onProfilePage?()
        }
    }
    func read(profile: ReportProfile, fromLogin: Bool = false, force: Bool = false) {
        guard profile.valid, !busy, !interactive || (fromLogin && activeProfile == profile) else { return }
        activeProfile = profile
        if !fromLogin && needsLogin { return }
        if Date() < allowNext && !fromLogin && !force { return }
        if Date() < retryAfter {
            onError?(L("Not a Tesla App bittet um eine Abrufpause bis ") + timeLabel(allowNext) + ".", false)
            return
        }
        verification?.cancel()
        quietRead = fromLogin && !force && gate.pending && gate.quiet
        gate.consume()
        busy = true
        allowNext = Date().addingTimeInterval(300)
        onLogin?(L("Die beiden Fahrzeugseiten werden geprüft …"))
        let id = UUID()
        operation = id
        first = nil
        loadReport("drives")
        deadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000_000)
            guard !Task.isCancelled, self?.operation == id else { return }
            self?.fail(L("Der Fahrbericht hat zu lange gebraucht."))
        }
    }
    private func loadReport(_ kind: String) {
        guard let profile = activeProfile, profile.valid else {
            fail(L("Bitte das Fahrzeugprofil überprüfen."))
            return
        }
        path = profile.path + "/" + kind
        // A separate view shares only this app's dedicated website store.
        // Verification must never replace a challenge or the login document.
        if worker == nil { worker = makeBrowser() }
        #if LOCAL_VERIFICATION
        let url = URL(string: Self.base + path)!
        navigation = worker?.loadHTMLString(localReport?(url) ?? "", baseURL: url)
        #else
        navigation = worker?.load(
            URLRequest(
                url: URL(string: Self.base + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 22))
        #endif
    }
    private func closeBrowser() {
        browser?.navigationDelegate = nil
        browser?.stopLoading()
        browser = nil
    }
    func stop() {
        verification?.cancel()
        parseRetry?.cancel()
        parseRetry = nil
        worker?.navigationDelegate = nil
        worker?.stopLoading()
        worker = nil
        quietRead = false
        operation = nil
        first = nil
        navigation = nil
        deadline?.cancel()
        deadline = nil
        busy = false
        if !interactive {
            activeProfile = nil
            closeBrowser()
        }
    }
    func forget() async {
        endLogin()
        stop()
        allowNext = max(Date.distantPast, retryAfter)
        needsLogin = false
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
    private func fail(_ message: String, login: Bool = false) {
        if login { needsLogin = true }
        let silent = quietRead && login && first == nil
        stop()
        if silent && interactive {
            onError?("", false)
            onLogin?(loginInstruction)
            scheduleVerification()
            return
        }
        if interactive { onLogin?(message) }
        onError?(message, login)
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        guard Self.allowed(action.request.url), action.targetFrame != nil else {
            decisionHandler(.cancel)
            return
        }
        if webView === browser, interactive {
            if action.request.httpMethod == "POST" { gate.submitted(action.request.url) }
            decisionHandler(.allow)
            return
        }
        guard webView === worker && busy else {
            decisionHandler(.cancel)
            return
        }
        guard action.request.httpMethod == "GET" else {
            decisionHandler(.cancel)
            return
        }
        let actual = action.request.url?.path ?? ""
        if actual != path {
            decisionHandler(.cancel)
            fail(L("Bitte bei Not a Tesla App anmelden und den Fahrbericht erneut laden."), login: true)
            return
        }
        decisionHandler(.allow)
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        guard response.isForMainFrame, let http = response.response as? HTTPURLResponse else {
            decisionHandler(.allow)
            return
        }
        guard Self.allowed(http.url), webView === worker || (interactive && webView === browser) else {
            decisionHandler(.cancel)
            return
        }
        if http.statusCode == 429 {
            decisionHandler(.cancel)
            allowNext = Date().addingTimeInterval(
                max(600, min(86_400, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 1800)))
            retryAfter = allowNext
            fail(L("Abrufpause bis ") + timeLabel(allowNext) + ".")
            return
        }
        if webView === worker, busy, !(200...299).contains(http.statusCode) {
            decisionHandler(.cancel)
            let signIn = [401, 403].contains(http.statusCode)
            fail(
                signIn
                    ? L("Die Sitzung ist abgelaufen. Bitte erneut anmelden.")
                    : L("Der Fahrbericht konnte nicht geladen werden."), login: signIn)
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish completed: WKNavigation!) {
        if webView === browser {
            landed(on: webView.url, finished: true)
            return
        }
        parse(webView, completed: completed, attempt: 0)
    }
    private func parse(_ webView: WKWebView, completed: WKNavigation?, attempt: Int) {
        guard busy, webView === worker, let id = operation, let profile = activeProfile,
            let completed, completed === navigation
        else { return }
        guard Self.allowed(webView.url), webView.url?.path == path,
            let file = Resources.url("Report", "js"), let parser = try? String(contentsOf: file, encoding: .utf8)
        else {
            fail(L("Fahrzeugseite nicht erkannt."))
            return
        }
        let kind = first == nil ? "drives" : "software-update-history"
        webView.callAsyncJavaScript(
            "return (" + parser + ")(kind,today,profile,slot)",
            arguments: ["kind": kind, "today": dayID(Date()), "profile": profile.name, "slot": profile.number],
            in: nil,
            in: .defaultClient
        ) { [weak self, weak webView] outcome in
            guard let self, let webView, webView === self.worker, self.operation == id,
                completed === self.navigation
            else { return }
            guard case .success(let value) = outcome, let info = value as? Fields else {
                self.fail(L("Das Format der Fahrzeugseiten hat sich geändert."))
                return
            }
            if let error = info["error"] as? String {
                if error == "car" || error == "format", attempt < 2 {
                    // Hydrated pages may finish navigation before their table.
                    // Retry the local DOM only, with no second HTTP request.
                    self.parseRetry = Task { [weak self, weak webView] in
                        do { try await Task.sleep(nanoseconds: attempt == 0 ? 420_000_000 : 1_200_000_000) } catch {
                            return
                        }
                        guard let self, let webView, self.operation == id else { return }
                        self.parse(webView, completed: completed, attempt: attempt + 1)
                    }
                    return
                }
                if error != "login" && error != "url" { self.quietRead = false }
                if error == "login" || error == "url" {
                    self.fail(L("Bitte erneut bei Not a Tesla App anmelden."), login: true)
                } else if error == "car" {
                    self.fail(
                        L("Name und Profil stimmen nicht überein. Prüfe Fahrzeugname, Profilnummer und Konto."),
                        login: true)
                } else {
                    self.fail(L("Die Tabelle enthält keine prüfbaren Daten. Der letzte Stand bleibt erhalten."))
                }
                return
            }
            guard let first = self.first else {
                self.first = info
                self.onLogin?(L("Fahrten geprüft. Die Softwaredaten werden geladen …"))
                self.loadReport("software-update-history")
                return
            }
            guard let report = DriveReport.parse(first.merging(info) { v, _ in v }) else {
                self.fail(L("Entfernungen oder Versionen sind nicht plausibel."))
                return
            }
            self.allowNext = Date().addingTimeInterval(300)
            self.needsLogin = false
            self.stop()
            self.onSuccess?(report, profile)
        }
    }
    func webView(_ webView: WKWebView, didFail nav: WKNavigation!, withError error: Error) { lost(webView, nav, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
        lost(webView, nav, error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === worker || (webView === browser && !busy) else { return }
        fail(L("Die Webseite wurde beendet. Bitte erneut öffnen."))
    }
    private func lost(_ page: WKWebView, _ nav: WKNavigation?, _ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        if page === worker, busy, nav === navigation {
            fail(L("Die Verbindung zu Not a Tesla App ist unterbrochen."))
        } else if page === browser, interactive, !busy {
            onError?(L("Die Anmeldeseite ist nicht erreichbar. Bitte erneut versuchen."), false)
        }
    }
}

#if os(iOS)
struct ReportBrowser: UIViewRepresentable {
    let reader: ReportReader
    func makeUIView(context: Context) -> WKWebView { reader.page }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#else
struct ReportBrowser: NSViewRepresentable {
    let reader: ReportReader
    func makeNSView(context: Context) -> WKWebView { reader.page }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif
