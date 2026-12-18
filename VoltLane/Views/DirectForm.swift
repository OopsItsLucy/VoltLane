import SwiftUI

#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct DirectForm: View {
    @EnvironmentObject var g: Garage
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) var motion
    @ViewState private var step = -1
    @ViewState private var editConnection = false
    @ViewState private var started = false
    @ViewState private var client = ""
    @ViewState private var domain = ""
    @ViewState private var secret = ""
    @ViewState private var us = false
    @ViewState private var location = false
    @ViewState private var commands = true
    @ViewState private var consent = false
    @ViewState private var confirmRegistration = false
    @ViewState private var alreadyRegistered = false
    @ViewState private var result = ""
    @ViewState private var checking = false

    private var host: String? { SetupProgress.domain(domain) }
    private var identifier: String? { SetupProgress.clientID(client) }
    private var busy: Bool { g.setupRunning || g.waiting }
    private var needKey: Bool { (!alreadyRegistered || commands) && g.signingID == nil }
    private var issue: String? {
        if needKey { return L("Erstelle oder übertrage zuerst den Fahrzeugschlüssel.") }
        if host == nil { return L("Gib deine HTTPS-Domain ein, etwa auto.example.org.") }
        if identifier == nil { return L("Die Client-ID findest du im Tesla-Entwicklerkonto.") }
        guard (6...512).contains(secret.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count)
        else { return L("Gib das Client-Secret deiner Fleet-App ein.") }
        return consent ? nil : L("Lies und bestätige den Kostenhinweis.")
    }
    private var submit: Bool { !busy && issue == nil }
    private var stepNames: [String] { [L("Schlüssel"), L("Domain"), L("Fleet-App"), L("Anmeldung")] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if step >= 0 { progress }
            Group {
                switch step {
                case -1: walkthrough
                case 0: key
                case 1: website
                case 2: portal
                default: signIn
                }
            }.id(step).transition(.opacity)
            if g.waiting { StripeButton(L("Anmeldung abbrechen")) { g.cancelAuthentication() } }
        }
        .onAppear {
            guard !started else { return }
            started = true
            restore()
            step = g.setupStage == 0 ? -1 : g.setupStage
            alreadyRegistered = step == 3
            if let token = g.fleetToken {
                commands = token.scopeCommands == true
                location = token.location
            }
        }
        .onChange(of: g.storedClient) { _, value in
            if step == 0 && !value.isEmpty { restore() }
        }
        .onChange(of: g.storedDomain) { _, value in
            if step == 0 && !value.isEmpty { restore() }
        }
        .onChange(of: domain) { _, _ in resetFeedback() }
        .onChange(of: us) { _, _ in resetFeedback() }
        .onChange(of: client) { _, _ in resetFeedback() }
        .onChange(of: phase) { _, value in
            if value == .background {
                clearSecret()
                remember()
            }
        }
        .onDisappear {
            clearSecret()
            if !busy && g.pendingFleet == nil { remember() }
        }
    }

    private func restore() {
        domain = g.storedDomain
        client = g.storedClient
        us = g.regionUS
    }
    private func remember() {
        guard let host else { return }
        // Client ID and domain only. Never persist edits over another active
        // account until it was chosen in the verified Tesla vehicle list.
        guard !g.fleetSaved else { return }
        if client.isEmpty || identifier != nil { g.rememberClient(identifier ?? "", host, us) }
    }
    private func clearSecret() {
        secret = ""
        confirmRegistration = false
    }
    private func resetFeedback() {
        result = ""
        confirmRegistration = false
        if !busy { g.authError = "" }
    }
    private func move(_ target: Int, registered: Bool = false) {
        guard !busy else { return }
        remember()
        clearSecret()
        resetFeedback()
        alreadyRegistered = registered
        if registered && g.signingID == nil { commands = false }
        editConnection = false
        consent = false
        withAnimation(motion || g.look.reduce ? nil : .easeInOut(duration: 0.18)) { step = target }
        g.setupState = UUID().uuidString
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if step >= 0 {
                    CircleTool("chevron.left", L("Einen Schritt zurück"), size: 35) {
                        move(step == 3 && alreadyRegistered ? -1 : step - 1)
                    }.disabled(busy)
                }
                Eyebrow(alreadyRegistered ? "Tesla" : stepNames[max(0, min(step, 3))], g.color)
                Spacer()
                if !alreadyRegistered {
                    Text(L("{0} von 4", step + 1)).font(.numerals(14)).foregroundStyle(Color.textSoft)
                }
            }
            if !alreadyRegistered {
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule().fill(i <= step ? g.color : Color.white.opacity(0.13)).frame(height: 3)
                    }
                }
            }
        }.accessibilityElement(children: .contain)
    }
    private func title(_ text: String) -> some View {
        Text(text).font(.sf(25, .semibold)).tracking(-0.65).fixedSize(horizontal: false, vertical: true)
    }

    private var walkthrough: some View {
        VStack(alignment: .leading, spacing: 16) {
            title(L("Dein Tesla in VoltLane"))
            Text(L("Dein Tesla-Passwort gibst du ausschließlich bei Tesla ein."))
                .font(.sf(15)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 18) {
                milestone(
                    "person.crop.circle", L("Bei Tesla anmelden"),
                    L("Wähle, welche Daten und Funktionen du freigibst."))
                milestone(
                    "car.side", L("Auto auswählen"),
                    L("Prüfe den Namen und die letzten vier Stellen der Fahrgestellnummer."))
                milestone(
                    "key", L("Schlüssel koppeln"),
                    L("Für die Steuerung bestätigst du den Schlüssel in der Tesla-App."))
            }.padding(.vertical, 6)
            Hairline()
            Eyebrow(L("Einmalig in der Alpha"), g.color)
            Text(
                L(
                    "VoltLane hat noch keinen gemeinsamen Tesla-Zugang. Dafür brauchst du eine eigene Tesla Fleet-App und eine HTTPS-Domain. Wir führen dich Schritt für Schritt durch die Einrichtung."
                )
            )
            .font(.sf(14)).lineSpacing(2).foregroundStyle(Color.textSoft)
            .fixedSize(horizontal: false, vertical: true)
            Primary(L("Einrichtung starten"), "arrow.right") { move(0) }
                .accessibilityIdentifier("setup.guide")
            shortcut
            if !g.nataEnabled && !g.fleetSaved {
                StripeButton(L("Erst mal nur meine Fahrten")) { g.startReportLogin() }
            }
        }
    }

    private func milestone(_ symbol: String, _ label: String, _ summary: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.sf(18, .medium)).foregroundStyle(g.color)
                .frame(width: 40, height: 40).background(g.color.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.sf(16, .semibold))
                Text(summary).font(.sf(13)).foregroundStyle(Color.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }

    private var key: some View {
        VStack(alignment: .leading, spacing: 16) {
            title(g.signingID == nil ? L("Dein Fahrzeugschlüssel") : L("Der Schlüssel ist bereit"))
            if g.signingID == nil {
                Hint(
                    L(
                        "Du brauchst gleich eine eigene Webadresse mit HTTPS und ein Tesla-Entwicklerkonto. Du kannst jederzeit hier weitermachen."
                    )
                )
            }
            DeviceKeys(inline: true, hideSite: true)
            if g.signingID != nil {
                Primary(L("Weiter zur Webadresse"), "arrow.right") { move(1) }
            }
            Hairline()
            shortcut
            if !g.nataEnabled && !g.fleetSaved {
                LineItem(
                    "chart.xyaxis.line", L("Erst mal nur meine Fahrten"),
                    detail: L("Mit Not a Tesla App starten, ohne eigene Domain."), accent: true
                ) {
                    g.startReportLogin()
                }.disabled(g.readBusy)
            }
        }.disabled(busy)
    }
    private var shortcut: some View {
        StripeButton(L("Fleet-App schon registriert? Anmelden")) { move(3, registered: true) }
    }

    @ViewBuilder private var domainInput: some View {
        TextField(L("Domain · auto.example.org"), text: $domain)
            #if os(iOS)
        .keyboardType(.URL)
            #endif
            .entryStyle()
        if host == nil && !domain.isEmpty {
            Hint(
                L("Nur den Domainnamen oder die HTTPS-Adresse ohne Port, Zugangsdaten und Zusatzparameter eingeben."),
                "exclamationmark.circle", .orange)
        }
    }

    private var website: some View {
        VStack(alignment: .leading, spacing: 15) {
            title(L("Zwei Dateien für Tesla"))
            if g.signingID == nil {
                StripeButton(L("Schlüssel erstellen oder importieren")) { move(0) }
            } else {
                DeviceKeys(inline: true)
                DisclosureGroup(L("Wohin mit der ZIP-Datei?")) {
                    VStack(alignment: .leading, spacing: 12) {
                        Hint(
                            L(
                                "Entpacke die ZIP direkt im Stammverzeichnis deiner HTTPS-Seite. Kopiere auch den versteckten Ordner .well-known mit. Keine Anmeldung oder Umleitung vor die Dateien schalten."
                            )
                        )
                        Hint(
                            L(
                                "Auf dem Mac zeigt ⌘⇧. im Finder die versteckten Dateien. Die .sfkey-Datei und der Übertragungscode bleiben privat."
                            ),
                            "lock.shield")
                    }.padding(.top, 8)
                }.font(.sf(14, .medium)).foregroundStyle(g.color)
            }
            Hairline()
            domainInput
            if let host {
                DisclosureGroup(L("Dateiadressen anzeigen")) {
                    VStack(alignment: .leading, spacing: 10) {
                        CopyField(L("Öffentlicher Schlüssel"), "https://" + host + "/" + PublicSite.path)
                        CopyField(L("Rückgabeseite"), "https://" + host + "/" + PublicSite.callback)
                    }.padding(.top, 7)
                }.font(.sf(14, .medium)).foregroundStyle(g.color)
            }
            feedback
            Primary(L("Dateien prüfen & weiter"), "checkmark.shield", working: checking) { check() }
                .disabled(host == nil || g.signingID == nil || busy)
            shortcut
        }.disabled(busy)
    }

    private var portal: some View {
        VStack(alignment: .leading, spacing: 15) {
            title(L("Fleet-App anlegen"))
            if let host, let uri = try? SignIn.partnerRedirect(host) {
                Hint(L("Letzte Prüfung beider Website-Dateien erfolgreich."), "checkmark.circle.fill", g.color)
                Hint(
                    L(
                        "Erstelle im Entwicklerkonto eine eigene App. Wähle die beiden Verfahren „Client Credentials“ und „Authorization Code“. Diese Werte kannst du direkt kopieren."
                    )
                )
                CopyField(L("Allowed Origin"), "https://" + host)
                CopyField(L("Redirect URI"), uri)
                permissions
                CopyField(
                    L("Berechtigungen · Scopes"), FleetEnrollment.dataScopes(location: location, commands: commands))
                Link(destination: URL(string: "https://developer.tesla.com/dashboard")!) {
                    Label(L("Tesla-Entwicklerkonto öffnen"), systemImage: "arrow.up.right.square")
                        .font(.sf(15, .semibold)).foregroundStyle(g.color).frame(minHeight: 38)
                }
                Hint(
                    L(
                        "Sobald Tesla den Zugang bereitstellt, brauchst du die Client-ID und das Client-Secret deiner App."
                    )
                )
                Primary(L("Ich habe die Zugangsdaten"), "arrow.right") { move(3) }
                shortcut
            } else {
                StripeButton(L("Webadresse prüfen")) { move(1) }
            }
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 13) {
            SwitchLine(
                L("Fahrzeug steuern"), $commands,
                L("Für Klima, Laden und weitere Aktionen. Den Schlüssel koppelst du danach in der Tesla-App."))
            SwitchLine(
                L("Standort für Karte & Zeitpläne"), $location,
                L("Beim Live-Abruf im Auto sichtbar. Für Zeitpläne am Standort nötig."))
        }
    }
    private var signIn: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(alreadyRegistered ? L("Bei Tesla anmelden") : L("Deine App verbinden"))
            Hint(
                alreadyRegistered
                    ? L(
                        "Die App muss in deiner Region bei Tesla registriert sein. Dein Tesla-Passwort gehört erst ins Tesla-Fenster."
                    )
                    : L(
                        "VoltLane registriert deine Domain einmal bei Tesla und öffnet anschließend die Tesla-Anmeldung."
                    )
            )
            if alreadyRegistered, !editConnection, let host, identifier != nil,
                host == SetupProgress.domain(g.storedDomain), identifier == SetupProgress.clientID(g.storedClient)
            {
                LineItem("lock.shield", host, detail: us ? L("Nordamerika") : L("Europa")) {
                    editConnection = true
                }
            } else {
                domainInput
                Choices(labels: [L("Europa"), L("Nordamerika")], selected: us ? 1 : 0) { us = $0 == 1 }
                TextField(L("Client-ID der Fleet-App"), text: $client).entryStyle()
                    .autocorrectionDisabled()
                    #if os(iOS)
                .textInputAutocapitalization(.never)
                    #endif
                    .accessibilityIdentifier("setup.client")
            }
            SecureField(L("Client-Secret der Fleet-App"), text: $secret).entryStyle().privacySensitive()
                .accessibilityIdentifier("setup.secret")
            Hint(
                L(
                    "Das Secret aus dem Entwicklerkonto geht nur an Tesla. VoltLane speichert es nicht. Beim Verlassen der App wird das Feld geleert."
                ),
                "lock.shield")
            permissions
            if needKey {
                StripeButton(L("Schlüssel erstellen oder importieren")) { move(0) }
            }
            DisclosureGroup(L("Angaben für das Tesla-Portal")) {
                VStack(alignment: .leading, spacing: 12) {
                    if let host, let url = try? SignIn.partnerRedirect(host) {
                        CopyField(L("Allowed Origin"), "https://" + host)
                        CopyField(L("Redirect URI"), url)
                    }
                    CopyField(
                        L("Berechtigungen · Scopes"),
                        FleetEnrollment.dataScopes(location: location, commands: commands))
                }.padding(.top, 7)
            }.foregroundStyle(g.color).font(.sf(14, .medium))
            Hairline()
            SwitchLine(
                L("Kostenhinweis gelesen"), $consent,
                L("Tesla kann für die Fahrzeugliste, Datenabrufe und Befehle Gebühren berechnen."))
            Link(
                L("Preise und Limits bei Tesla"),
                destination: URL(string: "https://developer.tesla.com/docs/fleet-api/billing-and-limits")!
            )
            .font(.sf(13, .medium)).foregroundStyle(g.color)
            feedback
            if let issue, !busy && g.authError.isEmpty {
                Hint(issue, "circle.dotted")
            }
            Primary(
                alreadyRegistered ? L("Weiter zu Tesla") : L("Registrieren & anmelden"), "arrow.up.right",
                working: busy
            ) {
                if alreadyRegistered { authenticate(register: false) } else { confirmRegistration = true }
            }.disabled(!submit)
                .alert(L("Eigene Fleet-App registrieren?"), isPresented: $confirmRegistration) {
                    Button(L("Registrieren & anmelden")) { authenticate(register: true) }
                    Button(L("Abbrechen"), role: .cancel) {}
                } message: {
                    Text(
                        L(
                            "Tesla erhält die Domain {0} für {1}. Danach öffnet sich die Tesla-Anmeldung.",
                            host ?? "", us ? L("Nordamerika") : L("Europa")))
                }
            if alreadyRegistered {
                StripeButton(L("Meine App ist noch nicht registriert")) { move(g.signingID == nil ? 0 : 1) }
            } else {
                shortcut
            }
        }.disabled(busy)

    }
    @ViewBuilder private var feedback: some View {
        if !result.isEmpty { Hint(result, "info.circle", g.color) }
        if !g.authError.isEmpty { Hint(g.authError, "exclamationmark.triangle", .orange) }
    }

    private func check() {
        guard !busy, let host, let key = g.signingID else { return }
        g.setupRunning = true
        checking = true
        resetFeedback()
        g.authError = ""
        Task { @MainActor in
            defer {
                g.setupRunning = false
                checking = false
            }
            do {
                try await FleetEnrollment.checkSite(domain: host, expected: key)
                guard self.host == host, g.signingID == key else { return }
                g.defaults.set(SetupProgress.site(host, key: key), forKey: SetupProgress.siteKey)
                g.setupRunning = false
                move(2)
            } catch { g.authError = g.message(error) }
        }
    }

    private func authenticate(register: Bool) {
        guard submit, let host, let id = identifier else { return }
        let value = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        clearSecret()
        remember()
        resetFeedback()
        if register {
            guard let key = g.signingID else { return }
            g.setupRunning = true
            let region = us
            let gps = location
            let controls = commands
            Task { @MainActor in
                do {
                    try await FleetEnrollment.register(
                        client: id, domain: host, secret: value, us: region,
                        location: gps, commands: controls, expected: key)
                    g.setupRunning = false
                    g.defaults.set(
                        SetupProgress.partner(host, client: id, key: key, us: region),
                        forKey: SetupProgress.partnerKey)
                    alreadyRegistered = true
                    result = L("Die Registrierung wurde bestätigt.")
                    guard g.foreground, g.overlay == .direct, g.signingID == key else { return }
                    g.loginFleet(
                        client: id, partner: host, secret: value, us: region, location: gps, commands: controls)
                } catch {
                    g.setupRunning = false
                    g.authError = g.message(error)
                }
            }
        } else {
            g.loginFleet(client: id, partner: host, secret: value, us: us, location: location, commands: commands)
        }
    }
}

private struct CopyField: View {
    let title: String
    let value: String
    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }
    @EnvironmentObject var g: Garage
    @ViewState private var copied = ""
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.sf(12, .medium)).foregroundStyle(Color.textSoft)
                Text(value).font(.system(size: 13, weight: .medium, design: .monospaced)).textSelection(.enabled)
                    .foregroundStyle(g.color).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            CircleTool(
                copied == value ? "checkmark" : "doc.on.doc", L("{0} kopieren", title), selected: copied == value,
                size: 40
            ) {
                #if os(iOS)
                UIPasteboard.general.string = value
                #else
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                #endif
                copied = value
            }
        }
    }
}
